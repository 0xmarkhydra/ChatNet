package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/config"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
)

const maxMarketImages = 10

var marketProductSearchCTEs = searchx.LiteralFoldPatternCTEs("$6")

const marketNotBlockedSQL = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=p.seller_id) OR (b.blocker_id=p.seller_id AND b.blocked_id=$2))`
const marketProductColumns = `p.id,p.seller_id,p.title,p.description,p.price_amount,p.price_unit,p.stock,CASE WHEN p.moderation_removed_at IS NOT NULL THEN 'archived' ELSE p.status END,
 p.category,p.item_condition,p.city,p.district,p.images,p.created_at::text,u.username,u.display_name,COALESCE(u.avatar_ref,'')<>''
`
const marketProductSelect = `SELECT ` + marketProductColumns + ` FROM market_products p JOIN users u ON u.id=p.seller_id`

func validMarketCategory(v string) bool {
	switch v {
	case "electronics", "esim_tickets", "home", "fashion", "sports", "other":
		return true
	}
	return false
}
func validMarketCondition(v string) bool {
	switch v {
	case "unspecified", "new", "like_new", "used":
		return true
	}
	return false
}
func validMarketArea(v string) bool {
	if v == "" {
		return true
	}
	if !utf8.ValidString(v) || utf8.RuneCountInString(v) > 80 {
		return false
	}
	letters := false
	for _, r := range v {
		if unicode.IsLetter(r) {
			letters = true
			continue
		}
		if unicode.IsDigit(r) || r == ' ' || r == '.' || r == '-' || r == '\'' || r == '’' {
			continue
		}
		return false
	}
	return letters
}

type marketProductWrite struct {
	Title       *string                   `json:"title"`
	Description *string                   `json:"description"`
	PriceAmount *int64                    `json:"priceAmount"`
	PriceUnit   *string                   `json:"priceUnit"`
	Stock       *int                      `json:"stock"`
	Category    *string                   `json:"category"`
	Condition   *string                   `json:"condition"`
	City        *string                   `json:"city"`
	District    *string                   `json:"district"`
	Images      *[]mediax.AttachmentInput `json:"images"`
}

func (b *marketProductWrite) normalize() bool {
	for _, v := range []*string{b.Title, b.Category, b.Condition, b.City, b.District} {
		if v != nil {
			*v = strings.TrimSpace(*v)
		}
	}
	if b.PriceUnit != nil {
		*b.PriceUnit = strings.ToUpper(strings.TrimSpace(*b.PriceUnit))
	}
	if b.Title != nil && (!utf8.ValidString(*b.Title) || utf8.RuneCountInString(*b.Title) < 2 || utf8.RuneCountInString(*b.Title) > 160) {
		return false
	}
	if b.Description != nil && (!utf8.ValidString(*b.Description) || utf8.RuneCountInString(*b.Description) > 4000) {
		return false
	}
	if b.PriceAmount != nil && *b.PriceAmount <= 0 {
		return false
	}
	if b.PriceUnit != nil && !marketUnit.MatchString(*b.PriceUnit) {
		return false
	}
	if b.Stock != nil && (*b.Stock < 0 || *b.Stock > 1000000) {
		return false
	}
	if b.Category != nil && !validMarketCategory(*b.Category) {
		return false
	}
	if b.Condition != nil && !validMarketCondition(*b.Condition) {
		return false
	}
	if b.City != nil && !validMarketArea(*b.City) {
		return false
	}
	if b.District != nil && !validMarketArea(*b.District) {
		return false
	}
	if b.Images != nil && len(*b.Images) > maxMarketImages {
		return false
	}
	return true
}
func (s *server) marketImageInput(w http.ResponseWriter, r *http.Request, b marketProductWrite) (any, bool) {
	if b.Images == nil {
		return nil, true
	}
	images := []mediax.Attachment{}
	if len(*b.Images) > 0 {
		var e error
		images, e = mediax.ValidateAttachments(r.Context(), s.storage, "feed", marketUser(r), *b.Images, maxMarketImages)
		if e != nil {
			httpx.Error(w, 400, "invalid product images")
			return nil, false
		}
		for i := range images {
			if images[i].Kind != "image" {
				httpx.Error(w, 400, "product requires images")
				return nil, false
			}
			images[i].URL = ""
		}
	}
	raw, e := json.Marshal(images)
	if e != nil {
		httpx.Error(w, 500, "cannot encode images")
		return nil, false
	}
	return string(raw), true
}

func scanMarketProduct(row interface{ Scan(...any) error }, extra ...any) (marketProduct, error) {
	var p marketProduct
	var avatar bool
	args := [...]any{&p.ID, &p.SellerID, &p.Title, &p.Description, &p.PriceAmount, &p.PriceUnit, &p.Stock, &p.Status, &p.Category, &p.Condition, &p.City, &p.District, &p.Images, &p.CreatedAt, &p.SellerUsername, &p.SellerName, &avatar, nil, nil}
	e := row.Scan(append(args[:len(args)-2], extra...)...)
	if e == nil && avatar {
		p.SellerAvatarURL = strings.TrimRight(config.Env("MEDIA_PUBLIC_ORIGIN", "https://api-chat.codelocal.cloud"), "/") + "/api/users/" + url.PathEscape(p.SellerUsername) + "/avatar"
	}
	return p, e
}
func (s *server) marketProductMedia(p *marketProduct, detail bool) {
	p.ImageURL = ""
	if !detail && len(p.Images) > 1 {
		p.Images = p.Images[:1]
	}
	for i := range p.Images {
		a := &p.Images[i]
		a.URL = ""
		if a.Kind == "image" && s.storage != nil && s.storage.Configured() && s.storage.Owns(a.StorageRef, "feed", p.SellerID) {
			mediax.SignAttachment(s.storage, a)
		} else {
			a.StorageRef = ""
		}
		if i == 0 {
			p.ImageURL = a.URL
		}
	}
	if p.Images == nil {
		p.Images = []mediax.Attachment{}
	}
}
func (s *server) marketListProducts(w http.ResponseWriter, r *http.Request, mine bool) {
	w.Header().Set("Cache-Control", "private, no-store")
	before, limit, ok := marketPage(r)
	if !ok {
		httpx.Error(w, 400, "invalid pagination")
		return
	}
	params := r.URL.Query()
	category := strings.TrimSpace(params.Get("category"))
	q := strings.TrimSpace(params.Get("q"))
	city, district := strings.TrimSpace(params.Get("city")), strings.TrimSpace(params.Get("district"))
	condition := strings.TrimSpace(params.Get("condition"))
	if category != "" && !validMarketCategory(category) || utf8.RuneCountInString(q) > 120 || strings.ContainsRune(q, 0) ||
		!validMarketArea(city) || !validMarketArea(district) || condition != "" && !validMarketCondition(condition) {
		httpx.Error(w, 400, "invalid product filters")
		return
	}
	var prices [3]*int64
	for i, key := range []string{"minPrice", "maxPrice", "beforePrice"} {
		if params.Has(key) {
			v, err := strconv.ParseInt(params.Get(key), 10, 64)
			if err != nil || v < 0 || (key == "beforePrice" && v == 0) {
				httpx.Error(w, 400, "invalid price filter or cursor")
				return
			}
			prices[i] = &v
		}
	}
	minPrice, maxPrice, beforePrice := prices[0], prices[1], prices[2]
	if minPrice != nil && maxPrice != nil && *minPrice > *maxPrice {
		httpx.Error(w, 400, "invalid price range")
		return
	}
	sortMode := params.Get("sort")
	order, cursor := "p.id DESC", "p.id<$1"
	args := []any{before, marketUser(r), mine, limit + 1, category, q, city, district, condition, minPrice, maxPrice}
	switch sortMode {
	case "", "latest":
		if beforePrice != nil {
			httpx.Error(w, 400, "price cursor requires price sorting")
			return
		}
	case "price_asc", "price_desc":
		if params.Has("before") != (beforePrice != nil) {
			httpx.Error(w, 400, "price cursor requires before and beforePrice")
			return
		}
		if sortMode == "price_asc" {
			order = "p.price_amount ASC,p.id DESC"
			cursor = "($12::bigint IS NULL OR p.price_amount>$12 OR (p.price_amount=$12 AND p.id<$1))"
		} else {
			order = "p.price_amount DESC,p.id DESC"
			cursor = "($12::bigint IS NULL OR p.price_amount<$12 OR (p.price_amount=$12 AND p.id<$1))"
		}
		args = append(args, beforePrice)
	default:
		httpx.Error(w, 400, "invalid product sort")
		return
	}
	// Only fixed SQL clauses selected above are interpolated. Filter values
	// are bound; area names follow the existing accent-insensitive search.
	search := "strpos(" + searchx.FoldSQL("concat_ws(' ',p.title,p.description,p.city,p.district)") + "," + searchx.FoldSQL("$6") + ")>0"
	queryPrefix := ""
	if q != "" {
		queryPrefix = "WITH " + marketProductSearchCTEs + " "
		search = "CASE WHEN (lower(concat_ws(' ',p.title,p.description,p.city,p.district)) COLLATE \"C\") ~ (SELECT pattern FROM search_pattern) THEN true ELSE false END"
	}
	query := queryPrefix + marketProductSelect + ` WHERE ` + cursor + ` AND (($3 AND p.seller_id=$2) OR (NOT $3 AND p.status='published' AND p.moderation_removed_at IS NULL))
 AND ` + marketNotBlockedSQL + ` AND ($5='' OR p.category=$5)
 AND ($6='' OR ` + search + `)
 AND ($7='' OR ` + searchx.FoldSQL("p.city") + `=` + searchx.FoldSQL("$7") + `)
 AND ($8='' OR ` + searchx.FoldSQL("p.district") + `=` + searchx.FoldSQL("$8") + `)
 AND ($9='' OR p.item_condition=$9)
 AND ($10::bigint IS NULL OR p.price_amount >= $10)
 AND ($11::bigint IS NULL OR p.price_amount <= $11)
 ORDER BY ` + order + ` LIMIT $4`
	rows, e := s.db.Query(r.Context(), query, args...)
	if e != nil {
		httpx.Error(w, 503, "unable to load products")
		return
	}
	defer rows.Close()
	items := []marketProduct{}
	for rows.Next() {
		p, e := scanMarketProduct(rows)
		if e != nil {
			httpx.Error(w, 503, "unable to load products")
			return
		}
		s.marketProductMedia(&p, false)
		items = append(items, p)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "unable to load products")
		return
	}
	response := map[string]any{"products": items}
	var nextBefore, nextBeforePrice *int64
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		nextBefore = &last.ID
		if sortMode == "price_asc" || sortMode == "price_desc" {
			nextBeforePrice = &last.PriceAmount
		}
	}
	response["products"] = items
	// Preserve the legacy response shape for clients using only original filters.
	if params.Has("sort") || params.Has("city") || params.Has("district") || params.Has("condition") || minPrice != nil || maxPrice != nil {
		response["nextBefore"] = nextBefore
		if sortMode == "price_asc" || sortMode == "price_desc" {
			response["nextBeforePrice"] = nextBeforePrice
		}
	}
	httpx.JSON(w, 200, response)
}
func (s *server) marketProductDetail(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	p, e := scanMarketProduct(s.db.QueryRow(r.Context(), marketProductSelect+" WHERE p.id=$1 AND (p.seller_id=$2 OR (p.status='published' AND p.moderation_removed_at IS NULL)) AND "+marketNotBlockedSQL, id, marketUser(r)))
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "product not found")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "product unavailable")
		return
	}
	s.marketProductMedia(&p, true)
	httpx.JSON(w, 200, p)
}
func (s *server) marketDraft(w http.ResponseWriter, r *http.Request) {
	var b marketProductWrite
	if !marketBody(w, r, &b) {
		return
	}
	if !b.normalize() || b.Title == nil || b.PriceAmount == nil || b.PriceUnit == nil {
		httpx.Error(w, 400, "invalid product")
		return
	}
	images, ok := s.marketImageInput(w, r, b)
	if !ok {
		return
	}
	var id int64
	e := s.db.QueryRow(r.Context(), `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,category,item_condition,city,district,images)
 VALUES($1,$2,COALESCE($3::text,''),$4,$5,COALESCE($6::int,0),COALESCE($7::text,'other'),COALESCE($8::text,'unspecified'),COALESCE($9::text,''),COALESCE($10::text,''),COALESCE($11::jsonb,'[]'::jsonb)) RETURNING id`,
		marketUser(r), b.Title, b.Description, b.PriceAmount, b.PriceUnit, b.Stock, b.Category, b.Condition, b.City, b.District, images).Scan(&id)
	if e != nil {
		httpx.Error(w, 503, "unable to create draft")
		return
	}
	httpx.JSON(w, 201, map[string]any{"id": id, "status": "draft", "requiresSellerConfirmation": true})
}
func (s *server) marketEditProduct(w http.ResponseWriter, r *http.Request) {
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	var exists bool
	e := s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM market_products WHERE id=$1 AND seller_id=$2)", id, marketUser(r)).Scan(&exists)
	if e != nil {
		httpx.Error(w, 503, "product unavailable")
		return
	}
	if !exists {
		httpx.Error(w, 404, "product not found")
		return
	}
	var b marketProductWrite
	if !marketBody(w, r, &b) {
		return
	}
	if !b.normalize() {
		httpx.Error(w, 400, "invalid product")
		return
	}
	images, ok := s.marketImageInput(w, r, b)
	if !ok {
		return
	}
	tag, e := s.db.Exec(r.Context(), `UPDATE market_products SET title=COALESCE($3,title),description=COALESCE($4,description),
 price_amount=COALESCE($5,price_amount),price_unit=COALESCE($6,price_unit),stock=COALESCE($7,stock),
 category=COALESCE($8,category),item_condition=COALESCE($9,item_condition),city=COALESCE($10,city),district=COALESCE($11,district),
 images=COALESCE($12::jsonb,images),updated_at=NOW() WHERE id=$1 AND seller_id=$2 AND moderation_removed_at IS NULL`,
		id, marketUser(r), b.Title, b.Description, b.PriceAmount, b.PriceUnit, b.Stock, b.Category, b.Condition, b.City, b.District, images)
	if e != nil {
		httpx.Error(w, 503, "unable to update product")
		return
	}
	if tag.RowsAffected() != 1 {
		httpx.Error(w, 404, "product not found")
		return
	}
	s.marketProductDetail(w, r)
}
func (s *server) marketUnpublish(w http.ResponseWriter, r *http.Request) {
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	var changed int64
	e := s.db.QueryRow(r.Context(), `UPDATE market_products SET status='archived',updated_at=NOW()
 WHERE id=$1 AND seller_id=$2 AND moderation_removed_at IS NULL AND status IN ('published','archived') RETURNING id`, id, marketUser(r)).Scan(&changed)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "product not found")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "unable to unpublish")
		return
	}
	httpx.JSON(w, 200, map[string]any{"id": id, "status": "archived"})
}
