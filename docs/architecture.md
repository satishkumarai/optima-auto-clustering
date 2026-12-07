# Architecture

## Before: manual key ownership
```mermaid
flowchart LR
  A[Query patterns change] --> B[Someone notices slow queries]
  B --> C[Engineer analyzes pruning / SYSTEM$CLUSTERING_INFORMATION]
  C --> D[Picks a key, ALTER TABLE CLUSTER BY]
  D --> E[Clustering Classic: compute-hour billing]
  E --> F[Key goes stale as workload drifts]
  F --> B
```
The loop only works for the few tables someone is watching. Everything else stays unclustered or keeps a stale key.

## After: Optima owns the key, platform team owns the rollout
```mermaid
flowchart LR
  subgraph Control[OPTIMA_OPS.CONTROL - platform team]
    AL[ROLLOUT_ALLOWLIST] --> EN[ENABLE_AUTO_WAVE]
    EN --> AU[ROLLOUT_AUDIT]
    T[Task: RECORD_KEY_STATE] --> KS[KEY_STATE_HISTORY]
    PS[PRUNING_SNAPSHOT] --> PD[V_PRUNING_DELTA]
    AH[AUTOMATIC_CLUSTERING_HISTORY] --> AL2[Alerts]
    PD --> AL2
    KS --> AL2
  end
  EN -- CLUSTER BY AUTO --> TB[(Business tables)]
  TB --> OP[Optima: learn -> experiment -> validate -> apply]
  OP --> TB
  T -. polls .-> TB
```

## What moved
| Removed | Simplified | New responsibility |
|---|---|---|
| Per-table key analysis | Clustering becomes a per-table on/off decision | Decide which tables *not* to put on AUTO |
| Periodic key reviews | Billing is per ingested GB, not compute hours | Track key decisions you didn't make |
| | | Spot regressions yourself; Optima says it adapts, but you still need evidence |

## Trust boundaries
- `ALTER TABLE ... CLUSTER BY` requires **OWNERSHIP**. The enable and rollback procedures run `EXECUTE AS OWNER`. Deploy them with a role that owns, or inherits ownership of, the target tables. `OPTIMA_OPERATOR` can call them but cannot alter tables directly.
- The allowlist is the change gate. Nothing outside it is touched, and every action is logged with `CURRENT_USER()`.
- Clustering credits are serverless and **cannot be capped by resource monitors**. Alerts are the only automated guardrail.
