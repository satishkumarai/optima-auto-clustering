-- 06_alerts.sql
-- Resource monitors cannot cap serverless clustering credits, so Alerts are the guardrail.
-- Requires a notification integration; replace OPTIMA_EMAIL_INT and the recipient.

CREATE NOTIFICATION INTEGRATION IF NOT EXISTS OPTIMA_EMAIL_INT
    TYPE = EMAIL ENABLED = TRUE ALLOWED_RECIPIENTS = ('platform-team@example.com');

-- 1. Daily Optima credits on any rollout table exceed 2x its trailing 14-day average.
CREATE OR REPLACE ALERT OPTIMA_OPS.CONTROL.A_OPTIMA_CREDIT_SPIKE
    SCHEDULE = 'USING CRON 0 7 * * * UTC'
    IF (EXISTS (
        WITH d AS (
            SELECT c.table_fqn, c.usage_date, c.credits_used,
                   AVG(c.credits_used) OVER (PARTITION BY c.table_fqn ORDER BY c.usage_date
                        ROWS BETWEEN 14 PRECEDING AND 1 PRECEDING) AS trailing_avg
            FROM OPTIMA_OPS.CONTROL.V_OPTIMA_CREDITS c
            JOIN OPTIMA_OPS.CONTROL.ROLLOUT_ALLOWLIST al ON UPPER(al.table_fqn) = UPPER(c.table_fqn)
            WHERE c.version = 'OPTIMA')
        SELECT 1 FROM d WHERE usage_date = CURRENT_DATE() - 1 AND credits_used > 2 * trailing_avg AND trailing_avg > 0))
    THEN CALL SYSTEM$SEND_EMAIL('OPTIMA_EMAIL_INT', 'platform-team@example.com',
        'Optima clustering credit spike', 'Check OPTIMA_OPS.CONTROL.V_OPTIMA_CREDITS for yesterday.');

-- 2. Optima applied or changed a key in the last 6 hours (billing starts when a key is applied).
CREATE OR REPLACE ALERT OPTIMA_OPS.CONTROL.A_KEY_CHANGED
    SCHEDULE = 'USING CRON 30 */6 * * * UTC'
    IF (EXISTS (SELECT 1 FROM OPTIMA_OPS.CONTROL.KEY_STATE_HISTORY
                WHERE observed_at >= DATEADD(hour, -6, CURRENT_TIMESTAMP()) AND cluster_by_keys IS NOT NULL))
    THEN CALL SYSTEM$SEND_EMAIL('OPTIMA_EMAIL_INT', 'platform-team@example.com',
        'Optima applied/changed a clustering key', 'See OPTIMA_OPS.CONTROL.V_ROLLOUT_STATUS.');

-- 3. Pruning regressed versus baseline.
CREATE OR REPLACE ALERT OPTIMA_OPS.CONTROL.A_PRUNING_REGRESSION
    SCHEDULE = 'USING CRON 0 8 * * 1 UTC'
    IF (EXISTS (SELECT 1 FROM OPTIMA_OPS.CONTROL.V_PRUNING_DELTA WHERE pct_points_improved < -5))
    THEN CALL SYSTEM$SEND_EMAIL('OPTIMA_EMAIL_INT', 'platform-team@example.com',
        'Pruning regression on an AUTO table', 'See OPTIMA_OPS.CONTROL.V_PRUNING_DELTA.');

-- ALTER ALERT OPTIMA_OPS.CONTROL.A_OPTIMA_CREDIT_SPIKE RESUME;
-- ALTER ALERT OPTIMA_OPS.CONTROL.A_KEY_CHANGED RESUME;
-- ALTER ALERT OPTIMA_OPS.CONTROL.A_PRUNING_REGRESSION RESUME;
