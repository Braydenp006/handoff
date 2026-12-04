"""Read queries used by the storefront dashboard."""


def recent_orders(conn, customer_id, since, limit=20):
    return [
        dict(row)
        for row in conn.execute(
            """
            SELECT id, placed_at, status
              FROM orders
             WHERE customer_id = ? AND placed_at >= ?
             ORDER BY placed_at DESC
             LIMIT ?
            """,
            (customer_id, since, limit),
        )
    ]


def order_total_cents(conn, order_id):
    row = conn.execute(
        "SELECT COALESCE(SUM(quantity * unit_cents), 0) "
        "FROM order_items WHERE order_id = ?",
        (order_id,),
    ).fetchone()
    return row[0]
