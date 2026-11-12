{{
  config(
    materialized = 'view',
    description  = 'Generation mix joined with fuel type reference. The join is LEFT because BMRS occasionally introduces new fuel type codes before the reference file is updated.'
  )
}}

SELECT
    g.settlement_date,
    g.settlement_period,
    g.fuel_type,
    g.generation_mw,

    -- From fuel type reference
    COALESCE(f.fuel_type_name, g.fuel_type)   AS fuel_type_name,
    COALESCE(f.energy_category, 'unknown')     AS energy_category,
    COALESCE(f.is_low_carbon, FALSE)           AS is_low_carbon,
    f.decommission_date,

    -- Derived flags
    energy_category IN ('renewable', 'nuclear')           AS is_zero_carbon,
    energy_category = 'renewable'                         AS is_renewable,
    energy_category = 'interconnector'                    AS is_interconnector,
    decommission_date IS NOT NULL
        AND decommission_date <= g.settlement_date        AS is_decommissioned

FROM {{ ref('stg_generation_mix') }} g
LEFT JOIN {{ ref('stg_fuel_types') }} f
    ON g.fuel_type = f.fuel_type_code
