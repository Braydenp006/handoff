"""Build a customer order summary from sqlite."""


def summarize(conn, order_ids):
    rows = []
    for oid in order_ids:
        order = conn.execute(
            "SELECT customer_id, total_cents FROM orders WHERE id = ?", (oid,)
        ).fetchone()
        if order is None:
            continue
        customer = conn.execute(
            "SELECT name FROM customers WHERE id = ?", (order[0],)
        ).fetchone()
        rows.append(
            {
                "order_id": oid,
                "customer": customer[0],
                "total_cents": order[1],
            }
        )
    return rows
