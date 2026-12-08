-- ==========================================================================
-- Spottr Analytics · 04 Equipment + timing
-- Question: When is the gym busiest, and what equipment is the bottleneck?
-- A "swap" is an exercise the lifter replaced with the Alternative button: its
-- planned_exercise_id holds what the program planned; exercise_id is what they did.
-- Techniques: pivoting with conditional aggregation, RANK(), share of total with SUM() OVER ()
-- ==========================================================================


-- 4a. Workouts by hour and weekday (a heatmap as a pivot table)
SELECT HOUR(w.started_at)                       AS hour_of_day,
       SUM(WEEKDAY(w.started_at) = 0)            AS mon,
       SUM(WEEKDAY(w.started_at) = 1)            AS tue,
       SUM(WEEKDAY(w.started_at) = 2)            AS wed,
       SUM(WEEKDAY(w.started_at) = 3)            AS thu,
       SUM(WEEKDAY(w.started_at) = 4)            AS fri,
       SUM(WEEKDAY(w.started_at) = 5)            AS sat,
       SUM(WEEKDAY(w.started_at) = 6)            AS sun,
       COUNT(*)                                  AS total
FROM workouts w
JOIN users u ON u.id = w.user_id
WHERE u.email LIKE '%@sample.spottr.app' AND w.status = 'completed'
GROUP BY HOUR(w.started_at)
ORDER BY hour_of_day;


-- 4b. Swap rate (%) by hour and weekday: the same pivot, for equipment swaps
SELECT HOUR(w.started_at) AS hour_of_day,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 0 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 0), 0), 1) AS mon,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 1 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 1), 0), 1) AS tue,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 2 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 2), 0), 1) AS wed,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 3 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 3), 0), 1) AS thu,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 4 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 4), 0), 1) AS fri,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 5 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 5), 0), 1) AS sat,
       ROUND(100.0 * SUM(CASE WHEN WEEKDAY(w.started_at) = 6 THEN we.planned_exercise_id IS NOT NULL END)
                   / NULLIF(SUM(WEEKDAY(w.started_at) = 6), 0), 1) AS sun
FROM workout_exercises we
JOIN workouts w ON w.id = we.workout_id
JOIN users u ON u.id = w.user_id
WHERE u.email LIKE '%@sample.spottr.app' AND w.status = 'completed'
GROUP BY HOUR(w.started_at)
ORDER BY hour_of_day;


-- 4c. Swap rate by month: when does crowding peak?
SELECT DATE_FORMAT(w.started_at, '%Y-%m')                                        AS month,
       COUNT(*)                                                                   AS exercises,
       SUM(we.planned_exercise_id IS NOT NULL)                                    AS swaps,
       ROUND(100.0 * SUM(we.planned_exercise_id IS NOT NULL) / COUNT(*), 1)       AS swap_rate_pct
FROM workout_exercises we
JOIN workouts w ON w.id = we.workout_id
JOIN users u ON u.id = w.user_id
WHERE u.email LIKE '%@sample.spottr.app' AND w.status = 'completed'
GROUP BY DATE_FORMAT(w.started_at, '%Y-%m')
ORDER BY month;


-- 4d. The bottlenecks: most-swapped planned exercises, ranked, with their share of all swaps
WITH swaps AS (
    SELECT planned.name AS planned_exercise, COUNT(*) AS swaps
    FROM workout_exercises we
    JOIN workouts w        ON w.id = we.workout_id
    JOIN users u           ON u.id = w.user_id
    JOIN exercises planned ON planned.id = we.planned_exercise_id
    WHERE u.email LIKE '%@sample.spottr.app' AND w.status = 'completed'
    GROUP BY planned.name
),
ranked AS (
    SELECT planned_exercise,
           swaps,
           RANK() OVER (ORDER BY swaps DESC)                          AS swap_rank,
           ROUND(100.0 * swaps / SUM(swaps) OVER (), 1)               AS share_of_swaps_pct
    FROM swaps
)
SELECT swap_rank, planned_exercise, swaps, share_of_swaps_pct
FROM ranked
WHERE swap_rank <= 10
ORDER BY swap_rank;


-- 4e. What lifters switch to: equipment of the exercise they actually did
SELECT done.equipment                                                AS switched_to,
       COUNT(*)                                                      AS swaps,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)            AS share_pct
FROM workout_exercises we
JOIN workouts w     ON w.id = we.workout_id
JOIN users u        ON u.id = w.user_id
JOIN exercises done ON done.id = we.exercise_id
WHERE u.email LIKE '%@sample.spottr.app' AND w.status = 'completed'
  AND we.planned_exercise_id IS NOT NULL
GROUP BY done.equipment
ORDER BY swaps DESC;
