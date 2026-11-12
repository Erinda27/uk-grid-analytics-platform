{{
  config(
    materialized = 'view',
    description  = 'Cleaned half-hourly generation mix — casts, settlement period guard, negative generation allowed for interconnectors and pumped storage'
  )
}}

SELECT
    settlement_date::DATE                        AS settlement_date,
    settlement_period::INTEGER                   AS settlement_period,
    UPPER(TRIM(fuel_type))                       AS fuel_type,
    generation_mw::NUMBER(12, 2)                 AS generation_mw,
    _loaded_at
FROM {{ source('ukgrid_raw', 'raw_generation_mix') }}
WHERE settlement_date IS NOT NULL
  AND settlement_period BETWEEN 1 AND 50
  AND fuel_type IS NOT NULL
