/* Verify the curated data */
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