# 1. Establish the input and run ingestion

## a. Audience and primary analytical question

| Field | Value |
|---|---|
| Audience | Citi Bike's operations planning team, who is responsible for understanding historical ridership demand |
| Primary analytical question | How does trip volume vary by month, season, year, day of week and hour of day? |
| Supporting analytical question | How do average trip duration differ by membership type, time of day and weekday versus weekend usage? |

## b. Source identifiers

| Field | Value |
|---|---|
| Source provider | Citi Bike New York / Google Cloud BigQuery Public Datasets |
| Source project | `bigquery-public-data` |
| Source dataset | `new_york_citibike` |
| Source URL | [New York Citi Bike](https://console.cloud.google.com/bigquery?p=bigquery-public-data&d=new_york_citibike&page=dataset&project=seis-732-508001&ws=!1m5!1m4!3m2!1sbigquery-public-data!2snew_york_citibike!23sLEGACY_URL_PARAM) |
| Primary source table | `citibike_trips` |
| Data location | US |
| Execution project | `seis-732-508001` |

### i. Source table profile
| Attribute | Value |
|---|---|
| Grain | One row represents one recorded Citi Bike trip event. |
| Row count | 58,937,715 |
| Date range | July 1, 2013 to May 31, 2018 (based on recorded trip times). |
| Candidate identifier | `bikeid` and `starttime` |

## c. Load decisions
| Decision | My choice | Why it fits this source |
|---|---|---|
| Source format and header row | Native BigQuery table; no header handling required | The source is an existing table in the BigQuery Public Datasets project. Since the column names and data types are already defined, header-row settings are not applicable. |
| Declared types for composite ID | bikeid: INTEGER; starttime: DATETIME | The combination of `bikeid` and `starttime` serves as the proposed composite trip identifier. These fields are preserved from the source and duplicate combinations will be addressed during curation. |
| Empty fields and invalid records | Allow NULL values and empty-string values in partially populated records; exclude fully blank records | Missing values in certain columns (such as gender) are not consequential to the primary analysis. Partially populated records are retained for downstream quality assessment. Records with no populated fields are excluded during ingestion because they provide no usable trip information. |
| Load into BigQuery or query the source in place | Load into a native BigQuery table | A native table provides a stable version of the source data, which supports reproducible curation and analysis without repeating querying the public source. |
| Append or replace on repeated loads | CREATE OR REPLACE TABLE | Replacing the raw table prevents duplicate records from being introduced when reloading the same source table. |
| Source-to-Raw filtering | CREATE OR REPLACE TABLE ... AS SELECT with a WHERE condition | The query excludes records where all fields are NULL or blank while preserving partially populated records and duplicate composite identifiers for the curated layer. |

## d. Source-to-Raw reproducibility

[Ingestion SQL: 02_ingest.sql](../sql/02_ingest.sql)

Source: bigquery-public-data.new_york_citibike.citibike_trips  
Source row count: 58,937,715  
Raw row count: 53,108,721  
Rows excluded during ingestion: 5,828,994

### i. Raw row grain

One row represents one source record of a Citi Bike trip, including partially populated records and records with duplicate composite identifiers (`bikeid` + `starttime`). 
Each row retains the original source attributes without additional transformations.

### ii. Reproducibility and Source limitations

I created an initial snapshot of the filtered Raw table (raw.raw_citibike_trips_initial_snapshot) to establish a fixed baseline of the 53,108,721 records retained during ingestion.

The active Raw table serves as the input for downstream curation. The snapshot is mainly for comparison and recovery.

Since the public source is externally maintained, future ingestion runs may produce different results. The snapshot preserves the initial Raw population.

Creation date: Nov 15, 2026, 10:21:33 PM UTC-6

### iii. Raw objects
1. seis-732-508001.raw.raw_citibike_trips
2. seis-732-508001.raw.raw_citibike_trips_initial_snapshot

# 2. Build Curated at the intended grain

My curation rules will primarily focus on supporting my main analytical questions: **How does trip volume vary across dates and times?** and **How do average trip duration differ by membership type, time of day and weekday versus weekend usage?** With this in mind, the curation process needs to accomplish three key objectives:

1. **Ensure each trip is counted once** to avoid inflating trip volumes.
2. **Ensure trips are assigned to the correct date and time** for accurate temporal analysis.
3. **Preserve analytical integrity** by avoiding unnecessary exclusions based on missing values in less relevant fields, such as gender.

To address the first objective, I will investigate the 12 potentially duplicated trips identified during initial profiling and determine an appropriate deduplication rule.

I will also perform additional validation checks to identify potential data-quality issues, including:

- Comparing the reported `tripduration` against the elapsed time calculated from `starttime` and `stoptime`.
- Identifying unusually short or long trips that may indicate recording errors.
- Checking for chronological inconsistencies, such as `stoptime` occurring before `starttime`.

These investigations will inform my final curation rules, with the goal of preserving as many valid trip records as possible while ensuring reliable trip-volume analysis.

## a. Investigating potential duplicate trips

First, I investigated whether there were any patterns among the potentially duplicated trips to determine whether records should be excluded individually or resolved through a consistent curation rule.

Of the 24 records (12 duplicate pairs), 11 pairs had different reported trip durations, with most differences ranging from a few seconds to a few minutes. One pair also had different end stations, which appeared to be a few blocks apart. Since there is no reliable way to determine which record is more accurate, I decided to apply a consistent tie-breaking rule rather than manually selecting records.

For records sharing the same bikeid and starttime, I will retain the record with the latest stoptime. If those values are identical, I will select the record with the longest tripduration. If a tie remains, I will use a deterministic hash of the complete row as the final tie-breaker.

This rule ensures that each composite trip identifier appears only once in Curated, which prevents potential double-counting in trip-volume analysis. However, selecting the latest stop time or longest duration does not necessarily mean the retained record is more accurate; these are deterministic resolution criteria rather than evidence of correctness.

Given the small number of affected records relative to the overall dataset, I consider this a reasonable approach.

[Curation SQL: 03_curate.sql](../sql/03_curate.sql)

## b. Validating timestamps and trip durations

Next, I investigated the timestamp columns to ensure that trips have plausible durations and to identify any chronological inconsistencies.

### i. Timestamp completeness and chronology

My initial profiling of the **53,108,721 Raw records** revealed:

| Validation Result | Record Count |
|---|---:|
| Missing `starttime` or `stoptime` | 0 |
| `stoptime` earlier than `starttime` | 119 |
| `stoptime` equal to `starttime` | 0 |
| `stoptime` later than `starttime` | 53,108,602 |

Both timestamp columns are already stored as `DATETIME` in BigQuery. Even though some records contain fractional seconds and others are recorded to the nearest second, the existing data type accommodates this variation. Therefore, no additional timestamp formatting or type conversion is necessary.

The presence of 119 records where `stoptime` precedes `starttime` prompted me to further investigate the relationship between the recorded timestamps and the reported trip duration.

### ii. Comparison of reported and calculated trip durations

I compared the reported `tripduration` against the elapsed time calculated from `starttime` and `stoptime`.

| Validation Result | Record Count |
|---|---:|
| Difference within 1 second | 51,429,907 |
| Difference greater than 1 second | 1,678,814 |
| Difference greater than 60 seconds | 799 |
| Largest observed discrepancy | 3,652 seconds (~61 minutes) |

Most records had relatively small discrepancies, with approximately 97 percent of records having a difference of no more than one second.

However, many of the larger discrepancies clustered around March and November, which made me realize that daylight saving time transitions may explain some of these inconsistencies. 

The schema desciption of `starttime` and `stoptime` notes that the recorded start and stop times reflect local New York time, while the reported `tripduration` represents actual elapsed time. Since both timestamps are stored as `DATETIME` (which does not contain time zone information), calculating elapsed time directly from these fields does not account for daylight saving time transitions. 

This could also explain some of the 119 records where `stoptime` appears earlier than `starttime`. However, without further verification, I cannot conclusively attribute all these discrepancies to daylight saving time. 

The results above show only 799 records (which comprise about .0015% of the Raw dataset) had duration discrepancies greater than a minute. Since this discrepancy does not establish which value is correct, I will not consider this sufficient evidence to exclude or modify these records.

Given these findings, I will retain the original `tripduration` as the basis for duration-related analysis rather than replacing it with a calculated duration.

Now that the duration field for analysis is established, I then investigated the distribution of the reported trip durations to determine what additional rules might be needed.

### iii. Reported trip duration distribution

Additional profiling revealed:

| Metric | Result |
|---|---:|
| Minimum duration | 60 seconds |
| Maximum duration | 19,510,049 seconds (~226 days) |
| Average duration | 962.5 seconds (~16 minutes) |
| Median duration | 627 seconds (~10.5 minutes) |
| 95th percentile | 2,027 seconds (~34 minutes) |
| 99th percentile | 3,700 seconds (~62 minutes) |
| Nonpositive durations | 0 |
| Trips exceeding 24 hours | 11,513 |

While the maximum duration of approximately 226 days is unusual, an exceptionally long recorded trip does not necessarily indicate that the trip never occurred. It could reflect a bicycle that was not properly returned or another operational issue.

Given that 99 percent of recorded trips have a duration of approximately an hour or less, trips exceeding 24 hours represent an extreme departure from typical usage. These records could disproportionately influence duration-based measures, particularly the average trip duration.

The minimum duration of 60 seconds, on the other hand, is consistent with Citi Bike's documented practice of excluding trips shorter than 60 seconds. Additionally, no nonpositive durations were identified. Therefore, I will not introduce an additional minimum duration threshold for the current dataset.

## c. Considerations and final curation decisions

Based on these investigations, I determined that timestamp and duration inconsistencies do not necessarily invalidate the occurrence of a trip. Furthermore, the suitability of a record depends on the analytical question it is intended to support.

While my primary analytical question focuses on **trip volume by date and time**, the supporting question focuses on **trip duration**. Therefore, I will apply measure-specific eligibility criteria rather than universally excluding records with potential data-quality issues.

- **Trip volume analysis:** All distinct trips will be retained, including those with unusually long durations, duration discrepancies, or chronological inconsistencies. These issues do not necessarily invalidate the occurrence of a trip or its recorded start date and time.
- **Trip duration analysis:** The original reported `tripduration` will be used rather than a duration calculated from the timestamps. Trips exceeding 24 hours will be excluded from duration-based calculations to prevent extreme values from disproportionately influencing the results.

The 24-hour threshold is an analytical decision informed by the observed duration distribution rather than definitive evidence that these records are invalid.

I will implement three data-quality flags in Curated:

| Flag | Condition | Treatment |
|---|---|---|
| `duration_review_flag` | Absolute difference between reported and calculated durations exceeds 60 seconds. | Retain for analysis; flag for potential review. |
| `chronology_review_flag` | `stoptime` is earlier than `starttime`. | Retain for analysis; flag for potential review. |
| `long_duration_review_flag` | Reported `tripduration` exceeds 86,400 seconds (24 hours). | Retain for volume analysis; exclude from duration-based measures in Serving. |

These flags identify potentially problematic observations without automatically classifying them as invalid. They will be preserved in Curated and carried into Serving to support transparent and measure-specific analytical decisions.

No records will be removed from Curated solely on the basis of these three flags. This approach preserves the intended trip-level grain, minimizes unnecessary exclusions and allows different analytical questions to use appropriate subsets of the same trip population.

[Curation SQL: 03_curate.sql](../sql/03_curate.sql)

## d. Evaluating additional source attributes

I also investigated the completeness and analytical relevance of additional source attributes.

Profiling revealed that `customer_plan` is entirely NULL across all 53,108,721 Raw records. Since this field contains no usable information, I will omit it from Curated while retaining it in Raw to preserve the original source schema.

Other partially populated attributes, including station information and demographic attributes, will be retained without imputing missing values or excluding records based on their completeness. Although some of these attributes are not required for the current analytical questions, they do support the additional analytical questions noted in p0.


## e. Curated objects

I will implement the dimensional model in the Curated layer.

| Object | Type | Grain | Purpose |
|---|---|---|---|
| `curated_citibike_trips` | Table | One distinct trip | Preserves deduplicated trip records, original source attributes and data-quality flags. |
| `fact_trip` | View | One distinct trip | Contains trip-level measures, dimension keys, and data-quality flags. |
| `dim_date` | Table | One calendar date | Supports analysis by year, quarter, month, season, and day of the week. |
| `dim_time` | Table | One hour of the day | Supports analysis of hourly ridership patterns and peak usage periods. |
| `dim_membership` | Table | One membership category | Supports analysis based on membership category of observed trips. |

All objects will be created within the `seis-732-508001.curated` dataset.

The Curated layer will preserve all distinct trip observations and their associated data-quality flags.

The Serving layer will apply measure-specific eligibility rules and provide audience-facing analytical outputs. In particular, trips exceeding 24 hours will remain available for trip-volume analysis but will be excluded from duration-based calculations.

## f. Curated row grain

One curated row represents one distinct Citibike trip observation, identified by warehouse-generated trip_key.

## g. Curation rules

I created the rules below based on my p2 profiling and subsequent investigations. They are intended to support my primary analytical question: **How does Citi Bike trip volume vary across dates and times?**, as well as my secondary question concerning trip duration.

| Area | Observed Evidence | Curation Rule | Justification |
|---|---|---|---|
| **Grain and identifiers** | 12 duplicate pairs were identified using `bikeid` and `starttime`. | Define one Curated row as one distinct trip observation. Generate a deterministic `trip_key` from `bikeid` and `starttime`. | Provides a consistent trip identifier and prevents double-counting in trip-volume analysis. |
| **Duplicate records** | Of the 12 pairs, 11 had different durations, and one also had a different end station. | Retain the record with the latest `stoptime`, then longest `tripduration`, then highest deterministic full-row hash if needed. | Resolves repeated identifiers consistently without assuming the selected record is necessarily more accurate. |
| **Start date validity** | Initial p0 profiling confirmed that the minimum and maximum `starttime` values fall within the expected reporting period. | Preserve the original start dates without applying additional date-based filtering. | The observed date range is consistent with the expected temporal coverage of the dataset, so additional filtering is unnecessary. |
| **Duration discrepancies** | 799 Raw records had differences greater than 60 seconds between reported and calculated duration. Some discrepancies may be related to daylight saving time. | Calculate the elapsed duration and flag differences greater than 60 seconds using `duration_review_flag`. | Identifies potentially inconsistent records without assuming every discrepancy is an error. |
| **Chronological inconsistencies** | 119 Raw records had `stoptime` earlier than `starttime`. Some discrepancies may be related to daylight saving time. | Flag these records using `chronology_review_flag`. | Identifies implausible timestamp sequences for review. |
| **Unusually long trips** | 11,513 Raw records had durations exceeding 24 hours; the maximum was approximately 226 days. | Flag trips exceeding 86,400 seconds using `long_duration_review_flag`. | Identifies unusually long rentals that may reflect operational or recording issues. |
| **Entirely unpopulated attributes** | `customer_plan` is NULL across all 53,108,721 Raw records. | Retain the field in Raw but omit it from Curated. | The field provides no analytical value, while retaining it in Raw preserves the original source schema.* |
| **Missing nonessential attributes** | Additional source attributes, including station IDs, station names, station coordinates, `birth_year`, and `gender`, are not required for the current analytical questions. | Preserve these attributes and their existing data types without imputing missing values or excluding records based on their completeness. | Avoids unnecessary record exclusions while preserving potentially useful information for future or secondary analyses. |
| **Final Curated eligibility** | Profiling identified duplicate identifiers and several potential timestamp and duration inconsistencies. | Retain all deduplicated trip records and their associated data-quality flags in `curated_citibike_trips`. No records will be excluded solely on the basis of the three quality flags. | Preserves potentially valid trip observations while maintaining transparency regarding unresolved data-quality issues. |
| **Dimensional modeling** | The analytical questions require grouping trip observations by calendar date and time of day. | Implement `fact_trip`, `dim_date`, and `dim_time` in Curated. Derive date and time dimension keys from `starttime`. | Establishes a reusable dimensional model that supports consistent temporal analysis while preserving the trip-level grain. |
| **Fact implementation** | `curated_citibike_trips` and `fact_trip` share the same grain. | Implement `fact_trip` as a logical view over `curated_citibike_trips`, retaining the trip identifier, relevant measures, dimension keys, and data-quality flags. | Avoids redundant physical storage while maintaining a logical separation between source-aligned Curated data and the dimensional model. |
| **Relationships and joins** | Each trip has a recorded start timestamp from which a calendar date and hour can be derived. | Establish many-to-one relationships from `fact_trip` to `dim_date` and `dim_time`. Validate dimension key uniqueness, referential integrity, and preservation of the fact grain. | Supports consistent temporal grouping without introducing row multiplication or unintentionally excluding trips. |
| **Membership classification** | Profiling of `usertype` identified two distinct categories, `Customer` and `Subscriber`, with no missing values. | Create `dim_membership` with a fixed integer surrogate key for each category. Assign the corresponding `membership_key` in `fact_trip` through a lookup on `usertype`. | Supports trip-duration analysis by membership type while preserving the trip-level grain. No additional standardization or missing-value treatment is necessary for the current dataset. |
| **Measure-specific eligibility (Serving)** | Trip-volume and trip-duration analyses have different data-quality requirements. | Include all distinct trips in volume-based measures. Use the original `tripduration` for duration-based measures, excluding trips flagged by `long_duration_review_flag`. | Preserves trip counts while preventing extreme durations from disproportionately influencing duration statistics. |

Based on these rules, the only expected reduction in row count between Raw and `curated_citibike_trips` is the removal of 12 duplicate records. The dimensional model is expected to preserve this same trip-level population.

[Curation SQL: 03_curate.sql](../sql/03_curate.sql)

*Note: future source deliveries could contain populated customer_plan values. I decided to omit this filed based on the current dataset - this is not a permanent assumption about the source.

## h. Curated row count

53,108,709

## i. Curation vs. Raw

The difference in row counts between Raw and Curated results from the resolution of duplicate composite identifiers.

Records with duration discrepancies, chronological inconsistencies and unusually long durations are flagged but retained in Curated. Measure-specific eligibility rules will be applied in Serving rather than removing potentially valid trip observations during curation.

No joins are performed when creating `curated_citibike_trips`. The dimensional model will be implemented using this deduplicated population and is expected to preserve the same trip-level grain and row count.

## j. Field trace from P1

Field from p1: `starttime`

| Layer | Field / Rule | Purpose |
|---|---|---|
| **Source** | `citibike_trips.starttime` | Original trip start timestamp |
| **Raw** | `raw_citibike_trips.starttime` | Preserved without transformation |
| **Curated Trip table** | `curated_citibike_trips.starttime` (DATETIME) | Preserved in its original data type and used with `bikeid` for deduplication and deterministic `trip_key` generation. |
| **Curated Fact view** | Date and time dimension keys derived from `starttime` in `fact_trip`. | Establishes relationships with `dim_date` and `dim_time` while preserving the trip-level grain. |
| **Curated Dimensions** | Calendar date and hour-of-day attributes in `dim_date` and `dim_time`. | Supports consistent temporal grouping and aggregation. |
| **Serving (planned)** | `COUNT(*) AS trip_volume` | Calculates trip volume across dates and hours using the Curated dimensional model. |
| **Audience output (planned)** | Trip-volume visualizations by date and hour of day. | Supports the identification of temporal ridership patterns and peak usage periods. |

**Observed evidence:** All 53,108,721 Raw records contained a non-NULL `starttime`. The field was already stored as `DATETIME`, so no type conversion was necessary. The combination of `bikeid` and `starttime` identified 12 duplicate pairs, which are resolved during curation.

**Curation rule:** Preserve `starttime` in its original `DATETIME` type and use it as part of the composite identifier for deduplication and deterministic `trip_key` generation. Records with duration discrepancies, chronological inconsistencies, or unusually long durations are flagged but retained in `curated_citibike_trips`, as these issues do not necessarily invalidate the occurrence of a trip or its recorded start time.

Date and time dimension keys will be derived from `starttime` in the Curated fact view.

**Planned audience output:** A dashboard showing trip volume by date, along with an hourly ridership distribution to identify peak usage periods. These outputs will use the dimensional model implemented in Curated, with trip volume calculated in Serving. All distinct trips, including those with data-quality flags, will contribute to trip-volume calculations.

# 3. Run and interpret two acceptance checks

Both project-specific risks I identified in P1 are still applicable to the implemented Curated model. I retained these risks but revised the planned checks to reflect the actual implementation.

## a. **Risk 1: Missing or repeated trip identifiers (grain)** 

This check calculates the expected population from Raw and compares the count to the curated trip table and fact view table rows. My results verified that the number of distinct trips in Raw matched the number of rows in Curated, that every retaind trip has a complete and unique ID, that the fact view preserved the Curated trip population, and that joining the dimensions did not introduce duplicate rows or unmatched relationships.

## b. **Risk 2: Incorrect date/time aggregation (primary result)** 

This check protects the meaning of a trip observation. Even if check 1 (above) passed, it is possible that trips are assigned to incorrect dates or hours, which would distort the ridership patterns while keeping the overall trip count the same.

In this check, I calculated trip volumes directly from Curated using `start_time` as well as by joining the fact view with `dim_date` and `dim_time` and expected zero differences.

The FULL OUTER JOIN allows identification of date-hour combinations that exist in one calculation but not the other.

Additionally, I used an absolute difference due to the risk of positive and negative discrepancies canceling each other out.

[Acceptance Checks SQL: 04_acceptance.sql](../sql/04_acceptance.sql)

| Risk and affected result | Check code | Expected result and why | Observed result | Interpretation or action |
|---|---|---|---|---|
| **Risk 1: Missing or repeated trip identifiers.** Missing records, unresolved duplicates, or row multiplication during dimension joins could result in inaccurate trip volumes. | `05_acceptance_checks.sql` — Check 1: Trip grain and population reconciliation | The distinct Raw trip count, Curated row count, fact row count, distinct trip key count, and joined row count should all equal 53,108,709. Missing identifiers, repeated identifier groups, and unmatched dimension relationships should equal zero. These conditions verify that the implemented path preserves the intended trip-level grain. | Same as expected results | The intended trip-level grain is preserved throughout the implemented Curated path |
| **Risk 2: Incorrect date/time aggregation.** Incorrect temporal transformations or dimension joins could misrepresent ridership patterns across reporting periods. | `05_acceptance_checks.sql` — Check 2: Temporal aggregation accuracy | Trip counts calculated directly from `starttime` and through the dimensional model should match for every date-hour combination. Both calculations should account for 53,108,709 trips, with zero mismatched groups and zero total absolute difference. This verifies that the dimensional model preserves temporal aggregation accuracy. | Same as expected results | The implemented temporal transformations and joins preserve the expected distribution of trip volumes at the tested reporting grain |

# 4. Make the run reproducible and record the next step

The warehouse is implemented in my BigQuery project `seis-732-508001`. The current P2 implementation follows a full-replacement loading strategy with processing performed in dependency order from Raw ingestion through Curated dimensional modeling, acceptance checks, and Serving layer aggregation.

## a. Execution order

### Prerequisites before executing the workflow

- Access to the project repository containing the SQL scripts, documentation, and execution instructions.
- Access to the Public Citi Bike source table `bigquery-public-data.new_york_citibike.citibike_trips`.
- Access to an independent Google Cloud project with BigQuery enabled and sufficient permissions to execute queries and create, modify, and replace datasets, tables, and views.
- Access to Microsoft Power BI Desktop (optional, required only to reproduce or interact with the Power BI report).

### Execution environment

The warehouse implementation is designed to be independently reproducible using the SQL scripts provided in this repository. Access to the original BigQuery project (`seis-732-508001`) is not required.

Before executing the workflow, users must replace references to `seis-732-508001` in the SQL scripts with their own BigQuery project ID. References to the public source dataset should remain unchanged.

The reporting layer can also be independently reproduced using the Power BI template (.pbit) provided in the repository. All BigQuery connections in the report are parameterized through BigQueryProjectID, which allows users to connect the report to their own replicated warehouse without modifying the Power Query code.

### Reproducibility considerations

Independent reproduction of the warehouse is possible as long as the public source dataset remains accessible and compatible with the documented schema and transformation logic.

Because the source dataset is externally maintained, future executions may produce different numerical results if the underlying source data changes.

The replicated Serving layer must retain the dataset names, table and view names, column names, and compatible data types defined in the repository to ensure compatibility with the Power BI template.

While dynamic report elements reflect the newly loaded data after a refresh, static narrative elements, annotations, and highlighted insights may require manual revision to remain consistent with the underlying data.

The Power BI template was successfully tested against the original BigQuery warehouse. Deployment against an independent BigQuery project has not been validated.

Read-only access to the original BigQuery project is optional and may be useful for inspecting the existing implementation or comparing results against the original warehouse.

1. Identify and verify access to the source data
2. Create the Raw dataset
3. Create the Raw table
4. Verify that the Raw table successfully loaded the intended source records
5. Create the Raw snapshot to preserve the initial input population for reproducibility
6. Profile Raw data, deduplicate trip observations, assign trip keys, and generate data-quality flags
7. Create the Curated dataset
8. Create the Curated trip table
9. Verify the Curated data
10. Create the three dimension tables (in any order) in Curated
11. Create the fact view in Curated
12. Verify Curated grain, relationships, and temporal aggregation through acceptance checks
13. Create the Serving dataset
14. Create the Serving table
15. Create the Serving views (in any order)
16. Check one number and trace it
17. Change one number and trace it (rerun pipeline with changed input)
18. Connect data to desired end product for presentation (optional)

## b. Links to each step

1. `bigquery-public-data.new_york_citibike.citibike_trips`
2. [sql/02_ingest.sql](../sql/02_ingest.sql) (Step 1)
3. [sql/02_ingest.sql](../sql/02_ingest.sql) (Step 2)
4. [sql/02_ingest.sql](../sql/02_ingest.sql) (Step 3)
5. [sql/02_ingest.sql](../sql/02_ingest.sql) (Step 4)
6. [sql/03_curate.sql](../sql/03_curate.sql) (Step 1)
7. [sql/03_curate.sql](../sql/03_curate.sql) (Step 2a)
8. [sql/03_curate.sql](../sql/03_curate.sql) (Step 2b)
9. [sql/03_curate.sql](../sql/03_curate.sql) (Step 2c)
10. [sql/03_curate.sql](../sql/03_curate.sql) (Step 3)
11. [sql/03_curate.sql](../sql/03_curate.sql) (Step 4)
12. [sql/04_acceptance.sql](../sql/04_acceptance.sql) (Full SQL)
13. [sql/05_serving.sql](../sql/05_serving.sql) (Step 1)
14. [sql/05_serving.sql](../sql/05_serving.sql) (Step 2)
15. [sql/05_serving.sql](../sql/05_serving.sql) (Step 3)
16. [sql/05_serving.sql](../sql/05_serving.sql) (Step 4)
17. [sql/05_serving.sql](../sql/05_serving.sql) (Step 5)
18. Power BI dashboard access link (TBD)

## c. Dependencies, object replacement, evidence preservation

The source table must be accessible before Raw ingestion, and the Raw table must exist before curation. 

The Raw snapshot is created using `CREATE SNAPSHOT TABLE IF NOT EXISTS` to preserve the initial input population for comparison, reproducibility, and recovery. Unlike the active Raw table, the snapshot is not replaced during subsequent runs. The active Raw table remains the input to the curation process.

The Curated trip table must be created before the dimension tables and fact view. All three dimension tables must exist before the fact view is created. Acceptance checks are performed after the complete Curated model is implemented.

The current implementation follows a full-replacement loading strategy. The Raw table, Curated trip table, dimension tables, and fact view are replaced when their respective creation statements are rerun. No append operations are performed. Profiling, verification, and acceptance check queries are read-only and do not modify warehouse objects.

Source and Raw row counts, profiling results, Curated row counts, and acceptance check results must be documented before subsequent runs replace the active warehouse objects. These results will provide a baseline for the same-input rerun and changed-input demonstrations in P3.

## d. Current limitation and next step

The sequential integer trip key is reproducible when the input population remains unchanged but may be reassigned when records are added or removed. This limits key stability across changed-input runs. However, the original composite identifier (bikeid + starttime) is preserved for source traceability.

The next concrete step in P3 is to implement my Serving layer using the validated Curated dimensional model. Trip-volume measures will include all retained trip observations, while average trip-duration measures at the presentation level will exclude trips exceeding 24 hours. Serving results will be independently validated against Curated data.

# 5. Build a Serving Output

My initial project proposal in p0 included station-level demand analysis as one of the four analytical questions. During the development of the Curated and Serving layers, additional complexities associated with historical station attributes were identified and recorded.

Station names and geographic coordinates may change over time, and the available citibike_stations source table reflects current station information rather than historically versioned attributes.

Given the scope and timeline of the current model, I decided to defer station-level demand analysis to a future iteration.

Therefore, the current Serving layer will focus on three analytical domains:

1. Historical ridership trends
2. Trip duration patterns
3. Membership usage patterns

All these questions can be derived from a single physical Serving aggregate table. This table will act as the analytical foundation designed for BI applications and analysts rather than direct consumption by business stakeholders. I will create logical views based on the Serving table that will be more accesible and useful for Citibike operational planning team, who is the primary audience for this project.

## a. Serving objects: table

### i. **serving_ridership**

| Attribute | Description |
|---|---|
| Object type | Physical aggregate table |
| Grain | One row per calendar date, hour of day, and membership type combination for which at least one eligible trip was recorded. |
| Primary consumer | BI applications (Power BI or Tableau) and data analysts. |
| Intended audience | Citi Bike operations planning team. |
| Purpose | Support flexible analysis of historical ridership trends, trip duration, and membership usage patterns. |
| Analytical questions | Q1, Q3, Q4 from P0 |

#### Dimensions and descriptive attributes

- Calendar date, year, month, season
- Day of week, weekday/weekend classification
- Hour, time-of-day classification
- Membership type

#### Measures

| Measure | Initial Calculation (Curated → Serving) | Downstream Aggregation | Description |
|---|---|---|---|
| `trip_count` | `COUNT(*)` | `SUM(trip_count)` | Total number of eligible trips, regardless of duration. |
| `total_trip_duration_seconds` | Conditional `SUM()` | `SUM(total_trip_duration_seconds)` | Total duration in seconds of trips with positive durations not exceeding 24 hours. |
| `duration_count` | Conditional `COUNTIF()` | `SUM(duration_count)` | Number of trips eligible for duration-based analysis. |
| `over_24h_count` | `COUNTIF(tripduration > 86400)` | `SUM(over_24h_count)` | Number of trips with recorded durations exceeding 24 hours. |

All temporal attributes are derived from the trip start timestamp.

Average trip duration is calculated by dividing total trip duration by duration count at the desired analytical grain. For this historical dataset, duration_count is the same as trip_count, since all curated trips have a non-null `trip_duration` value. But I included this measure to make the Serving table more resilient to any future data deliveries where the duration column might be null.

Trips with recorded durations exceeding 24 hours remain eligible for ridership and membership usage analysis because unusually long durations do not necessarily invalidate the occurrence of a trip.

However, duration-based measures in the Serving layer are
restricted to trips with positive, populated durations not
exceeding 24 hours to reduce the influence of extreme values on average trip duration statistics. For the historical dataset, trips longer than a day comprise less than 0.1 percent of the eligible trips, so the potential skew on the average trip duration would probably negligible, but I wanted to hold the data to a higher standard for the pipeline.

To support transparency and data quality monitoring, the number of trips exceeding this threshold is retained as a separate additive measure.

## b. Serving objects: logical views

All logical Serving views are derived from `serving_ridership`. Each view provides insight into a different dimension aligned with one or more analytical questions established in P0.

These views are more appropriate for the Citi Bike operations planning team since they come 'pre-aggregated' at levels that are more easily understandable by non-technical stakeholders.

The information contained in these logical views will parallel the visualizations created at the presentation layer.

I added one additional logical view (vii) `serving_data_quality_summary` to support data quality monitoring.

### i. **serving_monthly_ridership**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per calendar year and month combination for which at least one eligible trip was recorded. |
| Purpose | Support analysis of monthly ridership trends, annual ridership volumes, and year-over-year changes in demand. |
| Analytical questions | Q1 from P0 |

### ii. **serving_seasonal_ridership**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per calendar year and season combination for which at least one eligible trip was recorded. |
| Purpose | Support analysis of seasonal ridership patterns and changes in seasonal demand across years. |
| Analytical questions | Q1 from P0 |

### iii. **serving_daily_hourly_ridership**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per calendar date and hour of day combination for which at least one eligible trip was recorded. |
| Purpose | Support analysis of daily and hourly ridership patterns, peak demand periods, and variations in ridership by day of week and time of day. |
| Analytical questions | Q1 from P0 |

### iv. **serving_weekday_weekend_ridership**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per calendar year, month, day type (weekday or weekend), and hour of day combination for which at least one eligible trip was recorded. |
| Purpose | Support comparison of weekday and weekend ridership patterns using total trip counts and average daily trip counts to account for differences in the number of observed weekdays and weekend days. |
| Analytical questions | Q1 from P0 |

### v. **serving_trip_duration**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per membership type, hour of day, and day type (weekday or weekend) combination for which at least one eligible trip was recorded. |
| Purpose | Support analysis of average trip duration and variations in trip duration across membership types, times of day, and weekday versus weekend periods. |
| Analytical questions | Q3 from P0 |

### vi. **serving_membership_trends**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row per calendar year, month, and membership type combination for which at least one eligible trip was recorded. |
| Purpose | Support analysis of historical ridership trends by membership type, including absolute trip volumes and the relative contribution of each membership type to overall ridership. |
| Analytical questions | Q4 from P0 |

### vii. **serving_data_quality_summary**

| Attribute | Description |
|---|---|
| Object type | Logical view |
| Grain | One row representing the current processing and data quality summary of the warehouse. |
| Primary consumer | Data analysts, warehouse developers, and data quality personnel. |
| Intended audience | Technical stakeholders responsible for warehouse validation and maintenance. |
| Purpose | Provide a consolidated summary of data ingestion, deduplication, analytical eligibility, record retention, aggregation efficiency, and cross-layer reconciliation. |
| Analytical questions | Not directly associated with the analytical questions from P0. Supports warehouse validation and data quality monitoring. |

Note: As a logical view, the summary reflects the current state of the underlying warehouse objects rather than preserving historical pipeline execution statistics. 

# 6. Check one number: average trip duration

The selected number is average trip duration for subscribers during the 8 AM hour on weekdays, across all available years.

This number as found in Serving is approximately 12.68 minutes.

The queries run to calculate this number using Serving, Curated, and Raw can be found here:

[sql/05_serving.sql](../sql/05_serving.sql#L399-L460) (Part 4)

| Warehouse layer | Duration-eligible count | Average trip duration (minutes) | Rounded average (minutes) |
|---|---:|---:|---:|
| Raw (additional reference) | 3,763,738 | 12.679369167035544 | 12.68 |
| Curated (expected) | 3,763,738 | 12.679369167035540 | 12.68 |
| Serving (observed) | 3,763,738 | 12.679369167035537 | 12.68 |

**Validation result: PASS**

The results show that the expected and observed average trip durations agree within
floating-point precision, and the duration-eligible counts match exactly across all three layers. The negligible differences in average trip duration are attributable to floating-point arithmetic and differences in calculation methods.

This comparison checks whether the Serving layer correctly applies the duration-specific eligibility rule and aggregates trip duration measures for subscribers starting trips during the 8 AM hour on weekdays.

The additional comparison against Raw provides evidence that the population size and average trip duration for the selected dimensional combination were preserved throughout curation andsubsequent aggregation.

No unexpected discrepancies were identified and no corrective
action is necessary at this time.

# 7. Change one number and trace it

For this step, I will change one trip's starttime to fall on a different season (same year), and want to confirm that the serving_seasonal_ridership view in Serving will have one less count for season A and one more count for season B after the re-run with changed input.

## a. Create a snapshot of the Serving output

To test how a change in the input data affects the downstream layers, I created a snapshot of the original Serving table and a writable clone of the Raw table.

## b. Select a random Raw record to change and update a value

I randomly selected a record from the Raw test table and updated its `starttime` from `2017-09-05T11:11:51` to `2017-01-05T11:11:51`. BigQuery confirmed that exactly one row was modified.

## c. Rerun pipeline (curated + serving) with changed input

I then reran Steps 2–4 of `03_curate.sql` and Steps 1, 2, and 3b of `05_serving.sql`, using the Raw test table as input and keeping all transformation logic unchanged.

### i. Expected results

- **Curated:** The starttime should be updated, the calculated duration should increase, and the `duration_review_flag` should become true. The record should still be retained.
- **Serving:** The total trip count for Winter 2017 should increase by 1, while the total trip count for Fall 2017 should decrease by 1. The overall trip count should remain unchanged.

### ii. Actual results

#### Curated

The modified record was successfully retained in Curated with the following values:

| Field | Modified value |
|---|---|
| `trip_key` | 41312640 |
| `starttime` | 2017-01-05T11:11:51 |
| `tripduration` | 796 |
| `calculated_duration_seconds` | 20995997.0 |
| `duration_difference_seconds` | -20995201.0 |
| `duration_review_flag` | true |
| `chronology_review_flag` | false |
| `long_duration_review_flag` | false |

As expected, changing the starttime introduced a significant discrepancy between the calculated and reported trip durations. The `duration_review_flag` was triggered, while the other flags remained false.

#### Serving

The modified Serving output was compared against the original snapshot.

| Year | Season | Before update | After update | Difference |
|---|---|---:|---:|---:|
| 2017 | Winter | 889,967 | 889,968 | +1 |
| 2017 | Spring | 2,838,672 | 2,838,672 | 0 |
| 2017 | Summer | 5,283,691 | 5,283,691 | 0 |
| 2017 | Fall | 5,106,339 | 5,106,338 | -1 |

The actual results matched the expected results. One trip was reassigned from Fall to Winter and the total trip count for 2017 remained unchanged.

## d. Restore the original value in test

I used an UPDATE statement to restore the original starttime in the Raw test table and reran the same downstream steps. BigQuery confirmed that exactly one row was modified.

### i. Curated verification

I compared the modified and restored Curated values:

| Field | Modified | Restored |
|---|---|---|
| `trip_key` | 41312640 | 41313729 |
| `starttime` | 2017-01-05T11:11:51 | 2017-09-05T11:11:51 |
| `tripduration` | 796 | 796 |
| `calculated_duration_seconds` | 20995997.0 | 797.0 |
| `duration_difference_seconds` | -20995201.0 | -1.0 |
| `duration_review_flag` | true | false |
| `chronology_review_flag` | false | false |
| `long_duration_review_flag` | false | false |

The results confirm that the original starttime was restored and that the duration validation fields were recalculated as expected.

### ii. Serving verification

I compared the restored Serving table against the original snapshot to verify that the rows and values matched.

| Verification | Expected | Actual |
|---|---|---|
| Row counts match | Yes | Yes |
| Rows only in original | 0 | 0 |
| Rows only in restored | 0 | 0 |
| Test status | PASS | PASS |

The actual results matched the expected results, confirming that restoring the original input and rerunning the downstream pipeline successfully restored the original Serving output.

## e. Limitation

Since `trip_key` is generated based on the order of bikeid and starttime, modifying either field can affect the trip keys assigned to multiple records. Although this poses no practical risk within the scope of this project, future implementations could improve key stability by using persistent surrogate keys.

## f. Reproducibility notes

I documented the SQL queries, execution instructions, and detailed results in Step 5 of `05_serving.sql`.

[sql/05_serving.sql](../sql/05_serving.sql) (Step 5)

# 8. AI use

I relied on AI (ChatGPT) to restructure my curation profiling to create a narrative (rather than querying the dataset in a seemingly arbitrary order). 

I had AI reformat my lists into markdown tables. 

For the curation and acceptance check SQL, I had AI generate initial versions and made tweaks to code according to my pipeline decisions. I read through the generated SQL and asked questions where I did not understand what purpose a line of code served, and poked AI to explain its decisions. 

Whenever AI agreed with me on the interpretation of a finding, I played the devil's advocate and explored alternate scenarios to make sure I was as informed as possible about the decisions I made.

I also had AI update my initial star schema to fit my revised dimensional model.
