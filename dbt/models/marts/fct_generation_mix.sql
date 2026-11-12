{{
  config(
    materialized  = 'table',
    cluster_by    = ['settlement_date'],
    description   = 'Fact table — half-hourly generation by fuel type. Grain: one row per settlement_date × settlement_period × fuel_type. FK to dim_date and dim_fuel_type.'
  )
}}

SELECT
    {{ dbt_utils.generate_surrogate_key([
        'g.settlement_date', 'g.settlement_period', 'g.fuel_type'
    ]) }}                                   AS generation_mix_key,

    -- Foreign keys
    CONCAT(g.settlement_date::VARCHAR, '_', LPAD(g.settlement_period::VARCHAR, 2, '0'))
                                            AS date_period_key,
    {{ dbt_utils.generate_surrogate_key(['g.fuel_type']) }}
                                            AS fuel_type_key,

    -- Degenerate dimensions
    g.settlement_date,
    g.settlement_period,
    g.fuel_type,

    -- Measures
    g.generation_mw,
    g.fuel_type_name,
    g.energy_category,
    g.is_low_carbon,
    g.is_renewable,
    g.is_zero_carbon,
    g.is_decommissioned

FROM {{ ref('int_generation_enriched') }} g
