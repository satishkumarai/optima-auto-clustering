-- demo_workload.sql
-- Reproduces the observations reported in the article. Uses OPTIMA_OPS.DEMO only.

CREATE SCHEMA IF NOT EXISTS OPTIMA_OPS.DEMO;

-- 1. Randomly ordered fact table (worst case for pruning), created with AUTO.
CREATE OR REPLACE TABLE OPTIMA_OPS.DEMO.EVENTS CLUSTER BY AUTO AS
SELECT SEQ4() AS event_id,
       DATEADD(second, UNIFORM(0, 31536000, RANDOM()), DATEADD(year, -1, CURRENT_DATE())::TIMESTAMP_NTZ) AS event_ts,
       UNIFORM(1, 5000, RANDOM()) AS customer_id,
       ARRAY_CONSTRUCT('US','DE','IN','BR','JP')[UNIFORM(0,4,RANDOM())]::STRING AS region,
       UNIFORM(1, 1000, RANDOM())::NUMBER(10,2) AS amount
FROM TABLE(GENERATOR(ROWCOUNT => 20000000));

-- Immediately after: is_cluster_by_auto=true, cluster_by_keys=null (learning phase)
SELECT SYSTEM$CLUSTERING_INFORMATION('OPTIMA_OPS.DEMO.EVENTS');

-- 2. Baseline pruning for a selective query
ALTER SESSION SET USE_CACHED_RESULT = FALSE;
SELECT COUNT(*), SUM(amount) FROM OPTIMA_OPS.DEMO.EVENTS
WHERE customer_id = 42 AND event_ts >= DATEADD(day, -180, CURRENT_DATE()) AND event_ts < DATEADD(day, -173, CURRENT_DATE());
SELECT operator_statistics:pruning:partitions_scanned::INT AS scanned,
       operator_statistics:pruning:partitions_total::INT   AS total
FROM TABLE(GET_QUERY_OPERATOR_STATS(LAST_QUERY_ID())) WHERE operator_type = 'TableScan';

-- 3. Explicit -> AUTO requires a drop first (the direct ALTER errors)
CREATE OR REPLACE TABLE OPTIMA_OPS.DEMO.T_EXPLICIT (c1 NUMBER, c2 TIMESTAMP_NTZ) CLUSTER BY (c1);
-- ALTER TABLE OPTIMA_OPS.DEMO.T_EXPLICIT CLUSTER BY AUTO;   -- fails
ALTER TABLE OPTIMA_OPS.DEMO.T_EXPLICIT DROP CLUSTERING KEY;
ALTER TABLE OPTIMA_OPS.DEMO.T_EXPLICIT CLUSTER BY AUTO;

-- 4. Clones inherit AUTO but start suspended
CREATE OR REPLACE TABLE OPTIMA_OPS.DEMO.EVENTS_CLONE CLONE OPTIMA_OPS.DEMO.EVENTS;

-- 5. Compare metadata surfaces
SHOW TABLES IN SCHEMA OPTIMA_OPS.DEMO;
SELECT "name", "cluster_by", "automatic_clustering", "is_cluster_by_auto" FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));
SELECT table_name, clustering_key, auto_clustering_on, is_cluster_by_auto
FROM OPTIMA_OPS.INFORMATION_SCHEMA.TABLES WHERE table_schema = 'DEMO' ORDER BY 1;

-- 6. Generate a repeatable filtered workload so Optima has query patterns to learn from.
--    Schedule this (e.g. hourly task) for several days, then re-check step 1/2.
CREATE OR REPLACE TASK OPTIMA_OPS.DEMO.T_WORKLOAD
    SCHEDULE = '60 MINUTE' USER_TASK_MANAGED_INITIAL_WAREHOUSE_SIZE = 'XSMALL'
AS
    SELECT region, COUNT(*), SUM(amount) FROM OPTIMA_OPS.DEMO.EVENTS
    WHERE event_ts >= DATEADD(day, -UNIFORM(1, 300, RANDOM()), CURRENT_DATE()::TIMESTAMP_NTZ)
      AND event_ts <  DATEADD(day, 7, DATEADD(day, -UNIFORM(1, 300, RANDOM()), CURRENT_DATE()::TIMESTAMP_NTZ))
    GROUP BY region;
-- ALTER TASK OPTIMA_OPS.DEMO.T_WORKLOAD RESUME;
