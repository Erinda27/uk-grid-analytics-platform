{{
  config(
    materialized = 'view',
    description  = 'Cleaned half-hourly demand + interconnector flows. Interconnector flows are signed: positive = import into GB, negative = export.'
  )
}}

SELECT
    settlement_date::DATE                                AS settlement_date,
    settlement_period::INTEGER                           AS settlement_period,
    nd_mw::NUMBER(12, 2)                                 AS nd_mw,
    tsd_mw::NUMBER(12, 2)                                AS tsd_mw,
    england_wales_demand_mw::NUMBER(12, 2)               AS england_wales_demand_mw,
    embedded_wind_generation_mw::NUMBER(12, 2)           AS embedded_wind_generation_mw,
    embedded_solar_generation_mw::NUMBER(12, 2)          AS embedded_solar_generation_mw,
    ifa_flow_mw::NUMBER(10, 2)                           AS ifa_flow_mw,
    ifa2_flow_mw::NUMBER(10, 2)                          AS ifa2_flow_mw,
    britned_flow_mw::NUMBER(10, 2)                       AS britned_flow_mw,
    nemo_link_flow_mw::NUMBER(10, 2)                     AS nemo_link_flow_mw,
    nsl_flow_mw::NUMBER(10, 2)                           AS nsl_flow_mw,
    -- Derived: net interconnector position (positive = net import)
    COALESCE(ifa_flow_mw, 0)
        + COALESCE(ifa2_flow_mw, 0)
        + COALESCE(britned_flow_mw, 0)
        + COALESCE(nemo_link_flow_mw, 0)
        + COALESCE(nsl_flow_mw, 0)                      AS net_interconnector_flow_mw,
    _loaded_at
FROM {{ source('ukgrid_raw', 'raw_demand') }}
WHERE settlement_date IS NOT NULL
  AND settlement_period BETWEEN 1 AND 50
  AND nd_mw IS NOT NULL
