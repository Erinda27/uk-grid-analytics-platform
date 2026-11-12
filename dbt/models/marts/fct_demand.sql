{{
  config(
    materialized  = 'table',
    cluster_by    = ['settlement_date'],
    description   = 'Fact table — half-hourly national demand + interconnector flows. Grain: one row per settlement_date × settlement_period.'
  )
}}

SELECT
    {{ dbt_utils.generate_surrogate_key(['settlement_date', 'settlement_period']) }}
                                             AS demand_key,
    CONCAT(settlement_date::VARCHAR, '_', LPAD(settlement_period::VARCHAR, 2, '0'))
                                             AS date_period_key,

    settlement_date,
    settlement_period,

    -- Demand figures
    nd_mw,
    tsd_mw,
    england_wales_demand_mw,
    embedded_wind_generation_mw,
    embedded_solar_generation_mw,

    -- Interconnector flows (positive = GB import)
    ifa_flow_mw,
    ifa2_flow_mw,
    britned_flow_mw,
    nemo_link_flow_mw,
    nsl_flow_mw,
    net_interconnector_flow_mw

FROM {{ ref('stg_demand') }}
