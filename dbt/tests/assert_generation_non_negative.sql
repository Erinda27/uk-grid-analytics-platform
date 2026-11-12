/*
  Custom singular test: generation_mw should be >= 0 for all non-interconnector,
  non-pumped-storage fuel types.

  Interconnectors and pumped storage can legitimately be negative:
  - Interconnectors: negative = GB export, positive = GB import
  - PS (pumped storage): negative when pumping (consuming grid energy to store it)

  Any other fuel type with negative generation is a data quality issue in the
  ESO source file and should be investigated before it corrupts mart aggregations.

  Returns rows that fail — a non-empty result set means the test fails.
*/

SELECT
    settlement_date,
    settlement_period,
    fuel_type,
    generation_mw
FROM {{ ref('stg_generation_mix') }}
WHERE generation_mw < 0
  AND fuel_type NOT IN ('PS', 'NPSHYD')   -- pumped storage can be negative when pumping
  AND fuel_type NOT LIKE 'INT%'            -- all interconnector codes start with INT
