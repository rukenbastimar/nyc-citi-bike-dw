/*
Profiles Raw data to inform curation rules and identify data-quality issues.
Resolves duplicate trip identifiers (bikeid + starttime) and assigns sequential integer trip keys.
Applies data-quality flags while retaining all distinct trip observations.
Creates Date, Time, and Membership dimension tables and the trip fact view to support trip-volume and trip-duration analysis.
*/

-- Instructions: For the reproducible curation SQL, go to Step 2 and run through the end. 
-- Replace 'seis-732-508001' with your project ID. 
-- Run after ingestion.





-- Step 1: Profiling

/* Trip deduplication */

WITH duplicate_keys AS (
    SELECT bikeid, starttime
    FROM `seis-732-508001.raw.raw_citibike_trips`
    GROUP BY bikeid, starttime
    HAVING COUNT(*) > 1
)
SELECT r.*
FROM `seis-732-508001.raw.raw_citibike_trips` AS r
INNER JOIN duplicate_keys AS d
    ON r.bikeid = d.bikeid
    AND r.starttime = d.starttime
ORDER BY r.bikeid, r.starttime;

/* results showed a total of 24 records (12 pairs) that
mostly differed very slightly in duration. As a deterministic
rule, curation will retain records with the longest trip duration. */

/* Timestamp validation */

SELECT
  COUNT(*) AS total_rows,
  COUNTIF(starttime IS NULL) AS missing_starttime,
  COUNTIF(stoptime IS NULL) AS missing_stoptime,
  COUNTIF(stoptime < starttime) AS stop_before_start,
  COUNTIF(stoptime = starttime) AS stop_equals_start,
  COUNTIF(stoptime > starttime) AS valid_sequence
FROM `seis-732-508001.raw.raw_citibike_trips`;

/* results showed a total of 53,108,721 rows, 0 missing starttime or stoptime,
119 record having an earlier stoptime than starttime,
0 records where stop and starttimes were equal, which left
53,108,602 with a valid sequence of events. */

-- additional profiling

SELECT
  COUNT(*) AS total_rows,
  MIN(tripduration) AS min_duration_seconds,
  MAX(tripduration) AS max_duration_seconds,
  ROUND(AVG(tripduration), 1) AS avg_duration_seconds,
  APPROX_QUANTILES(tripduration, 100)[OFFSET(50)] AS median_seconds,
  APPROX_QUANTILES(tripduration, 100)[OFFSET(95)] AS p95_seconds,
  APPROX_QUANTILES(tripduration, 100)[OFFSET(99)] AS p99_seconds,
  COUNTIF(tripduration <= 0) AS nonpositive_duration,
  COUNTIF(tripduration > 86400) AS over_24_hours
FROM `seis-732-508001.raw.raw_citibike_trips`;

/* additional profiling revealed the following:

total rows: 53,108,721
min_duration_seconds: 60
max_duration_seconds: 19,510,049 (about 226 days)
avg_duration_seconds: 962.5
median_seconds: 627
p95_seconds: 2027
p99_seconds: 3700
nonpositive_duration: 0
over_24_hours: 11,513
*/

/* comparing dataset's tripduration to actual recorded stop and starttime */

WITH duration_check AS (
    SELECT
        tripduration,
        DATETIME_DIFF(
            stoptime,
            starttime,
            MICROSECOND
        ) / 1000000.0 AS calculated_seconds
    FROM `seis-732-508001.raw.raw_citibike_trips`
    WHERE starttime IS NOT NULL
        AND stoptime IS NOT NULL
        AND tripduration IS NOT NULL
)
SELECT
    COUNT(*) AS compared_rows,
    COUNTIF(ABS(tripduration - calculated_seconds) <= 1)
        AS within_1_second,
    COUNTIF(ABS(tripduration - calculated_seconds) > 1)
        AS mismatch_over_1_second,
    COUNTIF(ABS(tripduration - calculated_seconds) > 60)
        AS mismatch_over_60_seconds,
    MAX(ABS(tripduration - calculated_seconds))
        AS largest_difference_seconds
FROM duration_check;

/* results:

compared_rows: 53,108,721
within_1_second: 51,429,907
mismatch_over_1_second: 1,678,814
mismatch_over_60_seconds: 799
largest_difference_seconds: 3652.0

These findings suggest some inconsistencies between
the reported duration and the recorded timestamps. 
Since most discrepancies are relatively small, 
I will investigate the records exceeding 60 seconds
before determining whether they require exclusion 
or additional curation. */

/* local nyc time vs UTC */

/* The difference observed above helped me realize that
the reported trip durations might be using UTC, as opposed to local time,
which would explain why some records have a positive tripduration value
but a negative calculation of stoptime - starttime.

To confirm this, I ran the following query to investigate records where
the observed discrepancy was around 3600 seconds (1 hour) since that's
the expected difference due to timezone conversion. */

WITH duration_check AS (
    SELECT
        DATE(starttime) AS trip_date,
        tripduration,
        DATETIME_DIFF(
            stoptime,
            starttime,
            SECOND
        ) AS calculated_seconds
    FROM `seis-732-508001.raw.raw_citibike_trips`
)
SELECT
    trip_date,
    COUNT(*) AS affected_trips,
    COUNTIF(tripduration - calculated_seconds > 0)
        AS reported_duration_longer,
    COUNTIF(tripduration - calculated_seconds < 0)
        AS reported_duration_shorter
FROM duration_check
WHERE ABS(
    ABS(tripduration - calculated_seconds) - 3600
) <= 60
GROUP BY trip_date
ORDER BY affected_trips DESC, trip_date;

/* The results showed that many of these records clustered
around March and November, which is in line with my suspicion that
daylight saving time transitions may explain some of the inconsistencies.

Since the discrepancies do not necessarily indicate invalid trips, 
I will retain these records in Curated and flag those with a duration
difference greater than 60 seconds for further review. Records where 
stoptime precedes starttime will also be flagged. */





-- STEP 2a: Create curated dataset

CREATE SCHEMA IF NOT EXISTS `seis-732-508001.curated`;



-- STEP 2b: Create curated table

CREATE OR REPLACE TABLE `seis-732-508001.curated.curated_citibike_trips`
AS
WITH
  deduplicated AS (
    SELECT *
    FROM `seis-732-508001.raw.raw_citibike_trips` AS r
    QUALIFY
      ROW_NUMBER()
        OVER (
          PARTITION BY bikeid, starttime
          ORDER BY
            stoptime DESC,
            tripduration DESC,
            FARM_FINGERPRINT(TO_JSON_STRING(r)) DESC
        )
      = 1
  ),
  validated AS (
    SELECT
      *,
      DATETIME_DIFF(
        stoptime,
        starttime,
        MICROSECOND)
        / 1000000.0 AS calculated_duration_seconds
    FROM deduplicated
  )
SELECT
  -- stable trip identifier
  ROW_NUMBER() OVER (ORDER BY bikeid, starttime) AS trip_key,

  -- original source attributes
  tripduration,
  starttime,
  stoptime,
  start_station_id,
  start_station_name,
  start_station_latitude,
  start_station_longitude,
  end_station_id,
  end_station_name,
  end_station_latitude,
  end_station_longitude,
  bikeid,
  usertype,
  birth_year,
  gender,

  -- duration validation
  -- calculated duration is used for validation only.
  -- reported tripduration is preserved for analytical use.
  calculated_duration_seconds,
  ROUND(
    tripduration - calculated_duration_seconds, 2)
    AS duration_difference_seconds,

  -- data-quality flags
  -- flags identify potential issues without excluding records.
  -- long-duration eligibility will be applied to duration
  -- measures in the Serving layer.
  ABS(
    tripduration - calculated_duration_seconds)
    > 60 AS duration_review_flag,
  stoptime < starttime AS chronology_review_flag,
  tripduration > 86400 AS long_duration_review_flag
FROM validated;



-- STEP 2c: Verify the curated data

SELECT
  COUNT(*) AS total_curated_rows,
  COUNTIF(duration_review_flag) AS duration_discrepancies,
  COUNTIF(chronology_review_flag) AS chronology_inconsistencies,
  COUNTIF(long_duration_review_flag) AS long_duration_trips,
  COUNTIF(
    duration_review_flag
    OR chronology_review_flag
    OR long_duration_review_flag
  ) AS total_flagged_trips
FROM `seis-732-508001.curated.curated_citibike_trips`;

/* results:

total_curated_rows: 53108709
duration_discrepancies: 799
chronology_inconsistencies: 119
long_duration_trips: 11513
total_flagged_trips: 12005

*/





-- STEP 3: Create dimensional tables

/* DIM_DATE */

-- generates a continuous calendar based on the minimum and maximum trip start dates in Curated
-- grain: one calendar date

CREATE OR REPLACE TABLE `seis-732-508001.curated.dim_date`
AS
WITH
  date_bounds AS (
    SELECT
      MIN(DATE(starttime)) AS min_date,
      MAX(DATE(starttime)) AS max_date
    FROM `seis-732-508001.curated.curated_citibike_trips`
  )
SELECT
  CAST(FORMAT_DATE('%Y%m%d', calendar_date) AS INT64)
    AS date_key,
  calendar_date AS full_date,
  EXTRACT(YEAR FROM calendar_date) AS year,
  EXTRACT(QUARTER FROM calendar_date) AS quarter,
  EXTRACT(MONTH FROM calendar_date) AS month,
  FORMAT_DATE('%B', calendar_date) AS month_name,

  -- seasons follow meteorological definitions
  CASE
    WHEN EXTRACT(MONTH FROM calendar_date) IN (12, 1, 2)
      THEN 'Winter'
    WHEN EXTRACT(MONTH FROM calendar_date) IN (3, 4, 5)
      THEN 'Spring'
    WHEN EXTRACT(MONTH FROM calendar_date) IN (6, 7, 8)
      THEN 'Summer'
    ELSE 'Fall'
    END AS season,
  FORMAT_DATE('%A', calendar_date) AS day_of_week,
  MOD(EXTRACT(DAYOFWEEK FROM calendar_date) + 5, 7) + 1
    AS day_of_week_number,
  EXTRACT(DAYOFWEEK FROM calendar_date)
    IN (1, 7)
    AS is_weekend
FROM
  date_bounds,
  UNNEST(GENERATE_DATE_ARRAY(min_date, max_date))
    AS calendar_date;

/* DIM_TIME */

-- grain: one hour of the day

CREATE OR REPLACE TABLE `seis-732-508001.curated.dim_time`
AS
SELECT
  hour AS time_key,
  hour,
  FORMAT_TIME('%I %p', TIME(hour, 0, 0))
    AS hour_label,
  CASE
    WHEN hour BETWEEN 0 AND 5 THEN 'Night'
    WHEN hour BETWEEN 6 AND 11 THEN 'Morning'
    WHEN hour BETWEEN 12 AND 17 THEN 'Afternoon'
    ELSE 'Evening'
    END AS time_of_day,
  CASE
    WHEN hour BETWEEN 0 AND 5 THEN 1
    WHEN hour BETWEEN 6 AND 11 THEN 2
    WHEN hour BETWEEN 12 AND 17 THEN 3
    ELSE 4
    END AS time_of_day_sort
FROM UNNEST(GENERATE_ARRAY(0, 23)) AS hour;

/* DIM_MEMBERSHIP */

-- grain: one membership category

CREATE OR REPLACE TABLE `seis-732-508001.curated.dim_membership`
AS
SELECT
  1 AS membership_key,
  'Customer' AS membership_type
UNION ALL
SELECT
  2 AS membership_key,
  'Subscriber' AS membership_type;





-- STEP 4: Create fact view

/* FACT_TRIP */

-- trip fact view
-- grain: one distinct trip observation

CREATE OR REPLACE VIEW `seis-732-508001.curated.fact_trip`
AS
SELECT
  c.trip_key,
  c.bikeid,
  c.starttime,

  -- date dimension foreign key
  CAST(FORMAT_DATE('%Y%m%d', DATE(c.starttime)) AS INT64)
    AS start_date_key,

  -- time dimension foreign key
  EXTRACT(HOUR FROM c.starttime)
    AS start_time_key,

  -- membership dimension foreign key
  m.membership_key,

  -- trip measure
  c.tripduration,

  -- data-quality flags
  c.duration_review_flag,
  c.chronology_review_flag,
  c.long_duration_review_flag

FROM `seis-732-508001.curated.curated_citibike_trips` AS c

LEFT JOIN `seis-732-508001.curated.dim_membership` AS m
  ON c.usertype = m.membership_type;
