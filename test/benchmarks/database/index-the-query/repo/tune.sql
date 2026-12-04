-- Applied after schema.sql. Keep only CREATE INDEX statements here.

CREATE INDEX idx_orders_placed_at ON orders (placed_at);
