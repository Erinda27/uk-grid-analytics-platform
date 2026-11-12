# Architecture Notes

## Why ELT, not ETL

The raw ESO files are CSV. The Carbon Intensity API returns JSON. Neither source requires expensive pre-processing — the data is clean enough to land as-is and transform inside Snowflake. Keeping the raw payload (especially for the API's VARIANT column) means replay is always possible. If the parse logic is wrong, fix the dbt model and rerun. With ETL, you'd have to re-fetch from the source.

---

## Staging as views

Staging models are views. They add no storage cost and no latency — they're just named, tested transformations on the raw tables. The only time I'd materialise staging as tables is if:

1. The underlying raw tables are very large and multiple downstream models scan them repeatedly within the same dbt run
2. The raw tables have column-level security that makes view chaining awkward

Neither applies here.

---

## Stream configuration: APPEND_ONLY = FALSE

The generation mix stream uses `APPEND_ONLY = FALSE`, not `TRUE`. This is deliberate. BMRS publishes initial settlement values and then republishes corrected values as the settlement runs complete (Initial Settlement → Interim → Final). If the stream only captures INSERTs, re-published rows would create duplicates. `APPEND_ONLY = FALSE` captures both inserts and updates; the MERGE in the Task handles both cases correctly.

This adds a small overhead compared to append-only streams, but the data integrity trade-off is straightforward.

---

## Task guard: SYSTEM$STREAM_HAS_DATA

The 30-minute Task starts a warehouse before it checks whether there's work to do. `SYSTEM$STREAM_HAS_DATA` in the WHEN clause means the warehouse never actually boots unless there's new data in the stream. Without this guard, 48 task executions per day would each spin up a warehouse for a few seconds to discover there's nothing to process. At XSMALL that's negligible cost — but it's also unnecessary, and the pattern should be right regardless of scale.

---

## Dynamic Table vs Stream + Task for the dashboard

`mart_renewable_dashboard` is a Dynamic Table with `target_lag = '1 hour'`. The generation and demand fact tables use Stream + Task with a 30-minute MERGE.

They solve different problems:

- **Stream + Task**: incremental, low-latency ingestion of raw data where you need MERGE semantics (handle re-published BMRS data)
- **Dynamic Table**: declarative, Snowflake-managed refresh of a derived aggregate that doesn't need MERGE semantics

If I were doing this in 2026 Snowflake, I'd consider replacing the Task pipeline with a Dynamic Table on the RAW table directly. The main blocker is MERGE behaviour — Dynamic Tables don't support it. For append-and-update scenarios like BMRS re-settlement, the Task pipeline is still the right choice.

---

## Surrogate keys: generate_surrogate_key vs sequences

Surrogate keys use `dbt_utils.generate_surrogate_key`, which is a deterministic MD5 hash of the natural key columns. This means:

1. A full refresh produces the same key values as an incremental run
2. Keys are stable across environments (dev, ci, prod)
3. No dependency on Snowflake sequences, which are environment-specific

The downside is that MD5 hashes are wider (VARCHAR) than integers. For this dataset — a few million rows at most — that's not a meaningful storage concern.

---

## CI schema isolation

Each CI run builds into `STAGING_CI_<run_id>`. The cleanup step in the `always:` block drops it. This means:

- Failed runs clean up after themselves
- Concurrent CI runs don't collide
- No prod schema pollution

The Dynamic Table is excluded from CI because a Dynamic Table with `target_lag = '1 hour'` and a standing warehouse doesn't belong in an ephemeral CI environment. CI tests the logic of everything upstream; the mart's correctness follows from its sources being correct.

---

## SCD2 on fuel types

`dim_fuel_type_snapshot` captures changes to fuel type categories. The specific use case is coal: its `decommission_date` was NULL for years, then populated in September 2024 when the last plant closed. With SCD2, you can:

- Query historic generation figures under coal's pre-decommission record
- Query post-decommission figures with the decommission date populated

In practice, analysts usually want current-state joins. But having the history means you can answer "what would coal generation look like classified as decommissioned, retroactively?" — a question that comes up in regulatory reporting.

---

## Clustering

`fct_generation_mix` and `fct_demand` are clustered on `settlement_date`. At the data volumes here (~2M rows maximum for a few years of data), Snowflake's micro-partition pruning handles most queries without explicit clustering. The cluster key is there for correctness of intent — if this dataset scaled to ten years of half-hourly data across all fuel types, you'd want it. At current scale, it demonstrates the right thinking without costing much in automatic reclustering credits.
