{{
  config(
    materialized = 'dynamic_table',
    target_lag   = '1 hour',
    snowflake_warehouse = 'UKGRID_TRANSFORM_WH',
    description  = 'Rolling 24-hour renewable summary — updated hourly. The lag is set at 1 hour because this is a reporting view, not a trading signal. If this were feeding a live energy dashboard, you would want 15 minutes; for a portfolio demo, 1 hour is the right balance between freshness and credit cost.'
  )
}}

WITH recent AS (
    SELECT *
    FROM {{ ref('int_half_hourly_grid') }}
    WHERE settlement_date >= DATEADD('day', -2, CURRENT_DATE())
),

hourly AS (
    SELECT
        settlement_date,
        settlement_period,
        renewable_generation_mw,
        zero_carbon_generation_mw,
        total_generation_mw,
        renewable_pct,
        coal_mw,
        wind_mw,
        nuclear_mw,
        nd_mw,
        intensity_actual_gco2,
        intensity_index
    FROM recent
),

rolling AS (
    SELECT
        settlement_date,
        settlement_period,

        -- Current period
        renewable_pct,
        intensity_actual_gco2,
        intensity_index,
        coal_mw,
        wind_mw,
        nuclear_mw,
        nd_mw,

        -- Rolling 48-period (24-hour) window averages
        AVG(renewable_pct)        OVER (
            ORDER BY settlement_date, settlement_period
            ROWS BETWEEN 47 PRECEDING AND CURRENT ROW
        )                                              AS rolling_24h_renewable_pct,

        AVG(intensity_actual_gco2) OVER (
            ORDER BY settlement_date, settlement_period
            ROWS BETWEEN 47 PRECEDING AND CURRENT ROW
        )                                              AS rolling_24h_avg_intensity_gco2,

        SUM(coal_mw)              OVER (
            ORDER BY settlement_date, settlement_period
            ROWS BETWEEN 47 PRECEDING AND CURRENT ROW
        )                                              AS rolling_24h_coal_mwh,

        -- Peak demand this period
        nd_mw                                          AS current_demand_mw,

        CURRENT_TIMESTAMP()                            AS _refreshed_at

    FROM hourly
)

SELECT * FROM rolling
ORDER BY settlement_date DESC, settlement_period DESC
