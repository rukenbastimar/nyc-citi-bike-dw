/* SERVING LAYER */

-- Instructions: Replace 'seis-732-508001' with your project ID.
-- Run after acceptance checks.

-- Create the Serving dataset for analytical consumption.

CREATE SCHEMA IF NOT EXISTS
  `seis-732-508001.serving`;

-- Create the serving table for ridership analytics.
-- Grain: One row per calendar date, hour of day, and membership
-- type combination for which at least one eligible trip was recorded.
-- All temporal attributes are based on the trip start timestamp.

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

  -- Additive measures
  COUNT(*) AS trip_count,
  SUM(f.tripduration) AS total_trip_duration_seconds,
  COUNT(f.tripduration) AS duration_count 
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
 

