{{
  config(
    materialized = 'table',
    description  = 'Calendar + settlement period dimension. Settlement periods are the unit of analysis in GB electricity markets — 48 half-hours per day, 50 on clock-change days. Peak/off-peak flags match Ofgem definitions.'
  )
}}

WITH date_spine AS (
    {{ dbt_utils.date_spine(
        datepart   = "day",
        start_date = "cast('2020-01-01' as date)",
        end_date   = "cast('2026-01-01' as date)"
    ) }}
),

-- Generate 48 settlement periods per day (some days have 50 — handled at data time)
periods AS (
    SELECT seq4() + 1 AS settlement_period
    FROM TABLE(GENERATOR(ROWCOUNT => 50))
),

joined AS (
    SELECT
        d.date_day                                                AS calendar_date,
        p.settlement_period,
        CONCAT(d.date_day::VARCHAR, '_', LPAD(p.settlement_period::VARCHAR, 2, '0'))
                                                                  AS date_period_key,
        EXTRACT(YEAR  FROM d.date_day)                            AS year,
        EXTRACT(MONTH FROM d.date_day)                            AS month,
        EXTRACT(DAY   FROM d.date_day)                            AS day,
        EXTRACT(QUARTER FROM d.date_day)                          AS quarter,
        EXTRACT(DAYOFWEEK FROM d.date_day)                        AS day_of_week,
        DAYNAME(d.date_day)                                       AS day_name,
        MONTHNAME(d.date_day)                                     AS month_name,
        d.date_day = LAST_DAY(d.date_day)                         AS is_month_end,
        DAYOFWEEK(d.date_day) IN (0, 6)                           AS is_weekend,

        -- Settlement period time window
        TIMEADD('minute', (p.settlement_period - 1) * 30, '00:00:00'::TIME)  AS period_start_time,
        TIMEADD('minute', p.settlement_period * 30, '00:00:00'::TIME)         AS period_end_time,

        -- Peak / off-peak — Ofgem-aligned definition:
        -- Peak = weekday 07:00–19:00 (periods 15–38), not public holiday.
        -- This is a simplification; exact peak windows vary by supplier.
        CASE
            WHEN DAYOFWEEK(d.date_day) NOT IN (0, 6)
                 AND p.settlement_period BETWEEN 15 AND 38
                THEN 'peak'
            ELSE 'off_peak'
        END                                                        AS peak_period_flag,

        -- Winter / summer for seasonal analysis
        CASE
            WHEN EXTRACT(MONTH FROM d.date_day) IN (11, 12, 1, 2) THEN 'winter'
            WHEN EXTRACT(MONTH FROM d.date_day) IN (3, 4, 9, 10)  THEN 'shoulder'
            ELSE 'summer'
        END                                                        AS season

    FROM date_spine d
    CROSS JOIN periods p
    WHERE p.settlement_period <= 48   -- standard days; 49/50 appear in data for DST
)

SELECT * FROM joined
