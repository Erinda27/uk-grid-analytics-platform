{{
  config(
    materialized = 'view',
    description  = 'Per-settlement-period grid summary — total generation by category, demand, net interconnector position, and carbon intensity joined together. This is the backbone of every mart fact table.'
  )
}}

WITH gen_pivot AS (
    SELECT
        settlement_date,
        settlement_period,
        SUM(generation_mw)                                                 AS total_generation_mw,
        SUM(CASE WHEN is_renewable  THEN generation_mw ELSE 0 END)         AS renewable_generation_mw,
        SUM(CASE WHEN is_zero_carbon THEN generation_mw ELSE 0 END)        AS zero_carbon_generation_mw,
        SUM(CASE WHEN energy_category = 'fossil' THEN generation_mw
                 ELSE 0 END)                                               AS fossil_generation_mw,
        SUM(CASE WHEN fuel_type = 'WIND'  THEN generation_mw ELSE 0 END)   AS wind_mw,
        SUM(CASE WHEN fuel_type = 'NUCLEAR' THEN generation_mw ELSE 0 END) AS nuclear_mw,
        SUM(CASE WHEN fuel_type = 'CCGT'  THEN generation_mw ELSE 0 END)   AS gas_ccgt_mw,
        SUM(CASE WHEN fuel_type = 'COAL'  THEN generation_mw ELSE 0 END)   AS coal_mw,
        SUM(CASE WHEN fuel_type = 'BIOMASS' THEN generation_mw ELSE 0 END) AS biomass_mw
    FROM {{ ref('int_generation_enriched') }}
    WHERE NOT is_interconnector   -- interconnectors tracked via demand file
    GROUP BY 1, 2
)

SELECT
    g.settlement_date,
    g.settlement_period,

    -- Generation totals
    g.total_generation_mw,
    g.renewable_generation_mw,
    g.zero_carbon_generation_mw,
    g.fossil_generation_mw,
    g.wind_mw,
    g.nuclear_mw,
    g.gas_ccgt_mw,
    g.coal_mw,
    g.biomass_mw,

    -- Renewable share (guard against divide-by-zero on empty periods)
    CASE WHEN g.total_generation_mw > 0
         THEN ROUND(g.renewable_generation_mw / g.total_generation_mw * 100, 2)
         ELSE NULL END                                AS renewable_pct,

    -- Demand
    d.nd_mw,
    d.tsd_mw,
    d.embedded_wind_generation_mw,
    d.embedded_solar_generation_mw,
    d.net_interconnector_flow_mw,
    d.ifa_flow_mw,
    d.ifa2_flow_mw,
    d.britned_flow_mw,
    d.nemo_link_flow_mw,
    d.nsl_flow_mw,

    -- Carbon intensity
    ci.intensity_actual_gco2,
    ci.intensity_index

FROM gen_pivot g
LEFT JOIN {{ ref('stg_demand') }} d
    ON g.settlement_date   = d.settlement_date
   AND g.settlement_period = d.settlement_period
LEFT JOIN {{ ref('stg_carbon_intensity') }} ci
    ON g.settlement_date   = ci.fetch_date
   AND g.settlement_period = ci.settlement_period
   AND ci.region_id        = 'national'
