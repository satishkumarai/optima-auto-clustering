# optima-auto-clustering

A governed rollout toolkit for **Snowflake Optima Clustering automatic clustering key selection** (`CLUSTER BY AUTO`, generally available).

`ALTER TABLE t CLUSTER BY AUTO` is one statement. Running it across hundreds of tables is an operational change, not a single statement. This repo adds what the statement lacks:

| Gap | What this repo adds |
|---|---|
| Which tables? | `sql/01_candidate_discovery.sql`: ranks tables by scan time and pruning, flags explicit-key and append-only tables |
| Did it help? | `sql/02_baseline_capture.sql` + `sql/05_pruning_delta.sql`: before/after pruning per table |
| Controlled change | `sql/03_enable_wave.sql`: allowlist + waves + dry run + audit log; drops explicit keys first (required) |
| When did Optima act? | `sql/04_monitor.sql`: a task polls `SYSTEM$CLUSTERING_INFORMATION` and records every key decision |
| Cost guardrails | `sql/06_alerts.sql`: Alerts for credit spikes, key changes, pruning regression (resource monitors can't cap clustering) |
| Undo | `sql/07_rollback.sql`: restore the captured explicit key, or drop clustering |

## Interactive Quickstart Guide

A standalone, browser-based guide covering architecture, prerequisites, deployment, rollout workflow, monitoring, cost controls, rollback, troubleshooting, and operational checks:

[Open the interactive Quickstart](https://satishkumarai.github.io/optima-auto-clustering/QUICKSTART.html)

The guide is a single self-contained file, served with GitHub Pages ([source](QUICKSTART.html)).

## Quickstart
```sql
-- 1. Control plane
!source sql/00_setup.sql
!source sql/02_baseline_capture.sql
!source sql/03_enable_wave.sql
!source sql/04_monitor.sql
!source sql/05_pruning_delta.sql
!source sql/07_rollback.sql

-- 2. Pick candidates, add to wave 1
INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST (table_fqn, wave, owner_team, approved_by)
VALUES ('ANALYTICS.CORE.FACT_ORDERS', 1, 'commerce-data', 'platform-arch');

-- 3. Baseline, dry run, enable
CALL OPTIMA_OPS.CONTROL.CAPTURE_PRUNING('BASELINE', 1, 14);
CALL OPTIMA_OPS.CONTROL.ENABLE_AUTO_WAVE(1, TRUE);
CALL OPTIMA_OPS.CONTROL.ENABLE_AUTO_WAVE(1, FALSE);
ALTER TASK OPTIMA_OPS.CONTROL.T_RECORD_KEY_STATE RESUME;

-- 4. Weekly
CALL OPTIMA_OPS.CONTROL.CAPTURE_PRUNING('POST', 1, 7);
SELECT * FROM OPTIMA_OPS.CONTROL.V_PRUNING_DELTA;
SELECT * FROM OPTIMA_OPS.CONTROL.V_ROLLOUT_STATUS;
```
`demo/demo_workload.sql` reproduces every behaviour described below on a 20M-row synthetic table.

## Verified behaviour (tested in a live account)
- `CREATE TABLE ... CLUSTER BY AUTO` returns `is_cluster_by_auto: true, cluster_by_keys: null` until Optima decides on a key.
- Converting an explicit key directly fails: *"Cannot drop manually selected clustering key for AUTO. Drop the manual clustering key first."* The enable procedure handles this and saves the old key.
- `SHOW TABLES.automatic_clustering` showed `OFF` for AUTO tables, while `INFORMATION_SCHEMA.TABLES.AUTO_CLUSTERING_ON` showed `YES`. Use `IS_CLUSTER_BY_AUTO` plus INFORMATION_SCHEMA.
- `cluster_by` in SHOW TABLES is `LINEAR` for tables created with AUTO, but empty for tables altered to AUTO.
- A clone of an AUTO table keeps `IS_CLUSTER_BY_AUTO = YES` but starts with `AUTO_CLUSTERING_ON = NO` (suspended).
- After rollback to an explicit key, `SYSTEM$CLUSTERING_INFORMATION` reports `version: OPTIMA`. Rolling back does not put the table back on Classic.
- In Snowflake Scripting, `v := PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION(:fqn))` failed for an explicit-key table; `SELECT ... INTO` works.

## Docs
- [docs/architecture.md](docs/architecture.md)
- [docs/runbook.md](docs/runbook.md)
- [docs/finops.md](docs/finops.md)

## Known limitations
- `QUERY_HISTORY` partition counts are per query. Discovery and baseline only use single-table queries. Self-joins can still push the percentage above 100%.
- `ACCOUNT_USAGE` lags by up to a few hours, so baselines are only meaningful over days of data.
- `06_alerts.sql` creates an email notification integration; edit the recipients before you deploy it.
