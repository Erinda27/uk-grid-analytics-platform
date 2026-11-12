{{
  config(
    materialized = 'view',
    description  = 'Cleaned fuel type reference — BMRS codes with categories and low-carbon flag'
  )
}}

SELECT
    UPPER(TRIM(fuel_type_code))    AS fuel_type_code,
    TRIM(fuel_type_name)           AS fuel_type_name,
    LOWER(TRIM(energy_category))   AS energy_category,
    is_low_carbon::BOOLEAN         AS is_low_carbon,
    decommission_date::DATE        AS decommission_date,
    _loaded_at
FROM {{ source('ukgrid_raw', 'raw_fuel_type_ref') }}
WHERE fuel_type_code IS NOT NULL
