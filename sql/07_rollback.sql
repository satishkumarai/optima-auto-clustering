-- 07_rollback.sql
-- Revert a table to its pre-rollout explicit key, or drop clustering entirely.
-- Caution: re-applying an explicit key is a key change -> one-time clustering cost
-- based on current table size (Optima applies the overlap factor to the whole table).

CREATE OR REPLACE PROCEDURE OPTIMA_OPS.CONTROL.ROLLBACK_TABLE(P_TABLE_FQN STRING)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS OWNER
AS
$$
DECLARE
    v_prior STRING;
BEGIN
    SELECT MAX(prior_cluster_by) INTO :v_prior
    FROM OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST WHERE table_fqn = :P_TABLE_FQN;

    IF (v_prior IS NULL) THEN
        EXECUTE IMMEDIATE 'ALTER TABLE IDENTIFIER(''' || P_TABLE_FQN || ''') DROP CLUSTERING KEY';
        INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
            VALUES (:P_TABLE_FQN, 'DROP_KEY', 'no prior explicit key');
        RETURN 'dropped clustering key on ' || P_TABLE_FQN;
    END IF;

    -- cluster_by_keys is returned as e.g. LINEAR(C1, C2); it is valid CLUSTER BY input.
    EXECUTE IMMEDIATE 'ALTER TABLE IDENTIFIER(''' || P_TABLE_FQN || ''') CLUSTER BY ' ||
        REGEXP_REPLACE(v_prior, '^LINEAR', '');
    INSERT INTO OPTIMA_OPS.CONTROL.ROLLOUT_AUDIT (table_fqn, action, detail)
        VALUES (:P_TABLE_FQN, 'ROLLBACK_EXPLICIT', :v_prior);
    RETURN 'restored ' || v_prior || ' on ' || P_TABLE_FQN;
END;
$$;

-- CALL OPTIMA_OPS.CONTROL.ROLLBACK_TABLE('ANALYTICS.CORE.FACT_ORDERS');
