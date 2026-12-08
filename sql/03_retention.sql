-- ==========================================================================
-- Spottr Analytics · 03 Retention
-- Question: Who keeps training, and what predicts it?
-- A lifter is "active at day N" if they trained within a week either side of day N after
-- signing up (day 30: 23–36, day 90: 83–96, day 180: 173–186). They only count toward day N
-- if they signed up long enough ago to get there; otherwise retention would be understated.
-- Techniques: CTEs, per-lifter feature table, conditional aggregation, UNION ALL breakdowns
-- ==========================================================================

WITH sample_users AS (
    SELECT id,
           COALESCE(experience, '(no level)')                                          AS experience,
           CASE WHEN compare_opt_in = 1 THEN 'Opted in' ELSE 'Not opted in' END       AS opt_in,
           DATE(created_at)                                                            AS signup_date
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
-- One row per lifter: first-week workouts, activity at day 30 / 90 / 180, and how long they've been around
per_lifter AS (
    SELECT u.id, u.experience, u.opt_in,
           DATE_FORMAT(u.signup_date, '%Y-%m')                                                     AS signup_month,
           COUNT(w.workout_date)                                                                   AS workouts,
           COALESCE(SUM(DATEDIFF(w.workout_date, u.signup_date) < 7), 0)                           AS week1_workouts,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 23 AND 36), 0)             AS active_d30,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 83 AND 96), 0)             AS active_d90,
           COALESCE(MAX(DATEDIFF(w.workout_date, u.signup_date) BETWEEN 173 AND 186), 0)           AS active_d180,
           DATEDIFF(p.last_day, u.signup_date)                                                     AS days_observed
    FROM sample_users u
    CROSS JOIN params p
    LEFT JOIN sample_workouts w ON w.user_id = u.id
    GROUP BY u.id, u.experience, u.opt_in, u.signup_date, p.last_day
),
labelled AS (
    SELECT per_lifter.*,
           CASE WHEN workouts = 0 THEN 'Never started'
                WHEN week1_workouts >= 3 THEN '3+'
                ELSE CAST(week1_workouts AS CHAR) END                                             AS week1_group
    FROM per_lifter
),
-- Retention for any grouping: share active at day N, among lifters eligible for day N
breakdowns AS (
    SELECT 'Sign-up month' AS breakdown, signup_month AS grp, labelled.* FROM labelled
    UNION ALL SELECT 'First-week workouts', week1_group, labelled.* FROM labelled WHERE workouts > 0
    UNION ALL SELECT 'Experience level',    experience,  labelled.* FROM labelled
    UNION ALL SELECT 'Comparison opt-in',   opt_in,      labelled.* FROM labelled
)
SELECT breakdown,
       grp,
       SUM(days_observed >= 96)                                                       AS lifters_eligible_d90,
       ROUND(100.0 * AVG(CASE WHEN days_observed >= 36  THEN active_d30  END), 0)     AS retention_d30_pct,
       ROUND(100.0 * AVG(CASE WHEN days_observed >= 96  THEN active_d90  END), 0)     AS retention_d90_pct,
       ROUND(100.0 * AVG(CASE WHEN days_observed >= 186 THEN active_d180 END), 0)     AS retention_d180_pct
FROM breakdowns
GROUP BY breakdown, grp
ORDER BY breakdown, grp;
-- An empty (NULL) retention value means nobody in that group has been around long enough yet.
