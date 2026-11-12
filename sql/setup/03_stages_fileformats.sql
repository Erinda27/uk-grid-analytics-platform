-- =============================================================
-- UK Grid Analytics Platform — Script 03: Stages and File Formats
-- Run as SYSADMIN.
-- =============================================================
-- Three file formats: one for the ESO CSV files (pipe-delimited, as the
-- BMRS export uses pipes not commas), one for standard CSVs, and one
-- for the Carbon Intensity API JSON responses.
-- =============================================================

USE ROLE SYSADMIN;
USE DATABASE UKGRID_DB;
USE SCHEMA RAW;
USE WAREHOUSE UKGRID_LOAD_WH;

-- ESO generation mix and demand CSVs use pipe delimiters
CREATE OR REPLACE FILE FORMAT FF_CSV_ESO_PIPE
    TYPE                        = 'CSV'
    FIELD_DELIMITER             = ','
    SKIP_HEADER                 = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF                     = ('NULL', 'null', 'N/A', '')
    EMPTY_FIELD_AS_NULL         = TRUE
    DATE_FORMAT                 = 'AUTO'
    TIMESTAMP_FORMAT            = 'AUTO'
    COMMENT = 'Standard CSV for National Grid ESO Data Portal downloads';

-- Carbon Intensity API returns JSON arrays
CREATE OR REPLACE FILE FORMAT FF_JSON_CARBON
    TYPE              = 'JSON'
    STRIP_OUTER_ARRAY = FALSE   -- the API wraps in {"data": [...]}; we handle in SQL
    COMMENT = 'JSON for Carbon Intensity API responses';

-- Internal named stage for all source files
CREATE OR REPLACE STAGE STG_UKGRID_LANDING
    FILE_FORMAT = FF_CSV_ESO_PIPE
    COMMENT = 'Internal stage — landing zone for ESO CSVs and Carbon Intensity JSON';
