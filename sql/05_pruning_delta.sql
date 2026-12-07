-- 05_pruning_delta.sql
-- Before/after comparison. Take POST snapshots weekly after a key appears:
-- CALL OPTIMA_OPS.CONTROL.CAPTURE_PRUNING('POST', 1, 7);

CREATE OR REPLACE VIEW OPTIMA_OPS.CONTROL.V_PRUNING_DELTA AS
WITH b AS (
    SELECT * FROM OPTIMA_OPS.CONTROL.PRUNING_SNAPSHOT WHERE phase = 'BASELINE'
    QUALIFY ROW_NUMBER() OVER (PARTITION BY table_fqn ORDER BY snapshot_ts DESC) = 1
), p AS (
    SELECT * FROM OPTIMA_OPS.CONTROL.PRUNING_SNAPSHOT WHERE phase = 'POST'
    QUALIFY ROW_NUMBER() OVER (PARTITION BY table_fqn ORDER BY snapshot_ts DESC) = 1
)
SELECT b.table_fqn,
       b.pct_scanned AS baseline_pct_scanned,
       p.pct_scanned AS post_pct_scanned,
       ROUND(b.pct_scanned - p.pct_scanned, 2) AS pct_points_improved,
       ROUND(b.bytes_scanned / NULLIF(b.queries, 0) / POWER(1024, 3), 3) AS baseline_gb_per_query,
       ROUND(p.bytes_scanned / NULLIF(p.queries, 0) / POWER(1024, 3), 3) AS post_gb_per_query,
       p.snapshot_ts AS last_post_snapshot
FROM b LEFT JOIN p ON p.table_fqn = b.table_fqn;
