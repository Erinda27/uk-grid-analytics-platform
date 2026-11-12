{{
  config(
    materialized  = 'table',
    cluster_by    = ['fetch_date'],
    description   = 'Fact table — half-hourly carbon intensity per region. Grain: fetch_date × settlement_period × region_id. The Carbon Intensity API provides both actual and forecast figures; actual is NULL for future periods.'
  )
}}

SELECT
    {{ dbt_utils.generate_surrogate_key(['fetch_date', 'settlement_period', 'region_id']) }}
                                            AS carbon_intensity_key,

    CONCAT(fetch_date::VARCHAR, '_', LPAD(settlement_period::VARCHAR, 2, '0'))
                                            AS date_period_key,
    region_id,
    fetch_date,
    settlement_period,
    period_from_ts,
    intensity_actual_gco2,
    intensity_forecast_gco2,
    intensity_index,

    -- Carbon band using the governance UDF
    UKGRID_DB.MARTS.FN_CARBON_INTENSITY_BAND(intensity_actual_gco2)
                                            AS intensity_band

FROM {{ ref('stg_carbon_intensity') }}
