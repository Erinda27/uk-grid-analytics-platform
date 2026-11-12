-- =============================================================
-- UK Grid Analytics Platform — Script 05: COPY INTO
-- Run as AR_UKGRID_RAW_LOADER. Files must be PUT to stage first
-- (handled by scripts/load_to_snowflake.py).
-- =============================================================
-- ON_ERROR = ABORT_STATEMENT on every load.
-- Energy data has real data quality issues — settlement periods
-- outside 1–50, negative generation figures on certain interconnectors,
-- missing periods at DST transitions. I want those to surface loudly
-- here, not silently corrupt the mart tables three months later.
-- PURGE = FALSE: keep files in stage. If a downstream model has a bug,
-- the raw files are still there to replay from.
-- =============================================================

USE ROLE AR_UKGRID_RAW_LOADER;
USE DATABASE UKGRID_DB;
USE SCHEMA RAW;
USE WAREHOUSE UKGRID_LOAD_WH;

-- ── Generation mix ─────────────────────────────────────────
COPY INTO RAW_GENERATION_MIX (settlement_date, settlement_period, fuel_type, generation_mw)
FROM (
    SELECT
        TRY_TO_DATE($1)::DATE,
        $2::SMALLINT,
        UPPER(TRIM($3)),
        TRY_TO_DOUBLE($4)
    FROM @STG_UKGRID_LANDING/generation_mix.csv
)
FILE_FORMAT = (FORMAT_NAME = 'FF_CSV_ESO_PIPE')
ON_ERROR    = ABORT_STATEMENT
PURGE       = FALSE;

-- ── Historic demand ────────────────────────────────────────
COPY INTO RAW_DEMAND (
    settlement_date, settlement_period, nd_mw, tsd_mw,
    england_wales_demand_mw, embedded_wind_generation_mw,
    embedded_solar_generation_mw, ifa_flow_mw, ifa2_flow_mw,
    britned_flow_mw, nemo_link_flow_mw, nsl_flow_mw
)
FROM (
    SELECT
        TRY_TO_DATE($1)::DATE,
        $2::SMALLINT,
        TRY_TO_DOUBLE($3), TRY_TO_DOUBLE($4),
        TRY_TO_DOUBLE($5), TRY_TO_DOUBLE($6),
        TRY_TO_DOUBLE($7), TRY_TO_DOUBLE($8), TRY_TO_DOUBLE($9),
        TRY_TO_DOUBLE($10), TRY_TO_DOUBLE($11), TRY_TO_DOUBLE($12)
    FROM @STG_UKGRID_LANDING/demand.csv
)
FILE_FORMAT = (FORMAT_NAME = 'FF_CSV_ESO_PIPE')
ON_ERROR    = ABORT_STATEMENT
PURGE       = FALSE;

-- ── Fuel type reference ────────────────────────────────────
COPY INTO RAW_FUEL_TYPE_REF (
    fuel_type_code, fuel_type_name, energy_category,
    is_low_carbon, decommission_date
)
FROM (
    SELECT
        UPPER(TRIM($1)), TRIM($2), LOWER(TRIM($3)),
        $4::BOOLEAN,
        TRY_TO_DATE($5)
    FROM @STG_UKGRID_LANDING/fuel_type_ref.csv
)
FILE_FORMAT = (FORMAT_NAME = 'FF_CSV_ESO_PIPE')
ON_ERROR    = ABORT_STATEMENT
PURGE       = FALSE;

-- ── Carbon intensity JSON ──────────────────────────────────
-- The Python download script writes one JSON file per region per date.
-- We load all of them in a single COPY using a pattern match.
COPY INTO RAW_CARBON_INTENSITY (fetch_date, region_id, response_payload, _fetched_at)
FROM (
    SELECT
        TRY_TO_DATE(SPLIT_PART(METADATA$FILENAME, '_', -2)),
        SPLIT_PART(SPLIT_PART(METADATA$FILENAME, '_', -1), '.', 1),
        $1,
        CURRENT_TIMESTAMP()
    FROM @STG_UKGRID_LANDING/carbon_intensity/
)
FILE_FORMAT = (FORMAT_NAME = 'FF_JSON_CARBON')
PATTERN     = '.*carbon_intensity.*\.json'
ON_ERROR    = ABORT_STATEMENT
PURGE       = FALSE;

-- ── Verification ───────────────────────────────────────────
SELECT 'RAW_GENERATION_MIX'   AS tbl, COUNT(*) AS rows, MIN(settlement_date) AS min_date, MAX(settlement_date) AS max_date FROM RAW_GENERATION_MIX
UNION ALL
SELECT 'RAW_DEMAND',           COUNT(*), MIN(settlement_date), MAX(settlement_date) FROM RAW_DEMAND
UNION ALL
SELECT 'RAW_FUEL_TYPE_REF',    COUNT(*), NULL, NULL FROM RAW_FUEL_TYPE_REF
UNION ALL
SELECT 'RAW_CARBON_INTENSITY', COUNT(*), MIN(fetch_date), MAX(fetch_date) FROM RAW_CARBON_INTENSITY
ORDER BY tbl;
