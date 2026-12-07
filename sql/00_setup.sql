-- 00_setup.sql
-- Control-plane objects for a governed CLUSTER BY AUTO rollout.
-- Run as a role that can create databases and roles (e.g. SYSADMIN + SECURITYADMIN).

USE ROLE SYSADMIN;
CREATE DATABASE IF NOT EXISTS OPTIMA_OPS;
CREATE SCHEMA IF NOT EXISTS OPTIMA_OPS.CONTROL;

-- Tables in scope for a wave. Nothing is altered unless it is listed here.
CREATE TABLE IF NOT EXISTS OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST (
    table_fqn        STRING   NOT NULL,
    wave             NUMBER   NOT NULL,
    owner_team       STRING,
    prior_cluster_by STRING,          -- explicit key captured before conversion, for rollback
    approved_by      STRING,
    added_at         TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Every enable / rollback action is written here.
CREATE TABLE IF NOT EXISTS OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (
    action_ts   TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
    table_fqn   STRING,
    action      STRING,      -- ENABLE_AUTO | SKIP | ROLLBACK_EXPLICIT | DROP_KEY | ERROR
    detail      STRING,
    executed_by STRING DEFAULT CURRENT_USER()
);

-- Point-in-time pruning baseline and periodic snapshots.
CREATE TABLE IF NOT EXISTS OPTIMA_OPS.CONTROL.PRUNING_SNAPSHOT (
    snapshot_ts          TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
    phase                STRING,      -- BASELINE | POST
    table_fqn            STRING,
    queries              NUMBER,
    partitions_scanned   NUMBER,
    partitions_total     NUMBER,
    pct_scanned          FLOAT,
    bytes_scanned        NUMBER,
    is_cluster_by_auto   STRING,
    cluster_by_keys      STRING
);

-- Key-selection history: lets you see WHEN Optima picked or changed a key.
CREATE TABLE IF NOT EXISTS OPTIMA_OPS.CONTROL.KEY_STATE_HISTORY (
    observed_at        TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP(),
    table_fqn          STRING,
    is_cluster_by_auto BOOLEAN,
    cluster_by_keys    STRING,
    raw_info           VARIANT
);

-- Least-privilege operator role. ALTER TABLE ... CLUSTER BY requires OWNERSHIP
-- on the target table, so the enable procedure runs as the table owner (EXECUTE AS OWNER).
USE ROLE SECURITYADMIN;
CREATE ROLE IF NOT EXISTS OPTIMA_OPERATOR;
GRANT USAGE ON DATABASE OPTIMA_OPS TO ROLE OPTIMA_OPERATOR;
GRANT USAGE ON SCHEMA OPTIMA_OPS.CONTROL TO ROLE OPTIMA_OPERATOR;
GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA OPTIMA_OPS.CONTROL TO ROLE OPTIMA_OPERATOR;
GRANT IMPORTED PRIVILEGES ON DATABASE SNOWFLAKE TO ROLE OPTIMA_OPERATOR;  -- ACCOUNT_USAGE reads
GRANT ROLE OPTIMA_OPERATOR TO ROLE SYSADMIN;
