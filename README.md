# Spottr Analytics: retention, engagement and equipment demand

**An analysis of a year of usage data from [Spottr](#), a strength-training web app I led the development of, done twice: in SQL against the app's database, and in Power BI.** It answers four product questions: where new users drop off, what predicts who keeps training, when the gym gets crowded, and which equipment is the bottleneck.

![Executive Overview](images/Overview.png)
![Acquisition and Funnel](images/AcquisitionFunnel.png)
![Retention](images/Retention.png)
![Equipment and Timing](images/EquipmentTraining.png)

**Tools:** SQL (MariaDB / MySQL: CTEs, window functions) · Excel (raw data) · Power Query (M) · data modelling · DAX · Power BI Desktop

---

## The questions

| # | Question | SQL | Report page |
|---|---|---|---|
| 1 | How is the app doing, and what should we act on first? | `sql/01_overview_kpis.sql` | Executive Overview |
| 2 | Where do new users drop off before they become regular lifters? | `sql/02_acquisition_funnel.sql` | Acquisition + Funnel |
| 3 | Who keeps training, and what predicts it? | `sql/03_retention.sql` | Retention |
| 4 | When is the gym busiest, and what equipment is the bottleneck? | `sql/04_equipment_timing.sql` | Equipment + Timing |

## The data

**Source:** `data/spottr_simulated_data.xlsx`, a raw export in the shape of the Spottr app's database: one sheet per table, linked by ids, weights in kg, full timestamps.

| Table | Rows | One row is |
|---|---|---|
| lifters | 501 | An account: experience level, onboarding answers, unit, comparison opt-in, sign-up time |
| exercises | 65 | An exercise: equipment, alternative group and ratio |
| workouts | 19,140 | A finished workout: program, day, start and finish time |
| workoutExercises | 87,419 | An exercise within a workout; `planned_exercise_id` is filled when the lifter swapped it for an alternative |
| sets | 301,243 | A set: weight, reps, effort (RPE), ticked or not |

The data covers **Dec 2025 – Nov 2026**. It's **simulated**: generated to follow common gym and fitness-app patterns, with the assumptions documented on the workbook's Guide sheet. It isn't real user data.

**Data quality notes:** quirks in the raw data, and how I handled each.

| What | Why | Handling |
|---|---|---|
| 28 lifters with no `experience`, `intensity`, `start_choice` or `onboarded_at` | They never finished onboarding | Kept as their own group; shown as "(Blank)" on level charts and as "Skipped onboarding" |
| Lifters with no workouts | Signed up and never trained | Separated as "Never started" so they don't distort retention |
| `planned_exercise_id` blank on 81,523 of 87,419 rows | Blank = not swapped | Used to flag swaps |
| `weight_kg` blank on 4,329 sets | Bodyweight exercises | Left blank; not used in this report |
| Timestamps include time of day | Raw app data | Split into date, weekday and hour |

---

## SQL analysis

The same four questions, answered directly against the Spottr app's MariaDB database (the `users`, `workouts`, `workout_exercises` and `exercises` tables), after the app's sample data is loaded. Only the simulated lifters are analysed (emails ending `@sample.spottr.app`), and "today" is taken as the day after the last workout, so the queries work whenever the data was loaded.

| File | Answers | Techniques |
|---|---|---|
| `01_overview_kpis.sql` | Sign-ups, active lifters (last 30 days), workouts, 90-day retention, swap rate | CTEs, scalar subqueries, conditional averages |
| `02_acquisition_funnel.sql` | Sign-ups by month with month-over-month change and running total; the 5-step funnel; who never starts, by level and onboarding | `LAG()`, running `SUM() OVER`, `UNION ALL`, `NOT EXISTS` |
| `03_retention.sql` | 30 / 90 / 180-day retention by sign-up month, first-week workouts, experience level and opt-in, from one per-lifter table | Per-lifter feature table, eligibility logic, `UNION ALL` breakdowns |
| `04_equipment_timing.sql` | Workouts and swap rate by hour × weekday (pivoted), swap rate by month, top 10 swapped exercises, equipment switched to | Conditional-aggregation pivots, `RANK()`, share of total with `SUM() OVER ()` |

**The SQL and Power BI results match** (e.g. 501 sign-ups, 50% 90-day retention, funnel 374 → 188, 71% vs 38% by first-week workouts, Monday 5 pm as the peak). Building the same metrics two ways was a check on both.

**To run:** load the Spottr sample data (`database/sample-lifters.sql` in the app repo), then run each file in MySQL Workbench or DBeaver. Window functions and CTEs need MariaDB 10.2+ or MySQL 8+.

## 1. Data preparation (Power Query)

**lifters**
- `signed_up_at` → type **Date** (the sign-up day is all the analysis needs, and it has to match the Date table).
- **SignupMonth** = `Date.StartOfMonth([signed_up_at])`, for monthly sign-ups and the retention cohorts.
- **Onboarded** = `[onboarded_at] <> null`.
- **OnboardingStatus** = `if [onboarded_at] <> null then "Finished onboarding" else "Skipped onboarding"`.
- **OptIn** = `if [compare_opt_in] = 1 then "Opted in" else "Not opted in"`, a readable label instead of 0/1.

**workouts**
- **WorkoutDate** = `DateTime.Date([started_at])`, to link to the Date table.
- **Weekday** = `Date.DayOfWeekName([WorkoutDate])`, sorted by **WeekdayNum** = `Date.DayOfWeek([WorkoutDate], Day.Monday)`.
- **Hour** = `Time.Hour([started_at])`, and **HourLabel** (`5:00` … `22:00`) for display, sorted by Hour.
- **DaysSinceSignup:** merged with lifters on `user_id` to bring in `signed_up_at`, then `Duration.Days([WorkoutDate] - [signed_up_at])`. It's the basis of every retention measure.

**workoutExercises**
- `planned_exercise_id` → type **Whole Number**, so it can link to the exercise list.
- **Swapped** = `[planned_exercise_id] <> null`.

**PlannedExercises:** a reference copy of `exercises`, so each workout exercise can link both to what was **done** and to what was **planned**.

Every custom column was given an explicit type. Untyped columns load as text and break comparisons later.

## 2. Data model

```
lifters ──< workouts ──< workoutExercises ──< sets
Date ──< workouts            exercises ──< workoutExercises (exercise_id)
                     PlannedExercises ──< workoutExercises (planned_exercise_id)
```

- **Relationships:** all one-to-many and single-direction.
- **Date table:** `CALENDAR(Dec 1 2025, Nov 30 2026)` with Month / MonthNum columns, marked as the date table and linked to `WorkoutDate`.
- **Sign-ups per month:** shown against the same Date table with `TREATAS`. A second relationship from Date to lifters would have created two filter paths to workouts.
- **Funnel Stages:** a small helper table (`DATATABLE`) that drives the funnel visual.

## 3. Calculations (DAX)

**Retention: the core logic.** A lifter is **active at day 90** if they trained between day 83 and day 96 after signing up. They're only **eligible** for day 90 if they signed up at least 97 days before the data ends; otherwise they couldn't have got there yet, and counting them would understate retention. Days 30 and 180 work the same way.

```DAX
Active D90   = CALCULATE(COUNTROWS(workouts), workouts[DaysSinceSignup] >= 83, workouts[DaysSinceSignup] < 97) > 0
Eligible D90 = CONVERT(DATE(2026,11,30) - lifters[signed_up_at], DOUBLE) >= 97

Retention D90 % =
DIVIDE(
    CALCULATE(COUNTROWS(lifters), lifters[Active D90] = TRUE(), lifters[Eligible D90] = TRUE()),
    CALCULATE(COUNTROWS(lifters), lifters[Eligible D90] = TRUE()))
```

**First-week workouts**: how many times a lifter trained in their first 7 days. Lifters who never logged a workout get their own group, so they don't drag down the slow starters:
```DAX
Week1 Workouts = CALCULATE(COUNTROWS(workouts), workouts[DaysSinceSignup] < 7)
```

**Other measures**

| Measure | Meaning |
|---|---|
| Sign-ups / Sign-ups by Date | Accounts created (overall / per date via `TREATAS`) |
| Workout Count, Active Lifters, Active Last 30 Days | Activity |
| Never Logged % | Share of sign-ups who never logged a workout |
| Retention D30 / D90 / D180 % | As above |
| Swaps, Swap Rate | Exercises swapped for an alternative, and their share of all exercises |
| Funnel Count | Lifters at each funnel stage (`SWITCH` over Funnel Stages) |

All measures live in a `_Measures` table.

## 4. The report

**Executive Overview:** KPI cards (sign-ups, active lifters in the last 30 days, workouts, swap rate, 90-day retention); new sign-ups and active lifters by month; 90-day retention by first-week workouts; swap rate by hour of day; the top three recommendations.

**Acquisition + Funnel:** funnel from sign-up to day-90 activity (eligible lifters only); new sign-ups by month; never-logged-a-workout rate by experience level and by onboarding.

**Retention:** a cohort matrix of 30 / 90 / 180-day retention by sign-up month (colour-scaled); 90-day retention by experience level; retention by first-week workouts; 90-day retention by comparison opt-in.

**Equipment + Timing:** a heatmap of workouts by hour and weekday; a heatmap of swap rate by hour and weekday; swap rate by month; the most-swapped planned exercises; the equipment chosen when swapping.

---

## Findings → recommendations

| Finding | Recommendation |
|---|---|
| Lifters with **3+ workouts in week 1** are still training at day 90 **71%** of the time, vs **38%** for 0–1 workouts, and the gap holds at day 180 | **Win week 1:** set a goal of 3 workouts in the first 7 days, with pre-scheduled sessions and reminders |
| **57%** of people who skip onboarding never log a workout, vs **12%** who finish it | **Don't let onboarding be skipped:** keep it short and re-prompt on the next login |
| Swap rate peaks on **Monday evenings (16–17%)** and in **January (14%)**, vs 6.7% overall; **bench press** is the most-swapped exercise, and people mostly switch to **machines** | **Plan for peak hours:** suggest alternatives before Monday-evening and January workouts, or add equipment where demand is highest |
| The biggest funnel drop is between **day 30 and day 90** (273 → 188 lifters) | Focus re-engagement on months 2–3, not only on sign-up |
| January brings the most sign-ups (**85**), but its cohort fades fastest by day 180 (**25%**) | Run a re-engagement campaign for January sign-ups in weeks 3–8 |

## Limitations

- **Simulated data:** the patterns are realistic by design, not observed. The method is what transfers to real data.
- **Correlation, not causation:** for example, motivated people may both train more in week 1 *and* stay longer. The week-1 goal should be tested with an A/B experiment before rollout.
- **Small groups:** some monthly cohorts have fewer than 40 lifters, so single months move a lot.
- **Missing context:** no demographics, no in-app events (page views, notifications), one year only.

## Files

```
sql/       01_overview_kpis.sql · 02_acquisition_funnel.sql · 03_retention.sql · 04_equipment_timing.sql
data/      spottr_simulated_data.xlsx (raw data + Guide sheet)
powerbi/   SpottrAnalytics.pbix
images/    report page screenshots
```

**To open:** download the repo, open `powerbi/SpottrAnalytics.pbix` in Power BI Desktop (free, Windows). If it can't find the data, go to **Transform data → Data source settings → Change source** and point it at `data/spottr_simulated_data.xlsx`.
