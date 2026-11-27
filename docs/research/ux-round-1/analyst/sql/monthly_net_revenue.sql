-- Monthly net revenue, Postgres
WITH order_refunds AS (
  SELECT order_id, SUM(refund_amount) AS refunded
  FROM finance.refunds
  GROUP BY order_id
)
SELECT
  DATE_TRUNC('month', o.created_at)::date             AS month,
  COUNT(DISTINCT o.order_id)                          AS n_orders,
  SUM(o.amount)                                       AS gross_revenue,
  SUM(o.amount - COALESCE(r.refunded, 0))             AS net_revenue
FROM finance.orders o
LEFT JOIN order_refunds r ON r.order_id = o.order_id
WHERE o.status <> 'cancelled'
  AND o.created_at >= '2024-01-01'
GROUP BY 1
ORDER BY 1;
