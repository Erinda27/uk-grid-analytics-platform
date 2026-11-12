-- =============================================================
-- UK Grid Analytics Platform — Script 07: Governance Policies
-- Run as ACCOUNTADMIN.
-- =============================================================
-- Governance here is different from a consumer platform.
-- There's no PII — all data is public. The controls are about
-- data quality classification and commercial sensitivity of
-- interconnector flow positions.
--
-- Three controls:
-- 1. Dynamic masking on interconnector flows — mask exact MW values
--    for analyst roles; full visibility for trading analysts.
--    In production, interconnector positions carry commercial value
--    even when derived from public data.
-- 2. Row access policy on dim_region — regional teams see their own
--    DNO region plus national data; trading team sees everything.
-- 3. Object tags for data quality classification — provisional vs
--    final settlement data. BMRS reissues settlement runs; tags
--    make it easy to filter or flag unreconciled data.
-- =============================================================

USE ROLE ACCOUNTADMIN;
USE DATABASE UKGRID_DB;

-- ── Object tags ────────────────────────────────────────────
CREATE TAG IF NOT EXISTS UKGRID_DB.MARTS.TAG_DATA_QUALITY
    ALLOWED_VALUES 'provisional', 'initial_settlement', 'final_settlement', 'reference'
    COMMENT = 'BMRS settlement run classification — reconciliation stage of this data';

CREATE TAG IF NOT EXISTS UKGRID_DB.MARTS.TAG_COMMERCIAL_SENSITIVITY
    ALLOWED_VALUES 'public', 'internal', 'restricted'
    COMMENT = 'Commercial sensitivity classification for energy market data';

-- ── Dynamic masking on interconnector flows ─────────────────
-- Analyst roles see flows rounded to nearest 100 MW (directional signal,
-- not exact position). Trading analysts see the precise figure.
USE SCHEMA MARTS;

CREATE OR REPLACE MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW
    AS (flow_mw NUMBER) RETURNS NUMBER ->
    CASE
        WHEN CURRENT_ROLE() IN ('FR_UKGRID_TRADING_ANALYST', 'SYSADMIN') THEN flow_mw
        ELSE ROUND(flow_mw, -2)   -- round to nearest 100 MW
    END
    COMMENT = 'Masks exact interconnector flow MW for non-trading roles; rounds to 100 MW';

-- Apply after dbt creates fct_demand:
-- ALTER TABLE UKGRID_DB.MARTS.FCT_DEMAND
--     MODIFY COLUMN ifa_flow_mw   SET MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW;
-- ALTER TABLE UKGRID_DB.MARTS.FCT_DEMAND
--     MODIFY COLUMN ifa2_flow_mw  SET MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW;
-- ALTER TABLE UKGRID_DB.MARTS.FCT_DEMAND
--     MODIFY COLUMN britned_flow_mw SET MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW;
-- ALTER TABLE UKGRID_DB.MARTS.FCT_DEMAND
--     MODIFY COLUMN nemo_link_flow_mw SET MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW;
-- ALTER TABLE UKGRID_DB.MARTS.FCT_DEMAND
--     MODIFY COLUMN nsl_flow_mw   SET MASKING POLICY UKGRID_DB.MARTS.MP_MASK_INTERCONNECTOR_FLOW;

-- ── Row access policy on dim_region ────────────────────────
CREATE TABLE IF NOT EXISTS UKGRID_DB.MARTS.RAP_REGION_ACCESS_MAP (
    role_name  VARCHAR(100) NOT NULL,
    region_id  VARCHAR(5)   NOT NULL   -- 'national' or '1'..'14' (DNO regions)
)
COMMENT = 'Row access policy map — which regions each role may see in dim_region';

INSERT INTO UKGRID_DB.MARTS.RAP_REGION_ACCESS_MAP (role_name, region_id)
SELECT role_name, region_id FROM VALUES
    ('FR_UKGRID_ANALYST',         'national'),
    ('FR_UKGRID_ANALYST',         '1'), ('FR_UKGRID_ANALYST', '2'),
    ('FR_UKGRID_ANALYST',         '3'), ('FR_UKGRID_ANALYST', '4'),
    ('FR_UKGRID_ANALYST',         '5'), ('FR_UKGRID_ANALYST', '6'),
    ('FR_UKGRID_ANALYST',         '7'), ('FR_UKGRID_ANALYST', '8'),
    ('FR_UKGRID_ANALYST',         '9'), ('FR_UKGRID_ANALYST', '10'),
    ('FR_UKGRID_ANALYST',         '11'), ('FR_UKGRID_ANALYST', '12'),
    ('FR_UKGRID_ANALYST',         '13'), ('FR_UKGRID_ANALYST', '14'),
    ('FR_UKGRID_TRADING_ANALYST', 'national'),
    ('FR_UKGRID_TRADING_ANALYST', '1'), ('FR_UKGRID_TRADING_ANALYST', '2'),
    ('FR_UKGRID_TRADING_ANALYST', '3'), ('FR_UKGRID_TRADING_ANALYST', '4'),
    ('FR_UKGRID_TRADING_ANALYST', '5'), ('FR_UKGRID_TRADING_ANALYST', '6'),
    ('FR_UKGRID_TRADING_ANALYST', '7'), ('FR_UKGRID_TRADING_ANALYST', '8'),
    ('FR_UKGRID_TRADING_ANALYST', '9'), ('FR_UKGRID_TRADING_ANALYST', '10'),
    ('FR_UKGRID_TRADING_ANALYST', '11'), ('FR_UKGRID_TRADING_ANALYST', '12'),
    ('FR_UKGRID_TRADING_ANALYST', '13'), ('FR_UKGRID_TRADING_ANALYST', '14')
AS t(role_name, region_id)
WHERE NOT EXISTS (SELECT 1 FROM UKGRID_DB.MARTS.RAP_REGION_ACCESS_MAP);

CREATE OR REPLACE ROW ACCESS POLICY UKGRID_DB.MARTS.RAP_DIM_REGION_BY_ROLE
    AS (region_id_col VARCHAR) RETURNS BOOLEAN ->
    CASE
        WHEN CURRENT_ROLE() IN ('SYSADMIN', 'ACCOUNTADMIN') THEN TRUE
        ELSE EXISTS (
            SELECT 1 FROM UKGRID_DB.MARTS.RAP_REGION_ACCESS_MAP
            WHERE  role_name = CURRENT_ROLE()
              AND  region_id = region_id_col
        )
    END
    COMMENT = 'Restricts dim_region rows by role authorisation';

-- Apply after dbt creates dim_region:
-- ALTER TABLE UKGRID_DB.MARTS.DIM_REGION
--     ADD ROW ACCESS POLICY UKGRID_DB.MARTS.RAP_DIM_REGION_BY_ROLE ON (region_id);

-- ── UDF: Carbon intensity band ──────────────────────────────
-- Converts a raw gCO2eq/kWh figure into a named band used in
-- National Grid's own public reporting.
CREATE OR REPLACE FUNCTION UKGRID_DB.MARTS.FN_CARBON_INTENSITY_BAND(intensity_gco2 FLOAT)
    RETURNS VARCHAR
    LANGUAGE SQL
AS $$
    CASE
        WHEN intensity_gco2 IS NULL    THEN NULL
        WHEN intensity_gco2 <= 50      THEN 'very low'     -- almost entirely renewables
        WHEN intensity_gco2 <= 100     THEN 'low'
        WHEN intensity_gco2 <= 200     THEN 'moderate'
        WHEN intensity_gco2 <= 300     THEN 'high'
        ELSE                                'very high'    -- heavy gas/coal reliance
    END
$$
COMMENT = 'Maps gCO2eq/kWh to Carbon Intensity API band labels (very low→very high)';

GRANT USAGE ON FUNCTION UKGRID_DB.MARTS.FN_CARBON_INTENSITY_BAND(FLOAT)
    TO ROLE AR_UKGRID_ANALYST_READ;
GRANT USAGE ON FUNCTION UKGRID_DB.MARTS.FN_CARBON_INTENSITY_BAND(FLOAT)
    TO ROLE AR_UKGRID_TRADING_READ;
