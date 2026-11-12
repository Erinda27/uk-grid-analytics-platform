{{
  config(
    materialized = 'table',
    description  = 'Fuel type dimension — enriched BMRS codes with renewable classification and decommission status. Coal left in with decommission_date populated after Sept 2024 closure.'
  )
}}

SELECT
    {{ dbt_utils.generate_surrogate_key(['fuel_type_code']) }}   AS fuel_type_key,
    fuel_type_code,
    fuel_type_name,
    energy_category,
    is_low_carbon,
    decommission_date,
    decommission_date IS NOT NULL                                 AS is_decommissioned,
    CASE
        WHEN energy_category = 'renewable'      THEN 'green'
        WHEN energy_category = 'nuclear'        THEN 'low-carbon'
        WHEN energy_category = 'storage'        THEN 'flexible'
        WHEN energy_category = 'interconnector' THEN 'import-export'
        ELSE 'fossil'
    END                                                           AS fuel_category_label
FROM {{ ref('stg_fuel_types') }}
