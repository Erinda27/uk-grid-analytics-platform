-- =============================================================
-- UK Grid Analytics Platform — Script 01: Warehouses, Databases, Schemas
-- Run as SYSADMIN. Run 08_resource_monitor.sql as ACCOUNTADMIN first.
-- =============================================================
-- Three warehouses, one per function. The ESO generation mix data covers
-- every half-hour since 2009 — that's roughly 2.5 million rows per fuel type
-- per year. XSMALL handles it fine at this stage; if Query Profile shows
-- consistently saturated nodes on the carbon intensity joins, SMALL is the
-- next step — not MEDIUM, and certainly not throwing money at LARGE first.
-- =============================================================

USE ROLE SYSADMIN;

CREATE WAREHOUSE IF NOT EXISTS UKGRID_LOAD_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'COPY INTO and stage operations for ESO and Carbon Intensity data';

CREATE WAREHOUSE IF NOT EXISTS UKGRID_TRANSFORM_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'dbt builds, Stream/Task processing, Dynamic Table refresh';

CREATE WAREHOUSE IF NOT EXISTS UKGRID_ANALYST_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Analyst and operations team ad-hoc queries against marts';

-- ── Database and schemas ────────────────────────────────────
CREATE DATABASE IF NOT EXISTS UKGRID_DB
    COMMENT = 'UK Grid Analytics Platform — all pipeline layers';

CREATE SCHEMA IF NOT EXISTS UKGRID_DB.RAW
    COMMENT = 'Source-faithful ingestion layer. Never transform here.';

CREATE SCHEMA IF NOT EXISTS UKGRID_DB.STAGING
    COMMENT = 'Type casts, renames, light cleaning. One-to-one with sources.';

CREATE SCHEMA IF NOT EXISTS UKGRID_DB.INTERMEDIATE
    COMMENT = 'Joins, enrichments, settlement period calculations.';

CREATE SCHEMA IF NOT EXISTS UKGRID_DB.MARTS
    COMMENT = 'Kimball star schema. The only layer analysts and BI tools query.';

ALTER SCHEMA UKGRID_DB.RAW          SET DATA_RETENTION_TIME_IN_DAYS = 7;
ALTER SCHEMA UKGRID_DB.STAGING      SET DATA_RETENTION_TIME_IN_DAYS = 7;
ALTER SCHEMA UKGRID_DB.INTERMEDIATE SET DATA_RETENTION_TIME_IN_DAYS = 1;
ALTER SCHEMA UKGRID_DB.MARTS        SET DATA_RETENTION_TIME_IN_DAYS = 14;
