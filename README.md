# NYC Citi Bike: Historical Ridership Analysis

## Project Overview

This project develops a dimensional data warehouse in Google BigQuery using publicly available NYC Citi Bike trip data from 2013–2018. The warehouse follows a three-layer architecture (Raw, Curated, and Serving) to transform historical trip observations into analysis-ready ridership data.

The pipeline addresses duplicate records, validates trip durations, and flags potential data quality issues while preserving usable trip information. The Curated layer implements a star schema, while the Serving layer provides aggregated data and analytical views designed for reporting in Power BI.

The primary audience is the Citi Bike operations planning team. The warehouse supports analysis of seasonal and temporal ridership patterns, weekday and weekend demand, trip duration patterns, and differences in usage between membership groups. These insights can help inform operational planning and identify historical patterns in bike usage.

The project also demonstrates data quality monitoring, cross-layer reconciliation, reproducibility, and the controlled propagation of input changes through the warehouse.

## Analytical Product

The final analytical product is a two-page interactive Power BI report designed to communicate historical ridership patterns and rider behavior to Citi Bike's operations planning team through data visualization and storytelling.

The report explores:

- Historical ridership trends and seasonal demand
- Hourly and weekday versus weekend riding patterns
- Membership distribution and usage patterns
- Trip duration by membership type and time of day

### Access the Report

| Report | Description |
|---|---|
| [Interactive Power BI Report (.pbix)](product/NYC_Citi_Bike_Report.pbix) | Full interactive report with preloaded data, slicers, filters, and dynamic visualizations. Requires Microsoft Power BI Desktop. |
| [Power BI Report Template (.pbit)](product/NYC_Citi_Bike_Report_Template.pbit) | Reusable report template with parameterized BigQuery connections to support independent reproduction of the reporting layer. Requires Microsoft Power BI Desktop and a replicated BigQuery warehouse. |
| [Static Report (.pdf)](product/NYC_Citi_Bike_Report_Static.pdf) | Static version of the report for viewing without Power BI Desktop. |

### Video Walkthrough

[Watch the Project Walkthrough (.mp4)](./product/Walkthrough_Video.mp4)

The video provides an overview of the business context, analytical 
questions, and interactive Power BI report, followed by a walkthrough 
of the warehouse architecture, key design decisions, data quality 
checks, validation, and reproducibility.

### Instructions for End Users

**To explore the interactive report:**

1. Download the `.pbix` file.
2. Open the file in Microsoft Power BI Desktop.
3. Use the available slicers and visual interactions to explore the data.

The report uses Import mode and contains a stored copy of the aggregated Serving data. Access to Google BigQuery or the original data warehouse is not required.

**To reproduce the report independently:**

1. Replicate the data warehouse in your own Google BigQuery project using the SQL scripts and execution instructions provided in this repository.
2. Download and open the .pbit file in Microsoft Power BI Desktop.
3. Enter your BigQuery project ID when prompted for the BigQueryProjectID parameter.
4. Authenticate with your Google account, if prompted.
5. Load the data to populate the report with results from your replicated Serving layer.

All existing visualizations, measures, relationships, and transformations are retained in the template. Access to the original BigQuery project is not required.

Since the report uses Import mode, subsequent changes to the underlying warehouse can be reflected in the report by refreshing the data in Power BI Desktop.

### Design Considerations

The report combines interactive data visualizations with narrative elements to communicate key findings from the historical Citi Bike data. As such, it is designed to serve as an interactive infographic rather than a continuously updated operational monitoring dashboard.

While the underlying data, measures, and dynamic visualizations can be refreshed, certain narrative elements, annotations, and highlighted insights are static and reflect findings from the original analysis. Users reproducing the report with updated or modified data should review and revise these elements as necessary to ensure they remain consistent with the underlying data.

## P3 files

- [Serving SQL](sql/05_serving.sql) - Serving build, check one number, pipeline rerun with same and changed input
- [P2 Build](docs/p2-build.md) - Serving Build (Curated continued)

## P2 files

- [P2 Build](docs/p2-build.md) - Curated Build
- [Ingest SQL](sql/02_ingest.sql) - Source-to-Raw 
- [Curate SQL](sql/03_curate.sql) - Curated transformations, dimensional model build
- [Acceptance SQL](sql/04_acceptance.sql) - Acceptance checks

## P1 Files

- [P1 Modeling Plan](docs/p1-plan.md) - P1 plan
- [Dimensional Model Diagram](docs/model.png) - Dimensional model for the primary question
- [P1 Source Profile SQL](sql/01_source_profile.sql) - SQL queries used to validate the proposed fact grain and investigate source data quality

## P0 Files

- [P0 Feasibility Proposal](docs/p0-feasibility.md) - Project scope, analytical questions, source evaluation and identified risks
- [Feasibility SQL](sql/00_feasibility.sql) - SQL queries used to profile and validate the source data
- [Feasibility Results](evidence/p0-feasibility-results.md) - Query results and observations supporting the feasibility assessment

