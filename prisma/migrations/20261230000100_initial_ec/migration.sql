-- EC Starter Kit physical design v0.1 / PostgreSQL
-- Fresh, empty, isolated store DB only. Review before migration.
-- Domain schema; auth-provider adapter tables are added after auth selection.
BEGIN;
CREATE SCHEMA IF NOT EXISTS ec;
SET LOCAL search_path = ec, pg_catalog;

CREATE TYPE user_status AS ENUM ('ACTIVE','DISABLED');
CREATE TYPE product_status AS ENUM ('DRAFT','PUBLISHED','ARCHIVED');
CREATE TYPE cart_status AS ENUM ('OPEN','CONVERTED','ABANDONED');
CREATE TYPE order_status AS ENUM ('PENDING','CONFIRMED','CANCELLED','COMPLETED');
CREATE TYPE payment_status AS ENUM ('PENDING','PROCESSING','SUCCEEDED','FAILED','CANCELLED','PARTIALLY_REFUNDED','REFUNDED');
CREATE TYPE refund_status AS ENUM ('PENDING','SUCCEEDED','FAILED','CANCELLED');
CREATE TYPE reservation_status AS ENUM ('ACTIVE','COMMITTED','RELEASED','EXPIRED');
CREATE TYPE shipment_status AS ENUM ('PREPARING','SHIPPED','DELIVERED','CANCELLED');
CREATE TYPE job_status AS ENUM ('PENDING','PROCESSING','SUCCEEDED','FAILED','DEAD');
CREATE TYPE content_status AS ENUM ('DRAFT','PUBLISHED','ARCHIVED');

-- 認証済みユーザー（認証基盤とは外部IDで連携）
CREATE TABLE users (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email varchar(320) NOT NULL UNIQUE CHECK (email = lower(btrim(email))),
    display_name varchar(120),
    status user_status NOT NULL DEFAULT 'ACTIVE',
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE auth_identities (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
    issuer varchar(255) NOT NULL,
    subject varchar(255) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (issuer, subject)
);
CREATE INDEX auth_identities_user_idx ON auth_identities(user_id);

CREATE TABLE roles (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code varchar(50) NOT NULL UNIQUE,
    name varchar(100) NOT NULL
);
CREATE TABLE user_roles (
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role_id uuid NOT NULL REFERENCES roles(id) ON DELETE RESTRICT,
    assigned_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, role_id)
);
CREATE INDEX user_roles_role_idx ON user_roles(role_id);

-- 顧客（ゲスト注文はcustomer_idをNULLにして注文に連絡先を保存可能）
CREATE TABLE customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid UNIQUE REFERENCES users(id) ON DELETE SET NULL,
    name varchar(120) NOT NULL,
    email varchar(320) NOT NULL CHECK (email = lower(btrim(email))),
    phone varchar(40),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX customers_email_idx ON customers(email);

CREATE TABLE addresses (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    recipient_name varchar(120) NOT NULL,
    country_code char(2) NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    postal_code varchar(20) NOT NULL,
    region_code varchar(32) NOT NULL,
    region_name varchar(100) NOT NULL,
    city varchar(120) NOT NULL,
    line1 varchar(255) NOT NULL,
    line2 varchar(255),
    phone varchar(40) NOT NULL,
    is_default boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX addresses_customer_idx ON addresses(customer_id);
CREATE UNIQUE INDEX addresses_one_default_idx ON addresses(customer_id) WHERE is_default;

-- 商品・カテゴリ・税区分
CREATE TABLE tax_categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code varchar(50) NOT NULL UNIQUE,
    name varchar(100) NOT NULL,
    rate_bps integer NOT NULL CHECK (rate_bps BETWEEN 0 AND 10000),
    active boolean NOT NULL DEFAULT true,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE categories (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_id uuid REFERENCES categories(id) ON DELETE RESTRICT,
    slug varchar(160) NOT NULL UNIQUE,
    name varchar(120) NOT NULL,
    sort_order integer NOT NULL DEFAULT 0,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (parent_id IS DISTINCT FROM id)
);
CREATE INDEX categories_parent_sort_idx ON categories(parent_id, sort_order);

CREATE TABLE products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug varchar(160) NOT NULL UNIQUE,
    name varchar(255) NOT NULL,
    description text NOT NULL DEFAULT '',
    status product_status NOT NULL DEFAULT 'DRAFT',
    tax_category_id uuid NOT NULL REFERENCES tax_categories(id) ON DELETE RESTRICT,
    attributes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(attributes) = 'object'),
    published_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (status <> 'PUBLISHED' OR published_at IS NOT NULL)
);
CREATE INDEX products_publication_idx ON products(status, published_at DESC, id);
CREATE INDEX products_tax_idx ON products(tax_category_id);

CREATE TABLE product_categories (
    product_id uuid NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    category_id uuid NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
    PRIMARY KEY (product_id, category_id)
);
CREATE INDEX product_categories_category_idx ON product_categories(category_id, product_id);

CREATE TABLE product_images (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES products(id) ON DELETE CASCADE,
    object_key varchar(512) NOT NULL UNIQUE,
    alt varchar(255) NOT NULL DEFAULT '',
    sort_order integer NOT NULL DEFAULT 0 CHECK (sort_order >= 0),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX product_images_product_idx ON product_images(product_id, sort_order, id);

CREATE TABLE variants (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    sku varchar(100) NOT NULL UNIQUE,
    option_values jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(option_values) = 'object'),
    option_key varchar(512) NOT NULL DEFAULT '',
    price_minor bigint NOT NULL CHECK (price_minor >= 0),
    currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (product_id, option_key)
);
CREATE INDEX variants_product_active_idx ON variants(product_id, active);

-- 在庫（quantityは引当前在庫、reserved_quantityは未確定の予約）
CREATE TABLE inventory (
    variant_id uuid PRIMARY KEY REFERENCES variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    reserved_quantity integer NOT NULL DEFAULT 0 CHECK (reserved_quantity >= 0),
    low_stock_threshold integer NOT NULL DEFAULT 0 CHECK (low_stock_threshold >= 0),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (reserved_quantity <= quantity)
);
CREATE TABLE inventory_movements (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id uuid NOT NULL REFERENCES variants(id) ON DELETE RESTRICT,
    quantity_delta integer NOT NULL DEFAULT 0,
    reserved_delta integer NOT NULL DEFAULT 0,
    reason varchar(50) NOT NULL,
    reference_id uuid,
    operation_key varchar(255) NOT NULL UNIQUE,
    actor_id uuid REFERENCES users(id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (quantity_delta <> 0 OR reserved_delta <> 0)
);
CREATE INDEX inventory_movements_variant_date_idx ON inventory_movements(variant_id, created_at DESC, id);

-- 配送方法・地域別ルール（初期は1発送元）
CREATE TABLE shipping_methods (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code varchar(50) NOT NULL UNIQUE,
    name varchar(120) NOT NULL,
    active boolean NOT NULL DEFAULT true,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE shipping_rules (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    method_id uuid NOT NULL REFERENCES shipping_methods(id) ON DELETE RESTRICT,
    country_code char(2) NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    region_code varchar(32) NOT NULL,
    currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    fee_minor bigint NOT NULL CHECK (fee_minor >= 0),
    free_threshold_minor bigint CHECK (free_threshold_minor >= 0),
    priority integer NOT NULL DEFAULT 0,
    active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (method_id, country_code, region_code, currency, priority)
);
CREATE INDEX shipping_rules_lookup_idx ON shipping_rules(country_code, region_code, currency, active, priority DESC);

-- カート：ログインユーザーまたは匿名トークンのハッシュ、どちらか一方
CREATE TABLE carts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid REFERENCES users(id) ON DELETE RESTRICT,
    guest_token_hash char(64) CHECK (guest_token_hash ~ '^[0-9a-f]{64}$'),
    currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    status cart_status NOT NULL DEFAULT 'OPEN',
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((user_id IS NOT NULL) <> (guest_token_hash IS NOT NULL))
);
CREATE UNIQUE INDEX carts_one_open_user_idx ON carts(user_id) WHERE status = 'OPEN' AND user_id IS NOT NULL;
CREATE UNIQUE INDEX carts_one_open_guest_idx ON carts(guest_token_hash) WHERE status = 'OPEN' AND guest_token_hash IS NOT NULL;
CREATE INDEX carts_expiry_idx ON carts(status, expires_at);
CREATE TABLE cart_items (
    cart_id uuid NOT NULL REFERENCES carts(id) ON DELETE CASCADE,
    variant_id uuid NOT NULL REFERENCES variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (cart_id, variant_id)
);
CREATE INDEX cart_items_variant_idx ON cart_items(variant_id);

-- 注文：金額は税抜内訳＋税額。正本は注文時点のスナップショット。
CREATE TABLE orders (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_number varchar(40) NOT NULL UNIQUE,
    checkout_key uuid NOT NULL UNIQUE,
    cart_id uuid REFERENCES carts(id) ON DELETE SET NULL,
    customer_id uuid REFERENCES customers(id) ON DELETE SET NULL,
    contact_email varchar(320) NOT NULL,
    status order_status NOT NULL DEFAULT 'PENDING',
    currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    subtotal_minor bigint NOT NULL CHECK (subtotal_minor >= 0),
    discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor >= 0 AND discount_minor <= subtotal_minor),
    shipping_fee_minor bigint NOT NULL CHECK (shipping_fee_minor >= 0),
    shipping_tax_rate_bps integer NOT NULL CHECK (shipping_tax_rate_bps BETWEEN 0 AND 10000),
    shipping_tax_minor bigint NOT NULL DEFAULT 0 CHECK (shipping_tax_minor >= 0),
    tax_minor bigint NOT NULL CHECK (tax_minor >= shipping_tax_minor),
    total_minor bigint NOT NULL CHECK (total_minor >= 0),
    shipping_rule_id uuid REFERENCES shipping_rules(id) ON DELETE SET NULL,
    shipping_method_snapshot varchar(120) NOT NULL,
    shipping_rule_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(shipping_rule_snapshot) = 'object'),
    needs_review boolean NOT NULL DEFAULT false,
    confirmed_at timestamptz,
    cancelled_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (total_minor = subtotal_minor - discount_minor + shipping_fee_minor + tax_minor),
    CHECK (status NOT IN ('CONFIRMED','COMPLETED') OR confirmed_at IS NOT NULL),
    CHECK (status <> 'CANCELLED' OR cancelled_at IS NOT NULL)
);
CREATE INDEX orders_status_date_idx ON orders(status, created_at DESC, id);
CREATE INDEX orders_customer_date_idx ON orders(customer_id, created_at DESC, id);
CREATE INDEX orders_cart_idx ON orders(cart_id);
CREATE INDEX orders_shipping_rule_idx ON orders(shipping_rule_id);
CREATE INDEX orders_review_idx ON orders(created_at DESC, id) WHERE needs_review;
CREATE UNIQUE INDEX orders_one_pending_cart_idx ON orders(cart_id) WHERE status = 'PENDING' AND cart_id IS NOT NULL;

CREATE TABLE order_addresses (
    order_id uuid PRIMARY KEY REFERENCES orders(id) ON DELETE RESTRICT,
    recipient_name varchar(120) NOT NULL,
    country_code char(2) NOT NULL CHECK (country_code ~ '^[A-Z]{2}$'),
    postal_code varchar(20) NOT NULL,
    region_code varchar(32) NOT NULL,
    region_name varchar(100) NOT NULL,
    city varchar(120) NOT NULL,
    line1 varchar(255) NOT NULL,
    line2 varchar(255),
    phone varchar(40) NOT NULL
);
CREATE TABLE order_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    variant_id uuid REFERENCES variants(id) ON DELETE SET NULL,
    product_name varchar(255) NOT NULL,
    sku varchar(100) NOT NULL,
    option_values jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(option_values) = 'object'),
    unit_price_minor bigint NOT NULL CHECK (unit_price_minor >= 0),
    quantity integer NOT NULL CHECK (quantity > 0),
    discount_minor bigint NOT NULL DEFAULT 0 CHECK (discount_minor >= 0),
    tax_category_code varchar(50) NOT NULL,
    tax_rate_bps integer NOT NULL CHECK (tax_rate_bps BETWEEN 0 AND 10000),
    tax_minor bigint NOT NULL CHECK (tax_minor >= 0),
    line_total_minor bigint NOT NULL CHECK (line_total_minor >= 0),
    UNIQUE (id, order_id),
    CHECK (discount_minor <= unit_price_minor * quantity),
    CHECK (line_total_minor = unit_price_minor * quantity - discount_minor + tax_minor)
);
CREATE INDEX order_items_order_idx ON order_items(order_id);
CREATE INDEX order_items_variant_idx ON order_items(variant_id);

CREATE TABLE stock_reservations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    variant_id uuid NOT NULL REFERENCES variants(id) ON DELETE RESTRICT,
    quantity integer NOT NULL CHECK (quantity > 0),
    status reservation_status NOT NULL DEFAULT 'ACTIVE',
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (order_id, variant_id)
);
CREATE INDEX stock_reservations_expiry_idx ON stock_reservations(status, expires_at, id);
CREATE INDEX stock_reservations_variant_idx ON stock_reservations(variant_id, status);

-- 決済・返金（カード番号、CVCは保存しない）
CREATE TABLE payments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    provider varchar(30) NOT NULL DEFAULT 'stripe',
    attempt_key uuid NOT NULL UNIQUE,
    provider_session_id varchar(255),
    provider_payment_id varchar(255),
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    status payment_status NOT NULL DEFAULT 'PENDING',
    paid_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (provider, provider_session_id),
    UNIQUE (provider, provider_payment_id),
    CHECK (status NOT IN ('SUCCEEDED','PARTIALLY_REFUNDED','REFUNDED') OR paid_at IS NOT NULL)
);
CREATE INDEX payments_order_idx ON payments(order_id, created_at DESC);
CREATE INDEX payments_status_date_idx ON payments(status, updated_at);

CREATE TABLE refunds (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    payment_id uuid NOT NULL REFERENCES payments(id) ON DELETE RESTRICT,
    request_key uuid NOT NULL UNIQUE,
    provider_refund_id varchar(255) UNIQUE,
    amount_minor bigint NOT NULL CHECK (amount_minor > 0),
    status refund_status NOT NULL DEFAULT 'PENDING',
    reason varchar(255),
    requested_by uuid REFERENCES users(id) ON DELETE SET NULL,
    refunded_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (status <> 'SUCCEEDED' OR refunded_at IS NOT NULL)
);
CREATE INDEX refunds_payment_idx ON refunds(payment_id, status);
CREATE INDEX refunds_status_idx ON refunds(status, updated_at);

-- 出荷：注文の配送状態は有効なShipmentとShipmentItemから導出
CREATE TABLE shipments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id uuid NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
    carrier varchar(100),
    tracking_no varchar(120),
    status shipment_status NOT NULL DEFAULT 'PREPARING',
    shipped_at timestamptz,
    delivered_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (id, order_id),
    CHECK (status NOT IN ('SHIPPED','DELIVERED') OR shipped_at IS NOT NULL),
    CHECK (status <> 'DELIVERED' OR (delivered_at IS NOT NULL AND delivered_at >= shipped_at))
);
CREATE INDEX shipments_order_idx ON shipments(order_id, status);
CREATE INDEX shipments_status_idx ON shipments(status, created_at);
CREATE TABLE shipment_items (
    shipment_id uuid NOT NULL,
    order_item_id uuid NOT NULL,
    order_id uuid NOT NULL,
    quantity integer NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (shipment_id, order_item_id),
    FOREIGN KEY (shipment_id, order_id) REFERENCES shipments(id, order_id) ON DELETE RESTRICT,
    FOREIGN KEY (order_item_id, order_id) REFERENCES order_items(id, order_id) ON DELETE RESTRICT
);
CREATE INDEX shipment_items_order_item_idx ON shipment_items(order_item_id, order_id);

-- 設定・コンテンツ
CREATE TABLE store_settings (
    key varchar(100) PRIMARY KEY,
    value jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE content_pages (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slug varchar(160) NOT NULL UNIQUE,
    kind varchar(30) NOT NULL CHECK (kind IN ('PAGE','NEWS')),
    title varchar(255) NOT NULL,
    body text NOT NULL DEFAULT '',
    status content_status NOT NULL DEFAULT 'DRAFT',
    published_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (status <> 'PUBLISHED' OR published_at IS NOT NULL)
);
CREATE INDEX content_pages_publication_idx ON content_pages(kind, status, published_at DESC, id);

-- Webhook受信・通知Outbox。payloadに決済秘密情報や不要な個人情報を保存しない。
CREATE TABLE webhook_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    provider varchar(30) NOT NULL,
    event_id varchar(255) NOT NULL,
    event_type varchar(120) NOT NULL,
    object_id varchar(255),
    status job_status NOT NULL DEFAULT 'PENDING',
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    next_run_at timestamptz NOT NULL DEFAULT now(),
    lease_until timestamptz,
    claim_token uuid,
    last_error_code varchar(100),
    received_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    UNIQUE (provider, event_id),
    CHECK (status <> 'PROCESSING' OR (lease_until IS NOT NULL AND claim_token IS NOT NULL))
);
CREATE INDEX webhook_events_retry_idx ON webhook_events(status, next_run_at);
CREATE INDEX webhook_events_lease_idx ON webhook_events(lease_until) WHERE status = 'PROCESSING';

CREATE TABLE outbox_events (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    type varchar(100) NOT NULL,
    dedupe_key varchar(255) NOT NULL UNIQUE,
    payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(payload) = 'object'),
    status job_status NOT NULL DEFAULT 'PENDING',
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    next_run_at timestamptz NOT NULL DEFAULT now(),
    lease_until timestamptz,
    claim_token uuid,
    last_error_code varchar(100),
    created_at timestamptz NOT NULL DEFAULT now(),
    processed_at timestamptz,
    CHECK (status <> 'PROCESSING' OR (lease_until IS NOT NULL AND claim_token IS NOT NULL))
);
CREATE INDEX outbox_events_retry_idx ON outbox_events(status, next_run_at);
CREATE INDEX outbox_events_lease_idx ON outbox_events(lease_until) WHERE status = 'PROCESSING';

CREATE TABLE audit_logs (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_id uuid REFERENCES users(id) ON DELETE SET NULL,
    actor_type varchar(20) NOT NULL CHECK (actor_type IN ('USER','SYSTEM')),
    action varchar(100) NOT NULL,
    target_type varchar(100) NOT NULL,
    target_id varchar(255) NOT NULL,
    request_id varchar(100),
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(metadata) = 'object'),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_logs_target_idx ON audit_logs(target_type, target_id, created_at DESC);
CREATE INDEX audit_logs_actor_date_idx ON audit_logs(actor_id, created_at DESC);
CREATE INDEX audit_logs_date_idx ON audit_logs(created_at DESC);

-- updated_atを直接SQLによる更新でも管理
CREATE FUNCTION touch_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
      'users','customers','addresses','tax_categories','categories','products',
      'variants','inventory','shipping_methods','shipping_rules','carts','cart_items',
      'orders','stock_reservations','payments','refunds','shipments','store_settings','content_pages'
    ] LOOP
        EXECUTE format('CREATE TRIGGER touch_updated_at BEFORE UPDATE ON ec.%I FOR EACH ROW EXECUTE FUNCTION ec.touch_updated_at()', t);
    END LOOP;
END;
$$;

INSERT INTO roles(code, name) VALUES ('CUSTOMER','購入者'), ('STAFF','店舗スタッフ'), ('ADMIN','管理者');
COMMIT;
