-- =============================================================
-- UK Grid Analytics Platform — Script 04: Raw Tables
-- Run as SYSADMIN.
-- =============================================================
-- Three source tables, matching their source shapes exactly.
-- A note on settlement periods: the UK electricity market divides
-- each day into 48 half-hourly settlement periods (1–48).
-- On days when the clocks go back, there are 50 periods.
-- Period 1 = 00:00–00:30, Period 2 = 00:30–01:00, and so on.
-- This field is a core dimension in every energy analytics schema —
-- it's the difference between "daily average demand" and "peak period 36
-- (17:30–18:00) demand on a Monday in January", which is the number
-- National Grid's control room actually cares about.
-- =============================================================

USE ROLE SYSADMIN;
USE DATABASE UKGRID_DB;
USE SCHEMA RAW;

-- ── Generation Mix ─────────────────────────────────────────
-- Source: National Grid ESO Data Portal — Historic Generation Mix by Fuel Type
-- URL: https://data.nationalgrideso.com/generation/historic-generation-mix
-- Grain: one row per settlement period × fuel type
-- ~700k rows/year covering all metered generation on the transmission network
CREATE OR REPLACE TABLE RAW_GENERATION_MIX (
    settlement_date     DATE              COMMENT 'Trading date (not clock date — settlement day starts at 23:00 UTC)',
    settlement_period   SMALLINT          COMMENT 'Half-hourly period 1–48 (1–50 on clock-change days)',
    fuel_type           VARCHAR(10)       COMMENT 'BMRS fuel type code: CCGT, WIND, NUCLEAR, COAL, BIOMASS etc.',
    generation_mw       FLOAT             COMMENT 'Metered output in megawatts for this period',
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Raw half-hourly generation by fuel type — National Grid ESO BMRS';

-- ── Historic Demand ────────────────────────────────────────
-- Source: National Grid ESO Data Portal — Historic Demand Data
-- URL: https://data.nationalgrideso.com/demand/historic-demand-data
-- Grain: one row per settlement period (national totals + embedded generation)
CREATE OR REPLACE TABLE RAW_DEMAND (
    settlement_date             DATE
        COMMENT 'Trading date',
    settlement_period           SMALLINT
        COMMENT 'Half-hourly period 1–48',
    nd_mw                       FLOAT
        COMMENT 'National Demand — total metered demand on the transmission network (MW)',
    tsd_mw                      FLOAT
        COMMENT 'Transmission System Demand — includes embedded generation offset (MW)',
    england_wales_demand_mw     FLOAT
        COMMENT 'England and Wales demand component (MW)',
    embedded_wind_generation_mw FLOAT
        COMMENT 'Estimated embedded wind generation (behind distribution meters, not metered on BMRS)',
    embedded_solar_generation_mw FLOAT
        COMMENT 'Estimated embedded solar generation (rooftop PV — entirely off-BMRS)',
    ifa_flow_mw                 FLOAT
        COMMENT 'IFA interconnector flow (MW). Positive = import from France',
    ifa2_flow_mw                FLOAT
        COMMENT 'IFA2 interconnector flow (MW). Positive = import from France',
    britned_flow_mw             FLOAT
        COMMENT 'BritNed interconnector flow (MW). Positive = import from Netherlands',
    nemo_link_flow_mw           FLOAT
        COMMENT 'NEMO Link interconnector flow (MW). Positive = import from Belgium',
    nsl_flow_mw                 FLOAT
        COMMENT 'North Sea Link flow (MW). Positive = import from Norway',
    _loaded_at                  TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Raw half-hourly national demand and interconnector flows — National Grid ESO';

-- ── Carbon Intensity ───────────────────────────────────────
-- Source: Carbon Intensity API (carbonintensity.org.uk) — free, no authentication
-- URL: https://api.carbonintensity.org.uk/
-- The full API response is stored as VARIANT so we can replay the parse
-- logic if the schema changes — common with third-party APIs.
-- Grain: one row per API response batch (a date's worth of half-hourly data)
CREATE OR REPLACE TABLE RAW_CARBON_INTENSITY (
    fetch_date          DATE              COMMENT 'The calendar date this API response covers',
    region_id           VARCHAR(5)        COMMENT 'nationalgrid | 1..14 (14 DNO regions)',
    response_payload    VARIANT           COMMENT 'Full JSON response from the API — parsed in staging',
    _fetched_at         TIMESTAMP_NTZ     COMMENT 'When the API was called (UTC)',
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Raw carbon intensity API responses — stored as VARIANT for replay safety';

-- ── Fuel Type Reference ────────────────────────────────────
-- Static reference enriching the BMRS fuel type codes with human-readable
-- names and renewable/fossil classification. Loaded once from a CSV.
CREATE OR REPLACE TABLE RAW_FUEL_TYPE_REF (
    fuel_type_code      VARCHAR(10)   NOT NULL
        COMMENT 'BMRS code — e.g. CCGT, WIND, NUCLEAR',
    fuel_type_name      VARCHAR(50)
        COMMENT 'Human-readable name — e.g. Combined Cycle Gas Turbine',
    energy_category     VARCHAR(20)
        COMMENT 'renewable | fossil | nuclear | storage | interconnector',
    is_low_carbon       BOOLEAN
        COMMENT 'TRUE for renewable + nuclear; FALSE for fossil fuels',
    decommission_date   DATE
        COMMENT 'Date this fuel type was retired from GB grid (NULL if still active)',
    _loaded_at          TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Reference table for BMRS fuel type codes and classifications';
