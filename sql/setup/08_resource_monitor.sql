-- =============================================================
-- UK Grid Analytics Platform — Script 08: Resource Monitor
-- Run as ACCOUNTADMIN.
-- =============================================================
-- UK grid data loads are predictable in volume. ESO files are
-- small — a full year of generation mix is ~8MB. The Carbon
-- Intensity API calls are negligible. The main credit risk is
-- accidental warehouse misuse: someone kicks off a full scan
-- of RAW_GENERATION_MIX (700k rows) with XLARGE by mistake,
-- or forgets to suspend after a demo.
--
-- Thresholds here are conservative. This is a trial/demo setup.
-- For a production deployment, credit limits would sit with
-- the team's Finance control, not here.
-- =============================================================

USE ROLE ACCOUNTADMIN;

CREATE OR REPLACE RESOURCE MONITOR RM_UKGRID_TRIAL_GUARD
    WITH
        CREDIT_QUOTA = 20   -- 20 credits covers months of XSMALL usage on this dataset
        FREQUENCY    = MONTHLY
        START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
        ON 50  PERCENT DO NOTIFY
        ON 75  PERCENT DO NOTIFY
        ON 90  PERCENT DO SUSPEND
        ON 100 PERCENT DO SUSPEND_IMMEDIATE;

-- Apply to all three warehouses
ALTER WAREHOUSE UKGRID_LOAD_WH      SET RESOURCE_MONITOR = RM_UKGRID_TRIAL_GUARD;
ALTER WAREHOUSE UKGRID_TRANSFORM_WH SET RESOURCE_MONITOR = RM_UKGRID_TRIAL_GUARD;
ALTER WAREHOUSE UKGRID_ANALYST_WH   SET RESOURCE_MONITOR = RM_UKGRID_TRIAL_GUARD;

-- ── Monitor credit usage ────────────────────────────────────
-- SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.RESOURCE_MONITORS
--     WHERE NAME = 'RM_UKGRID_TRIAL_GUARD';
--
-- SELECT warehouse_name, start_time, end_time, credits_used
-- FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
-- WHERE warehouse_name LIKE 'UKGRID_%'
-- ORDER BY start_time DESC LIMIT 20;
