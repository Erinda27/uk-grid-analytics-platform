-- =============================================================
-- UK Grid Analytics Platform — Script 06: Stream + Task
-- Run as AR_UKGRID_TRANSFORMER.
-- =============================================================
-- The generation mix data is the highest-volume source — in production
-- it arrives as new BMRS settlement runs are published, roughly every
-- 30 minutes. The Stream on RAW_GENERATION_MIX captures each new batch;
-- the Task fires every 30 minutes and MERGEs into staging.
--
-- MERGE on the composite key (settlement_date, settlement_period, fuel_type).
-- BMRS republishes settlement data as it's reconciled — the same period
-- can arrive multiple times with updated figures. MERGE handles that
-- correctly; INSERT would create duplicates.
--
-- SYSTEM$STREAM_HAS_DATA guard: the warehouse only starts if there's
-- actually new data to process. Without this, 48 half-hourly wakeups
-- per day burn credits on an empty stream.
-- =============================================================

USE ROLE AR_UKGRID_TRANSFORMER;
USE DATABASE UKGRID_DB;
USE SCHEMA RAW;
USE WAREHOUSE UKGRID_TRANSFORM_WH;

-- ── Stream on raw generation mix ───────────────────────────
CREATE OR REPLACE STREAM STR_GENERATION_MIX_CHANGES
    ON TABLE UKGRID_DB.RAW.RAW_GENERATION_MIX
    APPEND_ONLY = FALSE   -- BMRS re-publishes settled data; capture updates too
    COMMENT = 'Captures inserts and updates on raw generation mix for incremental staging';

-- ── Staging target (pre-create for the Task) ───────────────
USE SCHEMA STAGING;

CREATE TABLE IF NOT EXISTS UKGRID_DB.STAGING.STG_GENERATION_MIX_INCREMENTAL (
    settlement_date     DATE          NOT NULL,
    settlement_period   SMALLINT      NOT NULL,
    fuel_type           VARCHAR(10)   NOT NULL,
    generation_mw       NUMBER(12, 2),
    _source_loaded_at   TIMESTAMP_NTZ,
    _staged_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_stg_generation PRIMARY KEY (settlement_date, settlement_period, fuel_type)
)
COMMENT = 'Incrementally staged generation mix — MERGEd from stream every 30 minutes';

-- ── Task: merge new generation data into staging ────────────
USE SCHEMA RAW;

CREATE OR REPLACE TASK TSK_STAGE_GENERATION_MIX
    WAREHOUSE = UKGRID_TRANSFORM_WH
    SCHEDULE  = '30 MINUTE'
    COMMENT   = 'Runs every 30 minutes; merges new/updated generation rows into staging'
WHEN
    SYSTEM$STREAM_HAS_DATA('UKGRID_DB.RAW.STR_GENERATION_MIX_CHANGES')
AS
MERGE INTO UKGRID_DB.STAGING.STG_GENERATION_MIX_INCREMENTAL AS tgt
USING (
    SELECT
        settlement_date,
        settlement_period,
        fuel_type,
        generation_mw::NUMBER(12, 2)   AS generation_mw,
        _loaded_at
    FROM UKGRID_DB.RAW.STR_GENERATION_MIX_CHANGES
    WHERE METADATA$ACTION IN ('INSERT', 'UPDATE')
      AND settlement_period BETWEEN 1 AND 50   -- guard against malformed BMRS data
      AND settlement_date IS NOT NULL
) AS src
ON  tgt.settlement_date   = src.settlement_date
AND tgt.settlement_period = src.settlement_period
AND tgt.fuel_type         = src.fuel_type
WHEN MATCHED AND tgt.generation_mw <> src.generation_mw THEN
    UPDATE SET
        tgt.generation_mw     = src.generation_mw,
        tgt._source_loaded_at = src._loaded_at,
        tgt._staged_at        = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (settlement_date, settlement_period, fuel_type, generation_mw,
            _source_loaded_at, _staged_at)
    VALUES (src.settlement_date, src.settlement_period, src.fuel_type, src.generation_mw,
            src._loaded_at, CURRENT_TIMESTAMP());

ALTER TASK TSK_STAGE_GENERATION_MIX RESUME;

-- ── To suspend (saves credits when not demonstrating): ─────
-- ALTER TASK TSK_STAGE_GENERATION_MIX SUSPEND;

-- ── Monitor: ───────────────────────────────────────────────
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY()) ORDER BY SCHEDULED_TIME DESC LIMIT 10;
