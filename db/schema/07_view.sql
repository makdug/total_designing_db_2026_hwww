-- ============================================================================
-- Файл 07. Представление how_much_money (FOOD-108).
-- ============================================================================

SET search_path TO ustimenko_food, exts;

-- ----------------------------------------------------------------------------
-- how_much_money — помесячный отчёт «сколько денег» по доставленным заказам.
-- Колонки — контракт с бэкендом (BR-13.2).
-- Непрерывная серия месяцев строится рекурсивным CTE (BR-11.9): от первого
-- месяца с доставленными заказами до последнего; месяцы без заказов дают нули.
-- «Комиссия за предыдущий месяц» — через LAG (BR-11.9).
-- ----------------------------------------------------------------------------
CREATE VIEW how_much_money AS
WITH RECURSIVE bound AS (
    SELECT date_trunc('month', min(o.order_timestamp))::date AS m_min,
           date_trunc('month', max(o.order_timestamp))::date AS m_max
      FROM "order" o
     WHERE o.status = 'доставлен'
),
months AS (
    SELECT b.m_min AS m
      FROM bound b
     WHERE b.m_min IS NOT NULL
    UNION ALL
    SELECT (mm.m + interval '1 month')::date
      FROM months mm
      JOIN bound b ON true
     WHERE mm.m < b.m_max
),
orders_agg AS (
    SELECT date_trunc('month', o.order_timestamp)::date AS m,
           sum(o.order_amount) AS s_no,
           sum(o.total_amount)  AS s_with
      FROM "order" o
     WHERE o.status = 'доставлен'
     GROUP BY 1
),
pay_agg AS (
    SELECT make_date(cp.year, cp.month, 1) AS m,
           sum(cp.amount) AS pay
      FROM courier_pay cp
     GROUP BY 1
)
SELECT to_char(mm.m, 'YYYY-MM') AS year_month,
       coalesce(oa.s_no, 0)   AS sum_no_commission,
       coalesce(oa.s_with, 0) AS sum_with_commission,
       coalesce(oa.s_with, 0) - coalesce(oa.s_no, 0) AS commission,
       lag(coalesce(oa.s_with, 0) - coalesce(oa.s_no, 0))
           OVER (ORDER BY mm.m) AS prev_commission,
       (coalesce(oa.s_with, 0) - coalesce(oa.s_no, 0))
       - lag(coalesce(oa.s_with, 0) - coalesce(oa.s_no, 0))
           OVER (ORDER BY mm.m) AS commission_diff,
       coalesce(pa.pay, 0) AS courier_pay,
       (coalesce(oa.s_with, 0) - coalesce(oa.s_no, 0))
       - coalesce(pa.pay, 0) AS net_profit
  FROM months mm
  LEFT JOIN orders_agg oa ON oa.m = mm.m
  LEFT JOIN pay_agg    pa ON pa.m = mm.m
 ORDER BY mm.m;
