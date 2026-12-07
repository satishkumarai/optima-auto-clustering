-- 02_baseline_capture.sql
-- Capture pruning for every allowlisted table BEFORE enabling AUTO.
-- Without a baseline you cannot tell whether Optima helped, did nothing, or regressed.

CREATE OR REPLACE PROCEDURE OPTIMA_OPS.CONTROL.CAPTURE_PRUNING(P_PHASE STRING, P_WAVE NUMBER, P_DAYS NUMBER)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
BEGIN
    INSERT INTO OPTIMA_OPS.CONTROL.PRUNING_SNAPSHOT
        (phase, table_fqn, queries, partitions_scanned, partitions_total, pct_scanned, bytes_scanned)
    SELECT :P_PHASE,
           al.table_fqn,
           COUNT(DISTINCT q.query_id),
           SUM(q.partitions_scanned),
           SUM(q.partitions_total),
           ROUND(100 * SUM(q.partitions_scanned) / NULLIF(SUM(q.partitions_total), 0), 2),
           SUM(q.bytes_scanned)
    FROM OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST al
    JOIN SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY a
      ON a.query_start_time >= DATEADD(day, -:P_DAYS, CURRENT_TIMESTAMP())
    , LATERAL FLATTEN(a.base_objects_accessed) f
    JOIN SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY q ON q.query_id = a.query_id
    WHERE al.wave = :P_WAVE
      AND UPPER(f.value:objectName::STRING) = UPPER(al.table_fqn)
      AND q.query_type = 'SELECT'
      AND q.partitions_total > 0
      AND ARRAY_SIZE(a.base_objects_accessed) = 1   -- QUERY_HISTORY partition counts are per query, not per table
    GROUP BY al.table_fqn;
    RETURN 'Captured ' || :P_PHASE || ' for wave ' || :P_WAVE;
END;
$$;

-- Usage:
-- CALL OPTIMA_OPS.CONTROL.CAPTURE_PRUNING('BASELINE', 1, 14);
