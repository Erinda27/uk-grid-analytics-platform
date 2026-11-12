"""
Download UK electricity grid data for the uk-grid-analytics-platform.

Two sources:
  1. Carbon Intensity API  — carbonintensity.org.uk, free, no authentication.
     Fetches national carbon intensity data, half-hourly, for a date range.
  2. National Grid ESO Data Portal — data.nationalgrideso.com.
     Historic generation mix and demand CSVs are too large to download
     programmatically here (multi-GB for a full year). Instructions for
     manual download are printed at the end of this script.

Usage:
    python scripts/download_grid_data.py --start 2024-01-01 --end 2024-01-31

Output:
    data/carbon_intensity/   — one JSON file per date, all regions
    data/fuel_type_ref.csv   — static reference file (bundled, not downloaded)
"""

import argparse
import json
import os
import time
from datetime import date, timedelta
from pathlib import Path

import requests

BASE_URL = "https://api.carbonintensity.org.uk"
DATA_DIR = Path(__file__).parent.parent / "data"


def fetch_national_intensity(target_date: date) -> dict:
    """Fetch half-hourly national carbon intensity for a single date."""
    date_str = target_date.strftime("%Y-%m-%dT00:00Z")
    end_str   = target_date.strftime("%Y-%m-%dT23:59Z")
    url = f"{BASE_URL}/intensity/{date_str}/{end_str}"
    resp = requests.get(url, timeout=30, headers={"Accept": "application/json"})
    resp.raise_for_status()
    return resp.json()


def fetch_regional_intensity(target_date: date) -> dict:
    """Fetch half-hourly regional breakdown for a single date (14 DNO regions)."""
    date_str = target_date.strftime("%Y-%m-%dT00:00Z")
    end_str   = target_date.strftime("%Y-%m-%dT23:59Z")
    url = f"{BASE_URL}/regional/intensity/{date_str}/{end_str}"
    resp = requests.get(url, timeout=30, headers={"Accept": "application/json"})
    resp.raise_for_status()
    return resp.json()


def save_carbon_intensity(target_date: date, national: dict, regional: dict) -> None:
    out_dir = DATA_DIR / "carbon_intensity"
    out_dir.mkdir(parents=True, exist_ok=True)

    payload = {
        "date": target_date.isoformat(),
        "national": national,
        "regional": regional,
    }
    fname = out_dir / f"carbon_intensity_{target_date.isoformat()}_national.json"
    with open(fname, "w") as f:
        json.dump(payload, f)
    print(f"  Saved: {fname.name}")


def write_fuel_type_ref() -> None:
    """Write the static fuel type reference CSV. Data is from BMRS documentation."""
    out_path = DATA_DIR / "fuel_type_ref.csv"
    if out_path.exists():
        print(f"fuel_type_ref.csv already exists, skipping.")
        return

    out_path.parent.mkdir(parents=True, exist_ok=True)
    rows = [
        "fuel_type_code,fuel_type_name,energy_category,is_low_carbon,decommission_date",
        "CCGT,Combined Cycle Gas Turbine,fossil,FALSE,",
        "OCGT,Open Cycle Gas Turbine,fossil,FALSE,",
        "OIL,Oil,fossil,FALSE,",
        "COAL,Coal,fossil,FALSE,2025-09-30",  # Last UK coal plant closed Sept 2024
        "NUCLEAR,Nuclear,nuclear,TRUE,",
        "WIND,Wind (all),renewable,TRUE,",
        "PS,Pumped Storage,storage,TRUE,",
        "NPSHYD,Non-Pumped-Storage Hydro,renewable,TRUE,",
        "BIOMASS,Biomass,renewable,TRUE,",
        "OTHER,Other,other,FALSE,",
        "INTFR,France Interconnector,interconnector,FALSE,",
        "INTIRL,Ireland Interconnector,interconnector,FALSE,",
        "INTNED,Netherlands Interconnector,interconnector,FALSE,",
        "INTEW,East-West Interconnector,interconnector,FALSE,",
        "INTNEM,NEMO Link Belgium Interconnector,interconnector,FALSE,",
        "INTELEC,ElecLink France Interconnector,interconnector,FALSE,",
        "INTIFA2,IFA2 France Interconnector,interconnector,FALSE,",
        "INTNSL,North Sea Link Norway Interconnector,interconnector,FALSE,",
    ]
    with open(out_path, "w") as f:
        f.write("\n".join(rows) + "\n")
    print(f"Written: {out_path.name}")


def print_eso_download_instructions() -> None:
    print("""
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  MANUAL DOWNLOAD REQUIRED — National Grid ESO Data Portal
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

The ESO generation mix and demand CSVs are free and public
but require a manual download from the data portal.

1. HISTORIC GENERATION MIX
   URL: https://data.nationalgrideso.com/generation/historic-generation-mix
   → Download the full CSV (all years)
   → Save as: data/generation_mix.csv

   Column order expected by COPY INTO (sql/setup/05_copy_into.sql):
     $1 = SETTLEMENT_DATE  (YYYY-MM-DD)
     $2 = SETTLEMENT_PERIOD  (1–50 integer)
     $3 = EMBEDDED_WIND_GENERATION   ← skip: handled in demand file
     ... (the script uses COLUMN LIST to load only the 4 needed columns)

   Actual columns used: settlement_date, settlement_period, fuel_type, generation_mw
   The ESO file has fuel type as a column name (wide format). Use the
   'by half hour' download which is already in long format.

2. HISTORIC DEMAND DATA
   URL: https://data.nationalgrideso.com/demand/historic-demand-data
   → Download the full CSV (all years)
   → Save as: data/demand.csv

   Columns used (from the ESO file):
     SETTLEMENT_DATE, SETTLEMENT_PERIOD, ND, TSD,
     ENGLAND_WALES_DEMAND, EMBEDDED_WIND_GENERATION,
     EMBEDDED_SOLAR_GENERATION, IFA_FLOW, IFA2_FLOW,
     BRITNED_FLOW, NEMO_LINK_FLOW, NSL_FLOW

Both files are CC BY 4.0 licensed. Attribution:
  Data sourced from National Grid ESO Data Portal.
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
""")


def main() -> None:
    parser = argparse.ArgumentParser(description="Download UK grid data for Snowflake load.")
    parser.add_argument("--start", required=True, help="Start date YYYY-MM-DD")
    parser.add_argument("--end",   required=True, help="End date YYYY-MM-DD")
    parser.add_argument("--skip-carbon", action="store_true", help="Skip Carbon Intensity API calls")
    args = parser.parse_args()

    start_date = date.fromisoformat(args.start)
    end_date   = date.fromisoformat(args.end)

    write_fuel_type_ref()

    if not args.skip_carbon:
        current = start_date
        while current <= end_date:
            print(f"Fetching carbon intensity: {current}")
            try:
                national = fetch_national_intensity(current)
                regional = fetch_regional_intensity(current)
                save_carbon_intensity(current, national, regional)
                time.sleep(0.5)  # polite throttle
            except requests.RequestException as exc:
                print(f"  WARNING: failed for {current}: {exc}")
            current += timedelta(days=1)

    print_eso_download_instructions()
    print("Done. Next step: run scripts/load_to_snowflake.py")


if __name__ == "__main__":
    main()
