# UK Grid Analytics Platform

[![dbt compile](https://github.com/Erinda27/uk-grid-analytics-platform/actions/workflows/dbt_compile.yml/badge.svg)](https://github.com/Erinda27/uk-grid-analytics-platform/actions/workflows/dbt_compile.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

The last coal-fired power station in Great Britain closed in September 2024. That was a 142-year chapter ending. The electricity grid that replaced it — 60%+ renewable on a good wind day — generates half-hourly settlement data that tells the story of that transition in precise, measurable terms.

This project is a production-grade Snowflake ELT pipeline built on entirely public data: National Grid ESO's historic generation and demand CSVs, and the Carbon Intensity API. No proprietary data, no scraping, no access agreements — just the raw numbers that the grid operator publishes because the market depends on them.

---

## What it does

Half-hourly electricity settlement data loaded into Snowflake, cleaned, modelled, and surfaced as mart tables that answer questions like:

- What was the renewable percentage during last winter's demand peak?
- Which settlement periods have consistently been the highest carbon intensity?
- What happened to gas generation on the day the last coal plant closed?
- How does net interconnector import vary with wind generation?

The data is public. The pipeline is what an energy company would actually build.

---

## Architecture

```
National Grid ESO CSVs ──┐
                          ├── Python PUT → Snowflake Internal Stage
Carbon Intensity API ─────┘               │
                                          ▼
                                    RAW schema
                                    (COPY INTO)
                                          │
                                    Stream + Task
                                    (30-min MERGE on
                                     generation_mix)
                                          │
                                    dbt build
                             ┌────────────────────────┐
                             │  STAGING (views)        │
                             │  stg_generation_mix     │
                             │  stg_demand             │
                             │  stg_carbon_intensity   │
                             │  stg_fuel_types         │
                             └────────────────────────┘
                                          │
                             ┌────────────────────────┐
                             │  INTERMEDIATE (views)   │
                             │  int_generation_enriched│
                             │  int_half_hourly_grid   │
                             └────────────────────────┘
                                          │
                             ┌────────────────────────┐
                             │  MARTS (tables)         │
                             │  dim_date               │
                             │  dim_fuel_type          │
                             │  dim_region             │
                             │  fct_generation_mix     │
                             │  fct_demand             │
                             │  fct_carbon_intensity   │
                             │  mart_renewable_dashboard (Dynamic Table)
                             └────────────────────────┘
```

---

## Data sources

### National Grid ESO Data Portal
Free, public, CC BY 4.0 licensed.

- **Historic Generation Mix**: `data.nationalgrideso.com/generation/historic-generation-mix`
  One row per settlement period × fuel type. ~700k rows/year. Fuel type codes are BMRS standard: CCGT, WIND, NUCLEAR, COAL, BIOMASS, PS, NPSHYD, and interconnectors prefixed INT*.

- **Historic Demand Data**: `data.nationalgrideso.com/demand/historic-demand-data`
  One row per settlement period. National demand, transmission system demand, embedded (behind-the-meter) wind and solar estimates, and signed flows for all five interconnectors.

Both require manual download — the ESO portal has download size limits and no programmatic bulk access. `scripts/download_grid_data.py --skip-carbon` will print the exact download instructions after generating the reference file.

### Carbon Intensity API
`carbonintensity.org.uk` — free, no authentication required. The script fetches half-hourly national carbon intensity (actual and forecast in gCO2eq/kWh) plus regional breakdowns across the 14 DNO regions.

The full JSON response is stored in `RAW_CARBON_INTENSITY.response_payload` as VARIANT. This matters: the API has changed its schema twice in four years. Keeping the raw payload means you can replay the parse logic without re-fetching.

---

## Settlement periods

UK electricity markets divide each day into 48 half-hourly settlement periods. Period 1 = 00:00–00:30, Period 48 = 23:30–00:00. On days when the clocks go back, there are 50 periods. This is the core temporal dimension in this dataset — always use `settlement_date + settlement_period` as the time key, not a timestamp.

---

## Quickstart

```bash
# 1. Install dependencies
pip install -r requirements.txt

# 2. Configure Snowflake connection
cp .env.example .env
# edit .env with your Snowflake credentials

# 3. Run Snowflake setup (as ACCOUNTADMIN, then SYSADMIN)
# Execute sql/setup/ scripts 01–08 in order

# 4. Download Carbon Intensity API data
python scripts/download_grid_data.py --start 2024-01-01 --end 2024-03-31
# Follow the ESO download instructions printed at the end

# 5. Load to Snowflake
python scripts/load_to_snowflake.py

# 6. Run dbt
cd dbt
dbt deps
dbt build --exclude mart_renewable_dashboard

# 7. Create Dynamic Table (run separately — not in CI)
dbt run --select mart_renewable_dashboard
```

---

## Mart tables

| Table | Grain | Rows/year |
|-------|-------|-----------|
| `fct_generation_mix` | settlement_date × period × fuel_type | ~700k |
| `fct_demand` | settlement_date × period | ~17.5k |
| `fct_carbon_intensity` | date × period × region | ~262k (national) |
| `mart_renewable_dashboard` | Dynamic Table — rolling 24h | ~100 |

---

## Governance

Two-layer RBAC: access roles (AR_*) hold object privileges, functional roles (FR_*) are granted to humans. Full detail in [GOVERNANCE.md](GOVERNANCE.md).

Interconnector flow values are masked to the nearest 100 MW for analyst roles — exact positions carry commercial value even when sourced from public data.

---

## A note on clustering

`fct_generation_mix` and `fct_demand` are clustered on `settlement_date`. With ~700k rows/year, automatic clustering is not cost-justified on its own. The clustering pays off if you're running range queries across multiple years (`WHERE settlement_date BETWEEN ...`) with high concurrency. For a portfolio demo, it demonstrates the right instinct even if Snowflake's automatic reclustering credit cost would be unnecessary at this scale.

---

## CI

GitHub Actions runs `dbt build` on every PR that touches `dbt/**`. Each run gets an ephemeral schema (`STAGING_CI_<run_id>`) that is dropped in the `always:` cleanup block. The Dynamic Table is excluded from CI — Dynamic Tables require a standing warehouse and ongoing lag refresh, neither of which belong in an ephemeral CI environment.

---

## Data attribution

- National Grid ESO Historic Generation Mix — National Grid ESO, CC BY 4.0
- National Grid ESO Historic Demand Data — National Grid ESO, CC BY 4.0
- Carbon Intensity API data — National Grid ESO / Environmental Defense Fund, CC BY 4.0
