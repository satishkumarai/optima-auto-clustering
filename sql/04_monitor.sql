-- 04_monitor.sql
-- Optima does not announce when it picks a key. Poll SYSTEM$CLUSTERING_INFORMATION
-- and persist changes so you have a timeline of key decisions.

CREATE OR REPLACE PROCEDURE OPTIMA_OPS.CONTROL.RECORD_KEY_STATE()
RETURNS STRING
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    c CURSOR FOR SELECT DISTINCT table_fqn FROM OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST;
    v_fqn STRING;
    v_info VARIANT;
    v_changed NUMBER DEFAULT 0;
BEGIN
    FOR rec IN c DO
        v_fqn := rec.table_fqn;
        SELECT PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION(:v_fqn)) INTO :v_info;
        -- Only insert when the key differs from the last observation.
        INSERT INTO OPTIMA_OPS.CONTROL.KEY_STATE_HISTORY (table_fqn, is_cluster_by_auto, cluster_by_keys, raw_info)
        SELECT :v_fqn, :v_info:is_cluster_by_auto::BOOLEAN, :v_info:cluster_by_keys::STRING, :v_info
        WHERE NOT EXISTS (
            SELECT 1 FROM (
                SELECT cluster_by_keys, is_cluster_by_auto FROM OPTIMA_OPS.CONTROL.KEY_STATE_HISTORY
                WHERE table_fqn = :v_fqn
                QUALIFY ROW_NUMBER() OVER (ORDER BY observed_at DESC) = 1) last
            WHERE EQUAL_NULL(last.cluster_by_keys, :v_info:cluster_by_keys::STRING)
              AND EQUAL_NULL(last.is_cluster_by_auto, :v_info:is_cluster_by_auto::BOOLEAN));
        v_changed := v_changed + SQLROWCOUNT;
    END FOR;
    RETURN 'state changes recorded: ' || v_changed;
END;
$$;

CREATE OR REPLACE TASK OPTIMA_OPS.CONTROL.T_RECORD_KEY_STATE
    SCHEDULE = 'USING CRON 0 */6 * * * UTC'
    USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
AS CALL OPTIMA_OPS.CONTROL.RECORD_KEY_STATE();
-- ALTER TASK OPTIMA_OPS.CONTROL.T_RECORD_KEY_STATE RESUME;

-- Rollout status. NOTE: do not use SHOW TABLES.automatic_clustering to judge AUTO tables;
-- in testing it reported OFF while INFORMATION_SCHEMA.TABLES.AUTO_CLUSTERING_ON reported YES.
CREATE OR REPLACE VIEW OPTIMA_OPS.CONTROL.V_ROLLOUT_STATUS AS
SELECT al.wave, al.table_fqn, al.owner_team, al.prior_cluster_by,
       k.is_cluster_by_auto, k.cluster_by_keys AS current_auto_key, k.observed_at AS key_observed_at,
       CASE WHEN k.cluster_by_keys IS NULL THEN 'LEARNING (no key yet, not billed)'
            ELSE 'KEY APPLIED (billed per ingested GB)' END AS state
FROM OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST al
LEFT JOIN OPTIMA_OPS.CONTROL.KEY_STATE_HISTORY k
  ON k.table_fqn = al.table_fqn
QUALIFY ROW_NUMBER() OVER (PARTITION BY al.table_fqn ORDER BY k.observed_at DESC NULLS LAST) = 1;

-- Optima credits per rollout table (VERSION distinguishes OPTIMA from CLASSIC).
CREATE OR REPLACE VIEW OPTIMA_OPS.CONTROL.V_OPTIMA_CREDITS AS
SELECT TO_DATE(h.start_time) AS usage_date,
       h.database_name || '.' || h.schema_name || '.' || h.table_name AS table_fqn,
       h.version,
       SUM(h.credits_used) AS credits_used,
       SUM(h.num_bytes_reclustered) / POWER(1024, 3) AS gb_reclustered
FROM SNOWFLAKE.ACCOUNT_USAGE.AUTOMATIC_CLUSTERING_HISTORY h
WHERE h.start_time >= DATEADD(day, -90, CURRENT_TIMESTAMP())
GROUP BY 1, 2, 3;
