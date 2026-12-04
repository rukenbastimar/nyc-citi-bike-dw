/* SERVING LAYER */

-- Instructions: Replace 'seis-732-508001' with your project ID.
-- Run after acceptance checks.

-- STEP 1: Create the Serving dataset for analytical consumption.

CREATE SCHEMA IF NOT EXISTS
  `seis-732-508001.serving`;





-- STEP 2: Create the serving table for ridership analytics.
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
 




-- STEP 3: Create the logical views for ridership analytics.
-- The views below depend on the serving table created above,
-- but can be executed independently of one another once the physical
-- table is populated.

-- 3a: monthly and annual ridership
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



-- STEP 3b: seasonal ridership 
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



-- STEP 3c: daily and hourly ridership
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

  CASE day_of_week
    WHEN 'Monday' THEN 1
    WHEN 'Tuesday' THEN 2
    WHEN 'Wednesday' THEN 3
    WHEN 'Thursday' THEN 4
    WHEN 'Friday' THEN 5
    WHEN 'Saturday' THEN 6
    WHEN 'Sunday' THEN 7
END AS day_sort,

CASE day_of_week
    WHEN 'Monday' THEN 'M'
    WHEN 'Tuesday' THEN 'T'
    WHEN 'Wednesday' THEN 'W'
    WHEN 'Thursday' THEN 'TH'
    WHEN 'Friday' THEN 'F'
    WHEN 'Saturday' THEN 'SA'
    WHEN 'Sunday' THEN 'SU'
END AS day_short,

  is_weekend,
  hour,
  time_of_day,
  SUM(trip_count) AS total_trips
FROM
  `seis-732-508001.serving.serving_ridership`
GROUP BY ALL;



-- STEP 3d: weekday and weekend ridership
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
      CASE
        WHEN is_weekend = TRUE THEN 'Weekend'
        WHEN is_weekend = FALSE THEN 'Weekday'
      END AS day_type,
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



-- STEP 3e: average trip duration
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



-- STEP 3f: historical membership usage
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



-- STEP 3g: summarize data quality
-- Grain: One row representing the current state of the warehouse.
-- Quality flags do not necessarily indicate record exclusion.

CREATE OR REPLACE VIEW `seis-732-508001.serving.serving_data_quality_summary`
AS
WITH
  raw_summary AS (
    SELECT
      COUNT(*) AS raw_observation_count
    FROM
      `seis-732-508001.raw.raw_citibike_trips`
  ),
  duplicate_summary AS (
    SELECT
      COUNT(*) AS duplicate_key_count,
      COALESCE(SUM(record_count), 0) AS observations_with_duplicate_keys,
      COALESCE(SUM(record_count - 1), 0) AS redundant_duplicate_count
    FROM
      (
        SELECT
          bikeid,
          starttime,
          COUNT(*) AS record_count
        FROM
          `seis-732-508001.raw.raw_citibike_trips`
        WHERE
          bikeid IS NOT NULL
          AND starttime IS NOT NULL
        GROUP BY
          bikeid,
          starttime
        HAVING
          COUNT(*) > 1
      )
  ),
  curated_summary AS (
    SELECT
      COUNT(*) AS curated_trip_count,
      COUNTIF(tripduration > 86400) AS curated_over_24h_count,
      COUNTIF(tripduration IS NULL) AS missing_duration_count,
      COUNTIF(tripduration <= 0) AS nonpositive_duration_count,
      COUNTIF(tripduration BETWEEN 1 AND 86400)
        AS curated_duration_eligible_count
    FROM
      `seis-732-508001.curated.fact_trip`
  ),
  serving_summary AS (
    SELECT
      COUNT(*) AS serving_row_count,
      SUM(trip_count) AS serving_trip_count,
      SUM(duration_count) AS serving_duration_eligible_count,
      SUM(over_24h_count) AS serving_over_24h_count
    FROM
      `seis-732-508001.serving.serving_ridership`
  )
SELECT
  -- Raw observations
  r.raw_observation_count,

  -- Duplicate observations
  d.duplicate_key_count,
  d.observations_with_duplicate_keys,
  d.redundant_duplicate_count,

  -- Curated population
  c.curated_trip_count,
  r.raw_observation_count - c.curated_trip_count
    AS raw_curated_count_difference,

  -- Duration quality
  c.curated_over_24h_count,
  c.missing_duration_count,
  c.nonpositive_duration_count,
  c.curated_duration_eligible_count,

  -- Serving population
  s.serving_row_count,
  s.serving_trip_count,
  s.serving_duration_eligible_count,
  s.serving_over_24h_count,
  s.serving_trip_count - s.serving_duration_eligible_count
    AS serving_duration_ineligible_count,

  -- Record retention
  SAFE_DIVIDE(
    c.curated_trip_count,
    r.raw_observation_count)
    * 100 AS curated_retention_pct,

  -- Aggregation efficiency
  (
    1 - SAFE_DIVIDE(
      s.serving_row_count,
      c.curated_trip_count))
    * 100 AS serving_row_reduction_pct,

  -- Cross-layer reconciliation
  s.serving_trip_count - c.curated_trip_count
    AS trip_count_difference,
  s.serving_duration_eligible_count
    - c.curated_duration_eligible_count
    AS duration_eligible_count_difference,
  s.serving_over_24h_count - c.curated_over_24h_count
    AS over_24h_count_difference,
  CASE
    WHEN
      s.serving_trip_count = c.curated_trip_count
      AND s.serving_duration_eligible_count
        = c.curated_duration_eligible_count
      AND s.serving_over_24h_count = c.curated_over_24h_count
      THEN 'PASS'
    ELSE 'FAIL'
    END AS reconciliation_status
FROM
  raw_summary AS r
CROSS JOIN
  duplicate_summary AS d
CROSS JOIN
  curated_summary AS c
CROSS JOIN
  serving_summary AS s;





-- STEP 4: Check one number: average trip duration for subscribers 
-- during 8 am on weekdays (across all years)

-- STEP4a: Serving query

SELECT duration_eligible_trips,
  avg_trip_duration_minutes
FROM seis-732-508001.serving.serving_trip_duration
WHERE
  membership_type = 'Subscriber'
  AND hour = 8
  AND day_type = 'Weekday';

/* results: 
duration_eligible_trips: 3,763,738
avg_trip_duration_minutes: 12.679369167035537 
~ 12.68 minutes */



-- STEP 4b: Curated query 

SELECT COUNT(*) AS duration_eligible_trips,
  AVG(f.tripduration) / 60 AS expected_avg_trip_duration_minutes
FROM seis-732-508001.curated.fact_trip f
JOIN seis-732-508001.curated.dim_date d
  ON f.start_date_key = d.date_key
JOIN seis-732-508001.curated.dim_time t
  ON f.start_time_key = t.time_key
JOIN seis-732-508001.curated.dim_membership m
  ON f.membership_key = m.membership_key
WHERE
  m.membership_type = 'Subscriber'
  AND t.hour = 8
  AND d.is_weekend = FALSE
  -- added following condition since Serving duration measure excludes durations longer than a day
  AND f.tripduration BETWEEN 1 AND 86400;

/* results: 
duration_eligible_trips: 3,763,738
avg_trip_duration_minutes: 12.67936916703554
~ 12.68 minutes

There is a negligible difference between the two measures that
is attributed to the different ways they are calculated.
*/



-- STEP 4c: Raw query

SELECT
  COUNT(*) AS duration_eligible_observations,
  AVG(tripduration) / 60 AS raw_avg_trip_duration_minutes
FROM
  `seis-732-508001.raw.raw_citibike_trips`
WHERE
  usertype = 'Subscriber'
  AND EXTRACT(HOUR FROM starttime) = 8
  AND EXTRACT(DAYOFWEEK FROM starttime) BETWEEN 2 AND 6
  AND tripduration BETWEEN 1 AND 86400;

/* results: 
duration_eligible_observations: 3,763,738
avg_trip_duration_minutes: 12.679369167035544
~ 12.68 minutes */





-- STEP 5: Change one number and trace it

-- STEP 5a: Create a snapshot of the original Serving output for
-- reproducibility and changed-input rerun test.

CREATE SNAPSHOT TABLE
  `seis-732-508001.serving.serving_ridership_baseline`
CLONE
  `seis-732-508001.serving.serving_ridership`;



  -- STEP 5b: Create a writable clone of the input table
  -- The original Raw table remains unchanged

CREATE TABLE
  `seis-732-508001.raw.raw_citibike_trips_test`
CLONE
  `seis-732-508001.raw.raw_citibike_trips`;



  -- STEP 5c: Select a random row from the test table

  SELECT * 
  FROM `seis-732-508001.raw.raw_citibike_trips_test`
  ORDER BY RAND() 
  LIMIT 1;

  -- The row selected:

  /*
tripduration: 796
starttime: 2017-09-05T11:11:51
stoptime: 2017-09-05T11:25:08
start_station_id: 368
start_station_name: Carmine St & 6 Ave
start_station_latitude: 40.73038599
start_station_longitude: -74.00214988
end_station_id: 491
end_station_name: E 24 St & Park Ave S
end_station_latitude: 40.74096374
end_station_longitude: -73.98602213
bikeid: 25516
usertype: Subscriber
birth_year: 1983
gender: female
customer_plan: [empty string]
*/



-- STEP 5d: Update the test table with the changed value for the selected test row

UPDATE `seis-732-508001.raw.raw_citibike_trips_test`
SET starttime = '2017-01-05T11:11:51' -- should update the season from fall to winter
WHERE bikeid = 25516 AND
starttime = '2017-09-05T11:11:51' AND
-- at this point, the bikeid and starttime should be a unique identifier, 
-- but I added one additional condition to ensure that only this record is updated.
tripduration = 796;

-- Result from BigQuery: This statement modified 1 row in raw_citibike_trips_test



-- STEP 5e: Run the pipeline again, replacing the original table with the test table.
-- To do so, go to 03_curate.sql run Step 2 through Step 4 (end of file).
-- REPLACE FROM `[YOUR_PROJECT_ID].raw.raw_citibike_trips` with
-- FROM `[YOUR_PROJECT_ID].raw.raw_citibike_trips_test`.
-- Keep everything else unchanged.

-- Once all curation jobs are successful, you may proceed with the serving queries. 
-- To rebuild the Serving layer, run 05_serving.sql (this file) Steps 1 and 2.
-- Then, it is sufficient to create only the serving_seasonal_ridership view (3b) for testing.



-- STEP 5f: Compare the Serving outputs

WITH
  original AS (
    SELECT
      year,
      season,
      SUM(trip_count) AS total_trips
    FROM
      `seis-732-508001.serving.serving_ridership_baseline`
    WHERE year = 2017
    GROUP BY year, season
  ),
  modified AS (
    SELECT
      year,
      season,
      total_trips
    FROM
      `seis-732-508001.serving.serving_seasonal_ridership`
    WHERE year = 2017
  )
SELECT
  o.year,
  o.season,
  o.total_trips AS before_update,
  m.total_trips AS after_update,
  m.total_trips - o.total_trips AS difference
FROM original AS o
JOIN modified AS m
  ON
    o.year = m.year
    AND o.season = m.season
ORDER BY
  CASE o.season
    WHEN 'Winter' THEN 1
    WHEN 'Spring' THEN 2
    WHEN 'Summer' THEN 3
    WHEN 'Fall' THEN 4
    END;

/* results:
year	season	before_update	after_update	difference
2017	Winter	889967         	889968	            1
2017	Spring	2838672     	2838672	            0
2017	Summer	5283691	        5283691	            0
2017	Fall	5106339	        5106338	            -1

The results show the impact of the update on seasonal ridership data.
As expected, the update has affected the winter season data, 
increasing the total trips by 1, and decreasing the fall season data by 1.
*/



-- STEP 5g: Inspect the modified Curated record

SELECT
  trip_key,
  bikeid,
  starttime,
  stoptime,
  tripduration,
  calculated_duration_seconds,
  duration_difference_seconds,
  duration_review_flag,
  chronology_review_flag,
  long_duration_review_flag
FROM
  `seis-732-508001.curated.curated_citibike_trips`
WHERE
  bikeid = 25516
  AND tripduration = 796
  AND starttime IN (
    '2017-01-05T11:11:51',
    '2017-09-05T11:11:51');

/* results:

trip_key: 41312640	
bikeid: 25516
starttime: 2017-01-05T11:11:51
stoptime: 2017-09-05T11:25:08
tripduration: 796
calculated_duration_seconds: 20995997.0
duration_difference_seconds: -20995201.0
duration_review_flag: true
chronology_review_flag: false
long_duration_review_flag: false

The results show that starttime was successfully updated for the selected 
record and that the record has been flagged for duration, since
the calculated duration is significantly different from the reported
trip duration as a result of changing the month from September to January
of the same year (seen above in calculated_duration_seconds). 
The long_duration_review_flag is false because the calculation
is based on the tripduration column, which has not been updated.

One additional consideration: since changing starttime can change the record's
position in the dataset (trip_key is generated based on the order of bikeid and starttime),
the modified record and potentially several others may have a different
trip_key than the original. 

Although regenerating trip_key values poses no practical risk within
the scope of this project, future implementations could improve key stability
by using persistent surrogate keys.
*/



-- STEP 5h: Restore the original value in the Raw test table
-- Update starttime from January back to September

UPDATE `seis-732-508001.raw.raw_citibike_trips_test`
SET starttime = '2017-09-05T11:11:51'
WHERE bikeid = 25516
  AND starttime = '2017-01-05T11:11:51'
  AND tripduration = 796;

-- BigQuery result: This statement modified 1 row in raw_citibike_trips_test.



-- 5i: Rerun the downstream pipeline
-- Keep the curated SQL pointed at the Raw test table for now

-- Rerun 03_curate.sql Steps
-- Run Steps 2-4 in 03_curate.sql
--      REPLACE FROM `[YOUR_PROJECT_ID].raw.raw_citibike_trips` with
--      FROM `[YOUR_PROJECT_ID].raw.raw_citibike_trips_test` (same as initial rerun above)
-- Keep everything else unchanged.

-- Next, run 05_serving.sql (this file) Steps 1 and 2.
-- Then, it is sufficient to create only the serving_seasonal_ridership view (3b) for testing.

-- Next, run query 5g again, this time to check the restored data.

/* results:

trip_key:	41313729
bikeid:	25516
starttime:	2017-09-05T11:11:51
stoptime:	2017-09-05T11:25:08
tripduration:	796
calculated_duration_seconds:	797.0
duration_difference_seconds:	-1.0
duration_review_flag:	false
chronology_review_flag:	false
long_duration_review_flag:	false

As expected, the 'new' trip_key is different from the modified value, 
indicating that the change in starttime has affected the record's position
in the dataset.

More relevantly, the restored data shows that the duration_review_flag is now false, 
indicating that the calculated duration is consistent with the reported trip duration.
The starttime has also been restored to its original value.
*/


-- STEP 5j: Compare restored Serving to original Serving output
-- Verify that all rows and values have been restored.

WITH
  original_only AS (
    SELECT *
    FROM `seis-732-508001.serving.serving_ridership_baseline`
    EXCEPT DISTINCT
    SELECT *
    FROM `seis-732-508001.serving.serving_ridership`
  ),
  restored_only AS (
    SELECT *
    FROM `seis-732-508001.serving.serving_ridership`
    EXCEPT DISTINCT
    SELECT *
    FROM `seis-732-508001.serving.serving_ridership_baseline`
  )
SELECT
  (SELECT COUNT(*) FROM `seis-732-508001.serving.serving_ridership_baseline`)
    AS original_row_count,
  (SELECT COUNT(*) FROM `seis-732-508001.serving.serving_ridership`)
    AS restored_row_count,
  (SELECT COUNT(*) FROM original_only)
    AS original_only_rows,
  (SELECT COUNT(*) FROM restored_only)
    AS restored_only_rows;

/* results:
original_row_count:	75101
restored_row_count:	75101
original_only_rows:	0
restored_only_rows:	0

The original and restored Serving tables have the same row count
and no differences were identified in either direction.

Given the unique grain of the Serving table, the results confirm
that restoring the original input and rerunning the downstream
pipeline restored the original Serving output.



-- STEP 5k: Final housekeeping

-- After testing is complete, ensure that 03_curate.sql references
-- the original Raw table rather than the Raw test table.
-- The table reference change is temporary and is only needed
-- for the changed-input rerun test.