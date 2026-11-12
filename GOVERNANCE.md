# Data Governance

## Role hierarchy

Two-layer RBAC. Access roles hold object privileges; functional roles hold access roles and are granted to users.

```
ACCOUNTADMIN
    └── SYSADMIN
            └── FR_UKGRID_LOADER        (data engineers running loads)
            └── FR_UKGRID_TRANSFORMER   (dbt service account)
            └── FR_UKGRID_ANALYST       (analysts, BI tools)
            └── FR_UKGRID_TRADING_ANALYST (trading desk, full interconnector visibility)
                    │
                    └── AR_UKGRID_RAW_LOADER      → RAW schema full access
                    └── AR_UKGRID_TRANSFORMER     → STAGING + INTERMEDIATE full access
                    └── AR_UKGRID_ANALYST_READ    → MARTS SELECT only
                    └── AR_UKGRID_TRADING_READ    → MARTS SELECT + unmasked interconnector flows
```

FUTURE GRANTS are set on all schemas. Any table a dbt run creates is automatically accessible to the right roles — no manual GRANT needed after a new model ships.

---

## Dynamic masking: interconnector flows

Interconnector flow values (IFA, IFA2, BritNed, NEMO Link, North Sea Link) are masked for non-trading roles:

| Role | Visible value |
|------|--------------|
| FR_UKGRID_TRADING_ANALYST | Exact MW |
| FR_UKGRID_ANALYST | Rounded to nearest 100 MW |

Rationale: even though ESO publishes this data publicly, the moment it's loaded into a corporate Snowflake account it becomes an internal asset. Trading desks derive commercial signals from precise interconnector positions. 100 MW resolution is enough for carbon/demand analysis without exposing exact positions to roles that don't need them.

---

## Object tags

| Tag | Schema | Values |
|-----|--------|--------|
| `TAG_DATA_QUALITY` | MARTS | `provisional`, `initial_settlement`, `final_settlement`, `reference` |
| `TAG_COMMERCIAL_SENSITIVITY` | MARTS | `public`, `internal`, `restricted` |

BMRS data goes through multiple settlement runs. The `provisional` tag marks data loaded before the final settlement run is published. Downstream queries can filter on this tag to exclude unreconciled data from production reports.

---

## Row access policy: dim_region

Regional carbon intensity data is scoped by role via `RAP_DIM_REGION_BY_ROLE`. The mapping table (`RAP_REGION_ACCESS_MAP`) controls which DNO regions each role can see.

Currently all analyst roles see all 14 regions plus national. The policy exists so that regional access can be restricted per role without schema changes — just add/remove rows from the mapping table.

---

## UDF: FN_CARBON_INTENSITY_BAND

Maps raw gCO2eq/kWh to the five-band scale used in National Grid's own public reporting:

| Range | Band |
|-------|------|
| ≤ 50 | very low |
| 51–100 | low |
| 101–200 | moderate |
| 201–300 | high |
| > 300 | very high |

Applied in `fct_carbon_intensity` to give analysts a categorical field without hardcoding the thresholds in every query.

---

## Useful audit queries

```sql
-- Check masking policy assignments
SELECT * FROM INFORMATION_SCHEMA.POLICY_REFERENCES
WHERE POLICY_DB = 'UKGRID_DB' AND POLICY_KIND = 'MASKING_POLICY';

-- Check row access policy assignments
SELECT * FROM INFORMATION_SCHEMA.POLICY_REFERENCES
WHERE POLICY_DB = 'UKGRID_DB' AND POLICY_KIND = 'ROW_ACCESS_POLICY';

-- Role privilege summary
SELECT grantee_name, privilege, granted_on, name
FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_ROLES
WHERE name LIKE '%UKGRID%'
ORDER BY grantee_name, granted_on;
```
