-- 03_enable_wave.sql
-- Enable CLUSTER BY AUTO for one wave of allowlisted tables.
-- Observed behaviour (verified in testing):
--   ALTER TABLE t CLUSTER BY AUTO on a table with an explicit key fails with
--   "Cannot drop manually selected clustering key for AUTO. Drop the manual clustering key first".
-- So the procedure records the explicit key (for rollback), drops it, then sets AUTO.
-- P_DRY_RUN = TRUE logs the intended actions without altering anything.

CREATE OR REPLACE PROCEDURE OPTIMA_OPS.CONTROL.ENABLE_AUTO_WAVE(P_WAVE NUMBER, P_DRY_RUN BOOLEAN)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    c CURSOR FOR SELECT table_fqn FROM OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST WHERE wave = ?;
    v_fqn STRING;
    v_info VARIANT;
    v_key STRING;
    v_done NUMBER DEFAULT 0;
    v_err  NUMBER DEFAULT 0;
BEGIN
    OPEN c USING (:P_WAVE);
    FOR rec IN c DO
        v_fqn := rec.table_fqn;
        BEGIN
            SELECT PARSE_JSON(SYSTEM$CLUSTERING_INFORMATION(:v_fqn)) INTO :v_info;
            IF (v_info:is_cluster_by_auto::BOOLEAN = TRUE) THEN
                INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
                    VALUES (:v_fqn, 'SKIP', 'already CLUSTER BY AUTO');
                CONTINUE;
            END IF;
            v_key := v_info:cluster_by_keys::STRING;

            IF (P_DRY_RUN) THEN
                INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
                    VALUES (:v_fqn, 'DRY_RUN', 'would enable AUTO; prior key=' || COALESCE(:v_key, 'none'));
                CONTINUE;
            END IF;

            UPDATE OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST SET prior_cluster_by = :v_key WHERE table_fqn = :v_fqn;
            IF (v_key IS NOT NULL) THEN
                EXECUTE IMMEDIATE 'ALTER TABLE IDENTIFIER(''' || v_fqn || ''') DROP CLUSTERING KEY';
            END IF;
            EXECUTE IMMEDIATE 'ALTER TABLE IDENTIFIER(''' || v_fqn || ''') CLUSTER BY AUTO';

            INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
                VALUES (:v_fqn, 'ENABLE_AUTO', 'prior key=' || COALESCE(:v_key, 'none'));
            v_done := v_done + 1;
        EXCEPTION
            WHEN OTHER THEN
                v_err := v_err + 1;
                INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
                    VALUES (:v_fqn, 'ERROR', :SQLERRM);
        END;
    END FOR;
    RETURN 'wave ' || P_WAVE || ': enabled=' || v_done || ' errors=' || v_err || ' dry_run=' || P_DRY_RUN;
END;
$$;

-- Usage:
-- INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST (table_fqn, wave, owner_team, approved_by)
--   VALUES ('ANALYTICS.CORE.FACT_ORDERS', 1, 'commerce-data', 'platform-arch');
-- CALL OPTIMA_OPS.CONTROL.ENABLE_AUTO_WAVE(1, TRUE);   -- dry run
-- CALL OPTIMA_OPS.CONTROL.ENABLE_AUTO_WAVE(1, FALSE);
