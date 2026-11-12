{{
  config(
    materialized = 'view',
    description  = 'Flattened Carbon Intensity API responses — one row per half-hour period. The API returns {from, to, intensity: {actual, forecast, index}} for each half-hour.'
  )
}}

WITH raw AS (
    SELECT
        fetch_date,
        region_id,
        response_payload,
        _fetched_at
    FROM {{ source('ukgrid_raw', 'raw_carbon_intensity') }}
    WHERE response_payload IS NOT NULL
),

-- The Carbon Intensity API wraps national data as:
-- {"data": [{"from": "...", "to": "...", "intensity": {"actual": N, "forecast": N, "index": "..."}}]}
-- Regional adds a regionid and dnoregion field inside each data element.
flattened AS (
    SELECT
        r.fetch_date,
        r.region_id,
        f.value:from::VARCHAR                        AS period_from,
        f.value:to::VARCHAR                          AS period_to,
        TRY_TO_TIMESTAMP_NTZ(f.value:from::VARCHAR)  AS period_from_ts,
        -- Settlement period: derived from the half-hour slot within the day
        -- Period 1 = 00:00–00:30, etc. The API uses UTC timestamps.
        EXTRACT(HOUR FROM TRY_TO_TIMESTAMP_NTZ(f.value:from::VARCHAR)) * 2
            + CASE WHEN EXTRACT(MINUTE FROM TRY_TO_TIMESTAMP_NTZ(f.value:from::VARCHAR)) >= 30
                   THEN 2 ELSE 1 END                  AS settlement_period,
        f.value:intensity:actual::NUMBER(8, 2)        AS intensity_actual_gco2,
        f.value:intensity:forecast::NUMBER(8, 2)      AS intensity_forecast_gco2,
        f.value:intensity:index::VARCHAR              AS intensity_index,
        r._fetched_at
    FROM raw r,
    LATERAL FLATTEN(input => r.response_payload:national:data) f
)

SELECT
    fetch_date,
    region_id,
    period_from_ts,
    settlement_period,
    intensity_actual_gco2,
    intensity_forecast_gco2,
    intensity_index,
    _fetched_at
FROM flattened
WHERE period_from_ts IS NOT NULL
  AND settlement_period BETWEEN 1 AND 50
