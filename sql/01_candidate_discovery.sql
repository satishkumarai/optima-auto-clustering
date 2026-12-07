-- 01_candidate_discovery.sql
-- Rank tables where CLUSTER BY AUTO is most likely to pay off:
-- large, frequently filtered, poorly pruned, and not already clustered.
-- ACCOUNT_USAGE latency: up to ~45 min for QUERY_HISTORY, up to 90 min for TABLES.

WITH scans AS (
    SELECT
        f.value:objectName::STRING                         AS table_fqn,
        COUNT(DISTINCT q.query_id)                         AS queries_30d,
        SUM(q.partitions_scanned)                          AS partitions_scanned,
        SUM(q.partitions_total)                            AS partitions_total,
        SUM(q.bytes_scanned)                               AS bytes_scanned,
        SUM(q.total_elapsed_time) / 1000 / 3600            AS elapsed_hours
    FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY q
    JOIN SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY a ON a.query_id = q.query_id
       , LATERAL FLATTEN(a.base_objects_accessed) f
    WHERE q.start_time >= DATEADD(day, -30, CURRENT_TIMESTAMP())
      AND q.query_type = 'SELECT'
      AND f.value:objectDomain::STRING = 'Table'
      AND q.partitions_total > 0
      AND ARRAY_SIZE(a.base_objects_accessed) = 1   -- QUERY_HISTORY partition counts are per query, not per table
    GROUP BY 1
)
SELECT
    t.table_catalog || '.' || t.table_schema || '.' || t.table_name AS table_fqn,
    ROUND(t.bytes / POWER(1024, 3), 1)              AS size_gb,
    t.row_count,
    t.clustering_key,
    t.is_cluster_by_auto,
    s.queries_30d,
    ROUND(100 * s.partitions_scanned / NULLIF(s.partitions_total, 0), 1) AS pct_partitions_scanned,
    ROUND(s.elapsed_hours, 2)                       AS elapsed_hours_30d,
    CASE
        WHEN t.clustering_key IS NOT NULL AND t.is_cluster_by_auto = 'NO'
            THEN 'EXPLICIT KEY - review before converting (Classic stays Classic)'
        WHEN t.bytes < 100 * POWER(1024, 3)
            THEN 'SMALL - low expected benefit'
        WHEN s.partitions_scanned / NULLIF(s.partitions_total, 0) > 0.5
            THEN 'STRONG CANDIDATE'
        ELSE 'ALREADY PRUNES WELL - check ingest pattern first'
    END AS recommendation
FROM SNOWFLAKE.ACCOUNT_USAGE.TABLES t
JOIN scans s
  ON s.table_fqn = t.table_catalog || '.' || t.table_schema || '.' || t.table_name
WHERE t.deleted IS NULL
  AND t.table_type = 'BASE TABLE'
  AND t.is_cluster_by_auto = 'NO'
ORDER BY s.elapsed_hours DESC
LIMIT 50;

-- Ingest-pattern check: append-only tables loaded in time order already prune well on
-- an explicit timestamp key whose overlap factor is ~0. AUTO keys are billed at overlap = 1.
-- Run per candidate:
-- SELECT DATE_TRUNC('day', start_time) d, SUM(rows_inserted), SUM(rows_updated), SUM(rows_deleted)
-- FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY WHERE query_text ILIKE '%<table>%' AND query_type IN ('INSERT','MERGE','UPDATE','DELETE','COPY')
-- GROUP BY 1 ORDER BY 1;
