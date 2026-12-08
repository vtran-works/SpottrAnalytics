-- ==========================================================================
-- Spottr Analytics · 01 Executive overview KPIs
-- Question: How is Spottr doing overall?
-- Runs on the Spottr app database (MariaDB / MySQL 8) after the sample data is loaded.
-- Only the simulated lifters are analysed (emails ending @sample.spottr.app).
-- "Today" is the day after the last workout in the data, so the queries keep working
-- whenever the sample data was loaded.
-- ==========================================================================

WITH sample_users AS (
    SELECT id, DATE(created_at) AS signup_date
    FROM users
    WHERE email LIKE '%@sample.spottr.app'
),
sample_workouts AS (
    SELECT w.id, w.user_id, DATE(w.started_at) AS workout_date
    FROM workouts w
    JOIN sample_users u ON u.id = w.user_id
    WHERE w.status = 'completed'
),
params AS (
    SELECT MAX(workout_date) AS last_day FROM sample_workouts
),
day_90 AS (
    -- Per lifter: did they train around day 90 (days 83–96), and was it long enough
    -- since they signed up for that to be possible (96+ days before the last day)?
    SELECT u.id,
           DATEDIFF(p.last_day, u.signup_date) >= 96 AS eligible,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 83 AND 96), 0) AS active
    FROM sample_users u
    CROSS JOIN params p
    LEFT JOIN sample_workouts w ON w.user_id = u.id
    GROUP BY u.id, u.signup_date, p.last_day
)
SELECT
    (SELECT COUNT(*) FROM sample_users)                                          AS sign_ups,
    (SELECT COUNT(DISTINCT user_id) FROM sample_workouts, params
      WHERE DATEDIFF(params.last_day, workout_date) < 29)                       AS active_last_30_days,
    (SELECT COUNT(*) FROM sample_workouts)                                       AS workouts_logged,
    (SELECT ROUND(100.0 * AVG(CASE WHEN eligible THEN active END), 1) FROM day_90) AS retention_d90_pct,
    (SELECT ROUND(100.0 * SUM(we.planned_exercise_id IS NOT NULL) / COUNT(*), 1)
       FROM workout_exercises we
       JOIN sample_workouts w ON w.id = we.workout_id)                           AS swap_rate_pct;
