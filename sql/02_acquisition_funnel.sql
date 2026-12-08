-- ==========================================================================
-- Spottr Analytics · 02 Acquisition + funnel
-- Question: Where do new users drop off before they become regular lifters?
-- Techniques: CTEs, window functions (LAG, running SUM), conditional aggregation, UNION ALL
-- ==========================================================================


-- 2a. Sign-ups by month, with month-over-month change and a running total
WITH monthly AS (
    SELECT DATE_FORMAT(created_at, '%Y-%m') AS signup_month,
           COUNT(*) AS sign_ups
    FROM users
    WHERE email LIKE '%@sample.spottr.app'
    GROUP BY DATE_FORMAT(created_at, '%Y-%m')
)
SELECT signup_month,
       sign_ups,
       sign_ups - LAG(sign_ups) OVER (ORDER BY signup_month)   AS change_vs_last_month,
       SUM(sign_ups) OVER (ORDER BY signup_month)              AS running_total
FROM monthly
ORDER BY signup_month;


-- 2b. Funnel: sign-up → onboarding → first workout → active at day 30 → active at day 90
-- Only lifters who signed up long enough ago to reach day 90 (96+ days before the last day).
WITH sample_users AS (
    SELECT id, onboarded_at, DATE(created_at) AS signup_date
    FROM users
    WHERE email LIKE '%@sample.spottr.app'
),
sample_workouts AS (
    SELECT w.user_id, DATE(w.started_at) AS workout_date
    FROM workouts w
    JOIN sample_users u ON u.id = w.user_id
    WHERE w.status = 'completed'
),
params AS (
    SELECT MAX(workout_date) AS last_day FROM sample_workouts
),
per_lifter AS (
    SELECT u.id,
           u.onboarded_at IS NOT NULL                                                    AS onboarded,
           COUNT(w.workout_date) > 0                                                     AS started,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 23 AND 36), 0)   AS active_d30,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 83 AND 96), 0)   AS active_d90
    FROM sample_users u
    CROSS JOIN params p
    LEFT JOIN sample_workouts w ON w.user_id = u.id
    WHERE DATEDIFF(p.last_day, u.signup_date) >= 96
    GROUP BY u.id, u.onboarded_at
)
SELECT '1. Signed up'        AS stage, COUNT(*)        AS lifters FROM per_lifter
UNION ALL SELECT '2. Onboarded',        SUM(onboarded)  FROM per_lifter
UNION ALL SELECT '3. Logged a workout', SUM(started)    FROM per_lifter
UNION ALL SELECT '4. Active at day 30', SUM(active_d30) FROM per_lifter
UNION ALL SELECT '5. Active at day 90', SUM(active_d90) FROM per_lifter
ORDER BY stage;


-- 2c. Who never logs a single workout? By experience level and by onboarding
WITH sample_users AS (
    SELECT id,
           COALESCE(experience, '(no level)')                                          AS experience,
           CASE WHEN onboarded_at IS NULL THEN 'Skipped onboarding' ELSE 'Finished onboarding' END AS onboarding
    FROM users
    WHERE email LIKE '%@sample.spottr.app'
),
per_lifter AS (
    SELECT u.id, u.experience, u.onboarding,
           NOT EXISTS (SELECT 1 FROM workouts w WHERE w.user_id = u.id AND w.status = 'completed') AS never_started
    FROM sample_users u
)
SELECT 'Experience level' AS breakdown, experience AS grp,
       COUNT(*) AS lifters, ROUND(100.0 * AVG(never_started), 1) AS never_started_pct
FROM per_lifter
GROUP BY experience
UNION ALL
SELECT 'Onboarding', onboarding,
       COUNT(*), ROUND(100.0 * AVG(never_started), 1)
FROM per_lifter
GROUP BY onboarding
ORDER BY breakdown, never_started_pct DESC;
