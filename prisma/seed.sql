-- Local fictional data only. Executed inside the seed runner's transaction.
-- IDs are intentionally stable. Re-running does not reset existing records.
SET LOCAL search_path TO ec, pg_catalog;

INSERT INTO tax_categories (id, code, name, rate_bps) VALUES
  ('00000000-0000-4000-8000-000000000101','DEMO_FOOD','食品（デモ）',800),
  ('00000000-0000-4000-8000-000000000102','DEMO_GENERAL','一般商品（デモ）',1000)
ON CONFLICT (id) DO NOTHING;

INSERT INTO categories (id, slug, name, sort_order) VALUES
  ('00000000-0000-4000-8000-000000000201','demo-baked-goods','焼き菓子',1),
  ('00000000-0000-4000-8000-000000000202','demo-coffee','コーヒー',2),
  ('00000000-0000-4000-8000-000000000203','demo-gift','ギフト',3)
ON CONFLICT (id) DO NOTHING;

INSERT INTO products (id, slug, name, description, status, tax_category_id, published_at) VALUES
  ('00000000-0000-4000-8000-000000000301','demo-financier','フィナンシェ','発酵バター香る焼き菓子','PUBLISHED','00000000-0000-4000-8000-000000000101',now()),
  ('00000000-0000-4000-8000-000000000302','demo-coffee','ハウスブレンド','コーヒー豆','PUBLISHED','00000000-0000-4000-8000-000000000101',now()),
  ('00000000-0000-4000-8000-000000000303','demo-mug','セラミックマグ','日常使いの器','PUBLISHED','00000000-0000-4000-8000-000000000102',now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO product_categories (product_id,category_id) VALUES
  ('00000000-0000-4000-8000-000000000301','00000000-0000-4000-8000-000000000201'),
  ('00000000-0000-4000-8000-000000000301','00000000-0000-4000-8000-000000000203'),
  ('00000000-0000-4000-8000-000000000302','00000000-0000-4000-8000-000000000202'),
  ('00000000-0000-4000-8000-000000000303','00000000-0000-4000-8000-000000000203')
ON CONFLICT (product_id,category_id) DO NOTHING;

INSERT INTO variants (id,product_id,sku,option_values,option_key,price_minor,currency) VALUES
  ('00000000-0000-4000-8000-000000000401','00000000-0000-4000-8000-000000000301','DEMO-FIN-6','{"quantity":"6個"}','quantity=6',1800,'JPY'),
  ('00000000-0000-4000-8000-000000000402','00000000-0000-4000-8000-000000000301','DEMO-FIN-12','{"quantity":"12個"}','quantity=12',3400,'JPY'),
  ('00000000-0000-4000-8000-000000000403','00000000-0000-4000-8000-000000000302','DEMO-COF-200','{"weight":"200g"}','weight=200g',1400,'JPY'),
  ('00000000-0000-4000-8000-000000000404','00000000-0000-4000-8000-000000000303','DEMO-MUG-01','{}','',2500,'JPY')
ON CONFLICT (id) DO NOTHING;

-- Initial stock less the two items already sold in the fixture order.
INSERT INTO inventory (variant_id,quantity,reserved_quantity,low_stock_threshold) VALUES
  ('00000000-0000-4000-8000-000000000401',18,0,5),
  ('00000000-0000-4000-8000-000000000402',10,0,3),
  ('00000000-0000-4000-8000-000000000403',30,0,5),
  ('00000000-0000-4000-8000-000000000404',8,0,3)
ON CONFLICT (variant_id) DO NOTHING;

INSERT INTO customers (id,name,email) VALUES
  ('00000000-0000-4000-8000-000000000501','デモ購入者','customer@example.invalid')
ON CONFLICT (id) DO NOTHING;
INSERT INTO shipping_methods (id,code,name) VALUES
  ('00000000-0000-4000-8000-000000000601','DEMO_STANDARD','デモ配送')
ON CONFLICT (id) DO NOTHING;
INSERT INTO shipping_rules (id,method_id,country_code,region_code,currency,fee_minor,free_threshold_minor) VALUES
  ('00000000-0000-4000-8000-000000000602','00000000-0000-4000-8000-000000000601','JP','13','JPY',500,5000)
ON CONFLICT (id) DO NOTHING;

-- A simulated confirmed order. This is not a Stripe transaction.
-- 1,800 * 2 + 288 tax + 500 shipping + 50 shipping tax = 4,438 JPY.
INSERT INTO orders (id,order_number,checkout_key,customer_id,contact_email,status,currency,
  subtotal_minor,shipping_fee_minor,shipping_tax_rate_bps,shipping_tax_minor,tax_minor,total_minor,
  shipping_rule_id,shipping_method_snapshot,shipping_rule_snapshot,confirmed_at)
VALUES ('00000000-0000-4000-8000-000000000701','DEMO-0001','00000000-0000-4000-8000-000000000711',
  '00000000-0000-4000-8000-000000000501','customer@example.invalid','CONFIRMED','JPY',
  3600,500,1000,50,338,4438,'00000000-0000-4000-8000-000000000602','デモ配送','{"fee_minor":500,"region_code":"13"}',now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO order_addresses (order_id,recipient_name,country_code,postal_code,region_code,region_name,city,line1,phone)
VALUES ('00000000-0000-4000-8000-000000000701','デモ購入者','JP','000-0000','13','東京都','架空市','デモ町1-1','000-0000-0000')
ON CONFLICT (order_id) DO NOTHING;
INSERT INTO order_items (id,order_id,variant_id,product_name,sku,option_values,unit_price_minor,quantity,tax_category_code,tax_rate_bps,tax_minor,line_total_minor)
VALUES ('00000000-0000-4000-8000-000000000702','00000000-0000-4000-8000-000000000701','00000000-0000-4000-8000-000000000401',
  'フィナンシェ','DEMO-FIN-6','{"quantity":"6個"}',1800,2,'DEMO_FOOD',800,288,3888)
ON CONFLICT (id) DO NOTHING;
INSERT INTO stock_reservations (id,order_id,variant_id,quantity,status,expires_at)
VALUES ('00000000-0000-4000-8000-000000000703','00000000-0000-4000-8000-000000000701','00000000-0000-4000-8000-000000000401',2,'COMMITTED',now()+interval '30 minutes')
ON CONFLICT (id) DO NOTHING;
INSERT INTO inventory_movements (variant_id,quantity_delta,reserved_delta,reason,reference_id,operation_key) VALUES
  ('00000000-0000-4000-8000-000000000401',20,0,'DEMO_INITIAL',NULL,'demo:stock:401'),
  ('00000000-0000-4000-8000-000000000402',10,0,'DEMO_INITIAL',NULL,'demo:stock:402'),
  ('00000000-0000-4000-8000-000000000403',30,0,'DEMO_INITIAL',NULL,'demo:stock:403'),
  ('00000000-0000-4000-8000-000000000404',8,0,'DEMO_INITIAL',NULL,'demo:stock:404'),
  ('00000000-0000-4000-8000-000000000401',0,2,'DEMO_RESERVE','00000000-0000-4000-8000-000000000701','demo:reserve:701'),
  ('00000000-0000-4000-8000-000000000401',-2,-2,'DEMO_COMMIT','00000000-0000-4000-8000-000000000701','demo:sold:701')
ON CONFLICT (operation_key) DO NOTHING;
INSERT INTO payments (id,order_id,provider,attempt_key,amount_minor,currency,status,paid_at)
VALUES ('00000000-0000-4000-8000-000000000704','00000000-0000-4000-8000-000000000701','demo',
  '00000000-0000-4000-8000-000000000714',4438,'JPY','SUCCEEDED',now())
ON CONFLICT (id) DO NOTHING;
