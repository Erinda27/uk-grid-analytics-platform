"""
Load UK grid data files from data/ into Snowflake internal stage,
then run COPY INTO for each table.

Expects environment variables in .env (see .env.example):
  SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PASSWORD,
  SNOWFLAKE_DATABASE, SNOWFLAKE_SCHEMA, SNOWFLAKE_WAREHOUSE, SNOWFLAKE_ROLE

Usage:
    python scripts/load_to_snowflake.py
    python scripts/load_to_snowflake.py --dry-run   # list files without uploading
"""

import argparse
import os
from pathlib import Path

import snowflake.connector
from dotenv import load_dotenv

load_dotenv()

DATA_DIR  = Path(__file__).parent.parent / "data"
STAGE     = "@UKGRID_DB.RAW.STG_UKGRID_LANDING"


def get_connection():
    return snowflake.connector.connect(
        account   = os.environ["SNOWFLAKE_ACCOUNT"],
        user      = os.environ["SNOWFLAKE_USER"],
        password  = os.environ["SNOWFLAKE_PASSWORD"],
        database  = os.environ.get("SNOWFLAKE_DATABASE", "UKGRID_DB"),
        schema    = os.environ.get("SNOWFLAKE_SCHEMA",   "RAW"),
        warehouse = os.environ.get("SNOWFLAKE_WAREHOUSE", "UKGRID_LOAD_WH"),
        role      = os.environ.get("SNOWFLAKE_ROLE",     "AR_UKGRID_RAW_LOADER"),
    )


def put_file(cur, local_path: Path, stage_path: str, dry_run: bool = False) -> None:
    if not local_path.exists():
        print(f"  SKIP (not found): {local_path}")
        return
    cmd = f"PUT file://{local_path.resolve()} {stage_path} AUTO_COMPRESS=TRUE OVERWRITE=TRUE"
    if dry_run:
        print(f"  [dry-run] {cmd}")
        return
    print(f"  PUT {local_path.name} → {stage_path}")
    cur.execute(cmd)
    for row in cur.fetchall():
        print(f"    {row[0]}: {row[6]}")  # source file: status


def copy_into(cur, table: str, sql: str, dry_run: bool = False) -> None:
    if dry_run:
        print(f"  [dry-run] COPY INTO {table}")
        return
    print(f"  COPY INTO {table}")
    cur.execute(sql)
    rows = cur.fetchall()
    total_loaded = sum(r[3] for r in rows if r[3])  # rows_loaded column
    print(f"    rows loaded: {total_loaded}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    con = get_connection()
    cur = con.cursor()

    try:
        # ── PUT files to stage ──────────────────────────────────
        print("\n── PUT files to Snowflake stage ──")
        put_file(cur, DATA_DIR / "generation_mix.csv",  f"{STAGE}/generation_mix.csv",  args.dry_run)
        put_file(cur, DATA_DIR / "demand.csv",           f"{STAGE}/demand.csv",          args.dry_run)
        put_file(cur, DATA_DIR / "fuel_type_ref.csv",    f"{STAGE}/fuel_type_ref.csv",   args.dry_run)

        ci_dir = DATA_DIR / "carbon_intensity"
        if ci_dir.exists():
            json_files = sorted(ci_dir.glob("*.json"))
            print(f"  Uploading {len(json_files)} carbon intensity JSON files...")
            for jf in json_files:
                put_file(cur, jf, f"{STAGE}/carbon_intensity/{jf.name}", args.dry_run)
        else:
            print("  SKIP: data/carbon_intensity/ not found — run download_grid_data.py first")

        # ── COPY INTO raw tables ────────────────────────────────
        print("\n── COPY INTO raw tables ──")

        copy_into(cur, "RAW_GENERATION_MIX", """
            COPY INTO UKGRID_DB.RAW.RAW_GENERATION_MIX
                (settlement_date, settlement_period, fuel_type, generation_mw)
            FROM (
                SELECT TRY_TO_DATE($1)::DATE, $2::SMALLINT,
                       UPPER(TRIM($3)), TRY_TO_DOUBLE($4)
                FROM @UKGRID_DB.RAW.STG_UKGRID_LANDING/generation_mix.csv
            )
            FILE_FORMAT = (FORMAT_NAME = 'UKGRID_DB.RAW.FF_CSV_ESO_PIPE')
            ON_ERROR = ABORT_STATEMENT PURGE = FALSE
        """, args.dry_run)

        copy_into(cur, "RAW_DEMAND", """
            COPY INTO UKGRID_DB.RAW.RAW_DEMAND (
                settlement_date, settlement_period, nd_mw, tsd_mw,
                england_wales_demand_mw, embedded_wind_generation_mw,
                embedded_solar_generation_mw, ifa_flow_mw, ifa2_flow_mw,
                britned_flow_mw, nemo_link_flow_mw, nsl_flow_mw
            )
            FROM (
                SELECT TRY_TO_DATE($1)::DATE, $2::SMALLINT,
                       TRY_TO_DOUBLE($3), TRY_TO_DOUBLE($4),
                       TRY_TO_DOUBLE($5), TRY_TO_DOUBLE($6),
                       TRY_TO_DOUBLE($7), TRY_TO_DOUBLE($8), TRY_TO_DOUBLE($9),
                       TRY_TO_DOUBLE($10), TRY_TO_DOUBLE($11), TRY_TO_DOUBLE($12)
                FROM @UKGRID_DB.RAW.STG_UKGRID_LANDING/demand.csv
            )
            FILE_FORMAT = (FORMAT_NAME = 'UKGRID_DB.RAW.FF_CSV_ESO_PIPE')
            ON_ERROR = ABORT_STATEMENT PURGE = FALSE
        """, args.dry_run)

        copy_into(cur, "RAW_FUEL_TYPE_REF", """
            COPY INTO UKGRID_DB.RAW.RAW_FUEL_TYPE_REF (
                fuel_type_code, fuel_type_name, energy_category,
                is_low_carbon, decommission_date
            )
            FROM (
                SELECT UPPER(TRIM($1)), TRIM($2), LOWER(TRIM($3)),
                       $4::BOOLEAN, TRY_TO_DATE($5)
                FROM @UKGRID_DB.RAW.STG_UKGRID_LANDING/fuel_type_ref.csv
            )
            FILE_FORMAT = (FORMAT_NAME = 'UKGRID_DB.RAW.FF_CSV_ESO_PIPE')
            ON_ERROR = ABORT_STATEMENT PURGE = FALSE
        """, args.dry_run)

        copy_into(cur, "RAW_CARBON_INTENSITY", """
            COPY INTO UKGRID_DB.RAW.RAW_CARBON_INTENSITY
                (fetch_date, region_id, response_payload, _fetched_at)
            FROM (
                SELECT TRY_TO_DATE(SPLIT_PART(METADATA$FILENAME, '_', -2)),
                       SPLIT_PART(SPLIT_PART(METADATA$FILENAME, '_', -1), '.', 1),
                       $1,
                       CURRENT_TIMESTAMP()
                FROM @UKGRID_DB.RAW.STG_UKGRID_LANDING/carbon_intensity/
            )
            FILE_FORMAT = (FORMAT_NAME = 'UKGRID_DB.RAW.FF_JSON_CARBON')
            PATTERN = '.*carbon_intensity.*\\.json'
            ON_ERROR = ABORT_STATEMENT PURGE = FALSE
        """, args.dry_run)

        # ── Verify ──────────────────────────────────────────────
        if not args.dry_run:
            print("\n── Row counts ──")
            for tbl in ["RAW_GENERATION_MIX", "RAW_DEMAND", "RAW_FUEL_TYPE_REF", "RAW_CARBON_INTENSITY"]:
                cur.execute(f"SELECT COUNT(*) FROM UKGRID_DB.RAW.{tbl}")
                n = cur.fetchone()[0]
                print(f"  {tbl}: {n:,} rows")

    finally:
        cur.close()
        con.close()

    print("\nLoad complete.")


if __name__ == "__main__":
    main()
