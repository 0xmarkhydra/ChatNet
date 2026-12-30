package main

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

func TestPlaceDiscoveryScopedSignals(t *testing.T) {
	f := newCommentVolumeFixture(t, 1)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	tx, err := f.db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := tx.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}

	suffix := fmt.Sprint(time.Now().UnixNano())
	prefix := "discovery-" + suffix
	place := prefix + "-1"
	var blocked []int64
	rows, err := tx.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(1,2000)i RETURNING id`, "disc_"+suffix+"_")
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		blocked = append(blocked, id)
	}
	rows.Close()
	if rows.Err() != nil || len(blocked) != 2000 {
		t.Fatalf("seed users: %d %v", len(blocked), rows.Err())
	}
	// Both block directions, including the same actor blocked in both directions.
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id)
 SELECT CASE WHEN i%2=0 THEN $1::bigint ELSE id END,CASE WHEN i%2=0 THEN id ELSE $1::bigint END
 FROM unnest($2::bigint[]) WITH ORDINALITY u(id,i)`, f.viewer, blocked)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", f.viewer, blocked[0])
	exec(`INSERT INTO places(id,name,kind,province_code,latitude,longitude,aliases,source)
 SELECT $1||'-'||i,CASE WHEN i=1 THEN 'Fixture Destination' ELSE 'Unrelated Destination '||i END,
 'poi',CASE WHEN i=1 THEN '68' ELSE '79' END,11+i/100.0,108,$1,'fixture' FROM generate_series(1,80)i`, prefix)
	// The old stay post is outside the latest 60 eligible posts; the bulk
	// fixture in other provinces must not affect the saved-place projection.
	exec(`INSERT INTO posts(user_id,content,visibility,place_id,topic_names,topic_keys)
 VALUES($1,'old','public',$2,ARRAY['Homestay'],ARRAY['homestay'])`, f.owner, place)
	exec(`INSERT INTO posts(user_id,content,visibility,place_id,created_at,topic_names,topic_keys)
 SELECT $1,'fixture','public',$2||'-'||i,now()-interval '1 day',ARRAY['Ẩm thực'],ARRAY['ẩm thực']
 FROM generate_series(1,80)i CROSS JOIN generate_series(1,65)j`, f.owner, prefix)
	var coverID int64
	if err := tx.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,place_id,photo_source,topic_names,topic_keys)
 VALUES($1,'cover','public',$2,'camera',ARRAY['Ẩm thực'],ARRAY['ẩm thực']) RETURNING id`, f.owner, place).Scan(&coverID); err != nil {
		t.Fatal(err)
	}
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind)
 VALUES($1,'fixture-cover','cover.jpg','image/jpeg',1024,'image'),($1,'too-large','large.jpg','image/jpeg',5242881,'image')`, coverID)
	// Newer posts with disallowed authors, timestamps or moderation state
	// must not displace the cover or introduce the stay category.
	exec(`INSERT INTO posts(user_id,content,visibility,place_id,photo_source,topic_names,topic_keys)
 SELECT id,'blocked','public',$1,'camera',ARRAY['Homestay'],ARRAY['homestay']
 FROM unnest($2::bigint[]) u(id)`, place, blocked[:2])
	exec(`INSERT INTO posts(user_id,content,visibility,place_id,photo_source,topic_names,topic_keys,created_at,archived_at,moderation_removed_at)
 VALUES($1,'future','public',$2,'camera',ARRAY['Homestay'],ARRAY['homestay'],now()+interval '1 day',NULL,NULL),
 ($1,'archived','public',$2,'camera',ARRAY['Homestay'],ARRAY['homestay'],now(),now(),NULL),
 ($1,'removed','public',$2,'camera',ARRAY['Homestay'],ARRAY['homestay'],now(),NULL,now()),
 ($1,'private','private',$2,'camera',ARRAY['Homestay'],ARRAY['homestay'],now(),NULL,NULL)`, f.owner, place)
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind)
 SELECT id,'hidden-cover','hidden.jpg','image/jpeg',512,'image' FROM posts
 WHERE place_id=$1 AND content IN ('blocked','future','archived','removed','private')`, place)
	exec(`INSERT INTO saved_places(user_id,place_id) VALUES($1,$2)`, f.viewer, place)
	exec(`INSERT INTO saved_places(user_id,place_id)
 SELECT id,$1||'-'||(2+i%79) FROM unnest($2::bigint[]) WITH ORDINALITY u(id,i)`, prefix, blocked)
	exec(`INSERT INTO post_likes(post_id,user_id) SELECT $1,id FROM unnest($2::bigint[]) u(id)`, coverID, blocked[:50])
	exec(`INSERT INTO comments(post_id,user_id,content) SELECT $1,id,'blocked interaction' FROM unnest($2::bigint[]) u(id)`, coverID, blocked[:50])
	exec("ANALYZE places; ANALYZE posts; ANALYZE post_topics; ANALYZE user_blocks; ANALYZE saved_places; ANALYZE post_likes; ANALYZE comments")
	// Exercise the prepared generic plan as well as PostgreSQL's custom plan.
	type result struct {
		discoveryPlace
		total int
		ref   string
		owner int64
	}
	query := func(q, region, focus string, saved bool, categories []string, limit, offset int) []result {
		t.Helper()
		rs, err := tx.Query(ctx, discoverPlacesSQL, int64(123), f.viewer, limit, offset, q, region, saved, categories, focus)
		if err != nil {
			t.Fatal(err)
		}
		out, err := pgx.CollectRows(rs, func(r pgx.CollectableRow) (result, error) {
			var x result
			err := r.Scan(&x.ID, &x.Name, &x.Kind, &x.ProvinceCode, &x.Province, &x.Latitude, &x.Longitude, &x.Source, &x.Saved, &x.total, &x.ref, &x.owner, &x.Categories)
			return x, err
		})
		if err != nil {
			t.Fatal(err)
		}
		return out
	}
	for _, mode := range []string{"force_custom_plan", "force_generic_plan"} {
		t.Run(mode, func(t *testing.T) {
			exec("SET LOCAL plan_cache_mode=" + mode)
			food := []string{"food"}
			for _, q := range []string{"", "Fixture Destination", strings.ToUpper(prefix)} {
				got := query(q, "68", "", true, food, 1, 0)
				if len(got) != 1 || got[0].ID != place || !got[0].Saved || got[0].total != 1 || got[0].ref != "fixture-cover" || got[0].owner != f.owner || len(got[0].Categories) != 1 || got[0].Categories[0] != "food" {
					t.Fatalf("%s: unexpected scoped result %+v", q, got)
				}
			}
			if got := query("", "68", "", true, []string{"stay"}, 1, 0); len(got) != 0 {
				t.Fatalf("ineligible stay signal %+v", got)
			}
			if got := query("", "79", "", true, food, 1, 0); len(got) != 0 {
				t.Fatalf("wrong province %+v", got)
			}
			if got := query("", "68", "unknown-"+prefix, true, food, 1, 0); len(got) != 0 {
				t.Fatalf("unknown focus %+v", got)
			}
			if got := query("", "68", "", true, food, 1, 1); len(got) != 0 {
				t.Fatalf("offset leaked %+v", got)
			}
			if got := query("", "", place, true, food, 1, 0); len(got) != 1 || got[0].ID != place {
				t.Fatalf("focused saved place %+v", got)
			}
		})
	}
}
