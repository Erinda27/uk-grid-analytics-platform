{% snapshot dim_fuel_type_snapshot %}

{{
    config(
        target_schema   = 'MARTS',
        unique_key      = 'fuel_type_code',
        strategy        = 'check',
        check_cols      = ['fuel_type_name', 'energy_category', 'is_low_carbon', 'decommission_date'],
        invalidate_hard_deletes = True
    )
}}

/*
  SCD Type 2 on fuel type reference. The main use case is tracking coal's
  decommission_date being populated once the last plant closes. If the energy
  category for an existing fuel type changes (e.g. a biomass unit gets reclassified),
  we want the history preserved so historical generation can be reanalysed
  under either classification.

  In practice this table changes maybe twice a year. The snapshot is cheap.
*/

SELECT
    fuel_type_code,
    fuel_type_name,
    energy_category,
    is_low_carbon,
    decommission_date
FROM {{ ref('stg_fuel_types') }}

{% endsnapshot %}
