/* SERVING LAYER */

-- Instructions: Replace 'seis-732-508001' with your project ID.
-- Run after acceptance checks.

-- 1. Create the Serving dataset for analytical consumption.

CREATE SCHEMA IF NOT EXISTS
  `seis-732-508001.serving`;

-- 2. Create the serving table for ridership analytics.
-- Grain: One row per calendar date, hour of day, and membership
-- type combination for which at least one eligible trip was recorded.
-- All temporal attributes are based on the trip start timestamp.
-- All eligible Curated trips contribute to ridership measures.
-- Duration-based measures are restricted to trips with positive,
-- populated durations not exceeding 24 hours.

CREATE OR REPLACE TABLE `seis-732-508001.serving.serving_ridership`
AS
SELECT
  -- Calendar attributes
  d.full_date,
  d.year,
  d.month,
  d.month_name,
  d.season,
  d.day_of_week,
  d.is_weekend,

  -- Time attributes
  t.hour,
  t.time_of_day,

  -- Membership attributes
  m.membership_type,

  -- Ridership measure
  COUNT(*) AS trip_count,

  -- Duration-based measures
SUM(
    CASE
      WHEN f.tripduration BETWEEN 1 AND 86400
      THEN f.tripduration
      ELSE 0
    END
  ) AS total_trip_duration_seconds,

  COUNTIF(
    f.tripduration BETWEEN 1 AND 86400
  ) AS duration_count,

  -- Data quality measure
  COUNTIF(
    f.tripduration > 86400
  ) AS over_24h_count

  -- for this historical dataset with zero null trip duration values, duration_count is redundant, 
  -- but it is included here to make this table resilient to future data deliveries.

FROM
  `seis-732-508001.curated.fact_trip` AS f
LEFT JOIN
  `seis-732-508001.curated.dim_date` AS d
  ON f.start_date_key = d.date_key
LEFT JOIN
  `seis-732-508001.curated.dim_time` AS t
  ON f.start_time_key = t.time_key
LEFT JOIN
  `seis-732-508001.curated.dim_membership` AS m
  ON f.membership_key = m.membership_key
GROUP BY ALL;
 
-- 3. Create the logical views for ridership analytics.
-- The views below depend on the serving table created above,
-- but can be executed independently of one another once the physical
-- table is populated.

-- monthly and annual ridership
-- Grain: One row per calendar year and month.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_monthly_ridership`
AS
SELECT
  year,
  month,
  month_name,
  DATE(year, month, 1) AS month_start_date,
  SUM(trip_count) AS total_trips
FROM
  `seis-732-508001.serving.serving_ridership`
GROUP BY
  year,
  month,
  month_name;

-- seasonal ridership 
-- Grain: One row per calendar year and season.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_seasonal_ridership`
AS
SELECT
  year,
  season,
  SUM(trip_count) AS total_trips
FROM
  `seis-732-508001.serving.serving_ridership`
GROUP BY
  year,
  season;

-- daily and hourly ridership
-- Grain: One row per calendar date and hour of day.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_daily_hourly_ridership`
AS
SELECT
  full_date,
  year,
  month,
  month_name,
  season,
  day_of_week,
  is_weekend,
  hour,
  time_of_day,
  SUM(trip_count) AS total_trips
FROM
  `seis-732-508001.serving.serving_ridership`
GROUP BY ALL;

-- weekday and weekend ridership
-- Grain: One row per calendar year, month, day type, and hour.
-- Average daily trips account for differences in the number
-- of observed weekdays and weekend days.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_weekday_weekend_ridership`
AS
WITH
  daily_coverage AS (
    SELECT
      year,
      month,
      is_weekend,
      COUNT(DISTINCT full_date) AS observed_days
    FROM
      `seis-732-508001.serving.serving_ridership`
    GROUP BY
      year,
      month,
      is_weekend
  ),
  hourly_ridership AS (
    SELECT
      year,
      month,
      is_weekend,
      hour,
      SUM(trip_count) AS total_trips
    FROM
      `seis-732-508001.serving.serving_ridership`
    GROUP BY
      year,
      month,
      is_weekend,
      hour
  )
SELECT
  h.year,
  h.month,
  DATE(h.year, h.month, 1) AS month_start_date,
  h.is_weekend,
  CASE
    WHEN h.is_weekend = TRUE THEN 'Weekend'
    WHEN h.is_weekend = FALSE THEN 'Weekday'
    ELSE 'Unknown'
    END AS day_type,
  h.hour,
  h.total_trips,
  d.observed_days,
  SAFE_DIVIDE(
    h.total_trips, d.observed_days) AS avg_daily_trips
FROM
  hourly_ridership AS h
JOIN
  daily_coverage AS d
  ON
    h.year = d.year
    AND h.month = d.month
    AND h.is_weekend IS NOT DISTINCT FROM d.is_weekend;

-- average trip duration
-- Grain: One row per membership type, hour of day, and day type.
-- Average duration is calculated from additive measures
-- to avoid averaging previously aggregated averages.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_trip_duration`
AS
SELECT
  membership_type,
  hour,
  time_of_day,
  is_weekend,
  CASE
    WHEN is_weekend = TRUE THEN 'Weekend'
    WHEN is_weekend = FALSE THEN 'Weekday'
    ELSE 'Unknown'
    END AS day_type,

  -- Trip counts 
  SUM(trip_count) AS total_trips,
  SUM(duration_count) AS duration_eligible_trips,
  SUM(over_24h_count) AS trips_over_24h,

  SUM(trip_count) - SUM(duration_count)
    AS duration_ineligible_trips,

  -- Duration measures
  SUM(total_trip_duration_seconds) 
    AS total_trip_duration_seconds,
    
  SAFE_DIVIDE(
    SUM(total_trip_duration_seconds),
    SUM(duration_count))
    / 60 AS avg_trip_duration_minutes,

  SAFE_DIVIDE(
    SUM(duration_count),
    SUM(trip_count)
  ) AS duration_eligibility_rate

FROM
  `seis-732-508001.serving.serving_ridership`
GROUP BY ALL;

-- historical membership usage
-- Grain: One row per calendar year, month, and membership type.
-- Membership trip share represents the proportion of monthly
-- trips attributed to each membership category.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_membership_trends`
AS
WITH
  monthly_membership AS (
    SELECT
      year,
      month,
      month_name,
      membership_type,
      SUM(trip_count) AS total_trips
    FROM
      `seis-732-508001.serving.serving_ridership`
    GROUP BY ALL
  )
SELECT
  year,
  month,
  month_name,
  DATE(year, month, 1) AS month_start_date,
  membership_type,
  total_trips,
  SUM(total_trips)
    OVER (
      PARTITION BY year, month
    ) AS monthly_total_trips,
  SAFE_DIVIDE(
    total_trips,
    SUM(total_trips)
      OVER (
        PARTITION BY year, month
      )) AS membership_trip_share
FROM
  monthly_membership;

-- 4. Check one number: average trip duration
