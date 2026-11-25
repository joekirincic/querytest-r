-- dbt-style model: dedup raw orders, join to customer dim (SCD2), compute money
WITH src AS (
    SELECT
        o.order_id,
        o.customer_id,
        o.amount,
        o.currency,
        o.status,
        o.updated_at,
        ROW_NUMBER() OVER (PARTITION BY o.order_id ORDER BY o.updated_at DESC) AS rn
    FROM raw.orders AS o
),
latest AS (
    SELECT * FROM src WHERE rn = 1
),
cust AS (
    SELECT customer_id, segment, valid_from, valid_to
    FROM analytics.dim_customer
    WHERE is_current
),
joined AS (
    SELECT
        l.order_id,
        l.customer_id,
        COALESCE(c.segment, 'unknown') AS segment,
        l.amount,
        l.status,
        l.updated_at
    FROM latest l
    LEFT JOIN cust c ON c.customer_id = l.customer_id
)
SELECT
    order_id,
    customer_id,
    segment,
    amount,
    CASE WHEN status = 'refunded' THEN -amount ELSE amount END AS signed_amount,
    updated_at,
    DATE_TRUNC('day', updated_at AT TIME ZONE 'America/New_York') AS order_date_local
FROM joined
ORDER BY order_id
