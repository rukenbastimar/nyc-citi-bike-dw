/*
Validates the implemented Curated model through two acceptance checks.
Verifies trip identifier uniqueness, population reconciliation, and dimension relationship integrity.
Compares trip counts derived directly from starttime against counts calculated through the Date and Time dimensions.
*/

-- Instructions: Replace 'seis-732-508001' with your project ID.
-- Run after curation.

-- ACCEPTANCE CHECK 1
-- Trip grain and population reconciliation

WITH
  raw_expected AS (
    SELECT COUNT(*) AS expected_trip_count
    FROM
      (
        SELECT DISTINCT bikeid, starttime
        FROM `seis-732-508001.raw.raw_citibike_trips`
        WHERE
          bikeid IS NOT NULL
          AND starttime IS NOT NULL
      )
  ),
  curated_check AS (
    SELECT
      COUNT(*) AS curated_row_count
    FROM `seis-732-508001.curated.curated_citibike_trips`
  ),
  fact_check AS (
    SELECT
      COUNT(*) AS fact_row_count,
      COUNT(DISTINCT trip_key) AS distinct_trip_keys,
      COUNTIF(trip_key IS NULL) AS missing_trip_keys,
      COUNTIF(bikeid IS NULL OR starttime IS NULL)
        AS missing_source_identifiers
    FROM `seis-732-508001.curated.fact_trip`
  ),
  composite_check AS (
    SELECT COUNT(*) AS repeated_identifier_groups
    FROM
      (
        SELECT bikeid, starttime
        FROM `seis-732-508001.curated.fact_trip`
        GROUP BY bikeid, starttime
        HAVING COUNT(*) > 1
      )
  ),
  relationship_check AS (
    SELECT
      COUNT(*) AS joined_row_count,
      COUNTIF(d.date_key IS NULL) AS unmatched_dates,
      COUNTIF(t.time_key IS NULL) AS unmatched_times,
      COUNTIF(m.membership_key IS NULL)
        AS unmatched_memberships
    FROM `seis-732-508001.curated.fact_trip` AS f
    LEFT JOIN `seis-732-508001.curated.dim_date` AS d
      ON f.start_date_key = d.date_key
    LEFT JOIN `seis-732-508001.curated.dim_time` AS t
      ON f.start_time_key = t.time_key
    LEFT JOIN `seis-732-508001.curated.dim_membership` AS m
      ON f.membership_key = m.membership_key
  )
SELECT *
FROM raw_expected
CROSS JOIN curated_check
CROSS JOIN fact_check
CROSS JOIN composite_check
CROSS JOIN relationship_check;

/* results:
expected_trip_count: 53108709
curated_row_count: 53108709
fact_row_count: 53108709
distinct_trip_keys: 53108709
missing_trip_keys: 0
missing_source_identifiers: 0
repeated_identifier_groups: 0
joined_row_count: 53108709
unmatched_dates: 0
unmatched_times: 0
unmatched_memberships: 0
*/

-- ACCEPTANCE CHECK 2
-- Temporal aggregation accuracy

WITH
  direct_counts AS (
    SELECT
      DATE(starttime) AS trip_date,
      EXTRACT(HOUR FROM starttime) AS trip_hour,
      COUNT(*) AS trip_count
    FROM `seis-732-508001.curated.curated_citibike_trips`
    GROUP BY trip_date, trip_hour
  ),
  dimensional_counts AS (
    SELECT
      d.full_date AS trip_date,
      t.hour AS trip_hour,
      COUNT(*) AS trip_count
    FROM `seis-732-508001.curated.fact_trip` AS f
    JOIN `seis-732-508001.curated.dim_date` AS d
      ON f.start_date_key = d.date_key
    JOIN `seis-732-508001.curated.dim_time` AS t
      ON f.start_time_key = t.time_key
    GROUP BY trip_date, trip_hour
  ),
  comparison AS (
    SELECT
      COALESCE(a.trip_date, b.trip_date) AS trip_date,
      COALESCE(a.trip_hour, b.trip_hour) AS trip_hour,
      COALESCE(a.trip_count, 0) AS direct_trip_count,
      COALESCE(b.trip_count, 0) AS dimensional_trip_count
    FROM direct_counts AS a
    FULL OUTER JOIN dimensional_counts AS b
      ON
        a.trip_date = b.trip_date
        AND a.trip_hour = b.trip_hour
  )
SELECT
  COUNT(*) AS date_hour_groups_compared,
  SUM(direct_trip_count) AS total_direct_trips,
  SUM(dimensional_trip_count) AS total_dimensional_trips,
  COUNTIF(direct_trip_count != dimensional_trip_count)
    AS mismatched_groups,
  SUM(ABS(direct_trip_count - dimensional_trip_count))
    AS total_absolute_difference
FROM comparison;

/* results:
date_hour_groups_compared: 38603
total_direct_trips: 53108709
total_dimensional_trips: 53108709
mismatched_groups: 0
total_absolute_difference: 0