ALTER TABLE market_products ADD COLUMN IF NOT EXISTS category VARCHAR(32) NOT NULL DEFAULT 'other'
 CHECK(category IN ('electronics','esim_tickets','home','fashion','sports','other'));
ALTER TABLE market_products ADD COLUMN IF NOT EXISTS item_condition VARCHAR(24) NOT NULL DEFAULT 'unspecified'
 CHECK(item_condition IN ('unspecified','new','like_new','used'));
ALTER TABLE market_products ADD COLUMN IF NOT EXISTS city VARCHAR(80) NOT NULL DEFAULT '';
ALTER TABLE market_products ADD COLUMN IF NOT EXISTS district VARCHAR(80) NOT NULL DEFAULT '';
ALTER TABLE market_products ADD COLUMN IF NOT EXISTS images JSONB NOT NULL DEFAULT '[]'::jsonb
 CHECK(jsonb_typeof(images)='array' AND jsonb_array_length(images)<=10);
CREATE INDEX IF NOT EXISTS idx_market_products_category_published ON market_products(category,id DESC) WHERE status='published';
