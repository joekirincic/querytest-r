WITH new_rows AS (
    SELECT order_id, customer_id, amount, updated_at
    FROM raw.orders
    WHERE updated_at > (SELECT COALESCE(MAX(updated_at), TIMESTAMP '1900-01-01') FROM analytics.fct_orders)
),
scd AS (
    SELECT n.*, d.segment
    FROM new_rows n
    LEFT JOIN analytics.dim_customer_scd d
      ON d.customer_id = n.customer_id
     AND n.updated_at >= d.valid_from
     AND n.updated_at <  COALESCE(d.valid_to, TIMESTAMP '9999-12-31')
)
SELECT order_id, customer_id, CAST(customer_id AS VARCHAR) AS customer_key, segment, ROUND(amount, 2) AS amount
FROM scd
ORDER BY order_id
