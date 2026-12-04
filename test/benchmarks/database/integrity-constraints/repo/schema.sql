CREATE TABLE products (
  sku TEXT,
  name TEXT,
  price_cents INTEGER
);

CREATE TABLE warehouses (
  id INTEGER,
  code TEXT
);

CREATE TABLE stock (
  product_sku TEXT,
  warehouse_id INTEGER,
  quantity INTEGER
);

CREATE TABLE reservations (
  id INTEGER PRIMARY KEY,
  product_sku TEXT,
  warehouse_id INTEGER,
  quantity INTEGER,
  expires_at INTEGER
);
