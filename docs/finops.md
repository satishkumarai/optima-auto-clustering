# FinOps model

Optima cost = uncompressed GB ingested × rate × overlap factor (0–1).
Rate at GA: **0.007 credits per uncompressed GB** (Snowflake blog). Check the current Service Consumption Table.

| | Explicit key (Optima) | AUTO key |
|---|---|---|
| Overlap factor | 0–1, depends on how naturally ordered arriving data is | **Always 1** |
| One-time cost on key set/change | Yes, sized on the existing table | No |
| Experimentation | n/a | Not billed |
| Billing starts | Immediately | After a key is validated and applied |

## The decision this creates
AUTO removes the up-front cost and the risk of a bad guess. In exchange, every ingested GB is billed at full rate once a key exists.

- **Append-only, time-ordered loads queried by time** (e.g. hourly loads filtered by event date): an explicit `CLUSTER BY (TO_DATE(event_ts))` has an overlap factor near 0, so ongoing cost is near zero. On AUTO, the same table pays full rate. **Prefer explicit.**
- **Random-order arrival, filters on non-time columns, or patterns you can't predict:** an explicit key would be near overlap 1 anyway. AUTO costs about the same and picks the key for you. **Prefer AUTO.**
- **Huge existing table, low ingest:** AUTO avoids the one-time full-table cost. **Prefer AUTO.**
- **Heavy UPDATE/MERGE that changes key values:** overlap is about 1 either way, so the cost is the same. Decide on which approach chooses keys better.

## Worked example (rate × volume only, no measured data)
For a table ingesting 500 uncompressed GB/day:
- AUTO, key applied: 500 × 0.007 × 1 = **3.5 credits/day**
- Explicit, overlap 0.1: 500 × 0.007 × 0.1 = **0.35 credits/day**

This is arithmetic from the published formula, not a measurement. Use `V_OPTIMA_CREDITS` for your real numbers.

## What can't be capped
Resource monitors don't apply to the AUTOMATIC_CLUSTERING service. Use `06_alerts.sql`.
