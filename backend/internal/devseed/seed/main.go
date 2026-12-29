// Command seed fills a local ChatNet database with synthetic data (SOCCO-225).
//
//	cd backend && DATABASE_URL=postgres://chatnet:chatnet@127.0.0.1:5432/test_chatnet?sslmode=disable \
//	  SEED_PASSWORD='<at least 12 characters>' go run ./internal/devseed/seed
//
// It applies migrations first, only accepts loopback database hosts and
// prints a JSON summary. Without SEED_PASSWORD it generates one and prints it
// to stderr once; nothing is written to disk.
package main

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"os"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/devseed"
)

func main() {
	clean := flag.Bool("clean", false, "Remove the local seed fixture")
	flag.Parse()
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		dsn = "postgres://chatnet:chatnet@127.0.0.1:5432/test_chatnet?sslmode=disable"
	}
	if err := devseed.LoopbackOnly(dsn); err != nil {
		log.Fatal(err)
	}
	password := os.Getenv("SEED_PASSWORD")
	if !*clean && password == "" {
		buf := make([]byte, 18)
		if _, err := rand.Read(buf); err != nil {
			log.Fatal(err)
		}
		password = base64.RawURLEncoding.EncodeToString(buf)
		fmt.Fprintf(os.Stderr, "generated seed password (shown once): %s\n", password)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	db, err := database.Open(ctx, dsn)
	if err != nil {
		log.Fatal(err)
	}
	defer db.Close()
	if *clean {
		if err := devseed.Clean(ctx, db); err != nil {
			log.Fatal(err)
		}
		return
	}
	if err := database.Migrate(ctx, db); err != nil {
		log.Fatal(err)
	}
	sum, err := devseed.Seed(ctx, db, password)
	if err != nil {
		log.Fatal(err)
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	_ = enc.Encode(sum)
}
