# Runbook

## Lifecycle states
| State | How to detect | Billed? |
|---|---|---|
| LEARNING | `is_cluster_by_auto=true`, `cluster_by_keys=null` | No |
| EXPERIMENTING | Not directly visible; `cluster_by_keys` may appear while still being validated | No (per Snowflake) |
| KEY APPLIED | `cluster_by_keys` set, credits in `AUTOMATIC_CLUSTERING_HISTORY` with `VERSION='OPTIMA'` | Yes, per ingested uncompressed GB, overlap = 1 |
| ADAPTED | `KEY_STATE_HISTORY` shows a new key value | Yes |

Billing starts when a key is applied. This repo records that moment from the first time `cluster_by_keys` is non-null; the docs don't say whether a key under test is visible.

## Gotchas found in testing
1. **Explicit to AUTO fails directly.** You must `DROP CLUSTERING KEY` first. The enable proc saves the old key in `prior_cluster_by` before it drops it.
2. **Don't trust `SHOW TABLES.automatic_clustering` for AUTO tables.** It showed `OFF` while INFORMATION_SCHEMA showed `AUTO_CLUSTERING_ON=YES`.
3. **Clones are suspended.** Dev/test clones of AUTO tables keep AUTO but don't recluster. That's good for cost, but it makes pruning tests on clones misleading. Run `ALTER TABLE ... RESUME RECLUSTER` only if you mean it.
4. **Rollback stays on Optima.** A restored explicit key showed `version: OPTIMA`. You cannot use rollback to get back to Classic.
5. **Rollback is a key change.** Restoring an explicit key triggers a one-time cost based on the table's current size.

## Suspend/resume is not a cost control
Under Optima, resuming charges catch-up for data ingested while suspended. To stop paying, `DROP CLUSTERING KEY`. To pause for a bulk backfill, it's fine to suspend; expect the catch-up charge when you resume.

## Monitor
- `V_ROLLOUT_STATUS`: daily. Tables stuck in LEARNING for weeks are a valid result: Optima is conservative and may never apply a key. Consider choosing an explicit key yourself if pruning matters.
- `V_OPTIMA_CREDITS`: compare against `rows/bytes ingested` for that table. Credits should track ingestion, not query volume.
- `V_PRUNING_DELTA`: weekly. A drop of more than 5 percentage points triggers `A_PRUNING_REGRESSION`.

## Failure modes
| Failure | Effect | Response |
|---|---|---|
| Enable proc hits a table it doesn't own | Row logged as `ERROR`; wave continues | Fix ownership, rerun wave (idempotent: AUTO tables are skipped) |
| Workload too sparse | No key ever applied | Expected; zero cost; decide manually |
| Heavy UPDATE/MERGE churn on AUTO table | Credits scale with rewritten GB | Review in `V_OPTIMA_CREDITS`; compare with an explicit key's expected overlap |
| ACCOUNT_USAGE latency | Empty or partial snapshots | Use windows of at least 7 days |
