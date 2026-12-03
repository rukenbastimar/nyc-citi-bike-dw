# NYC Citi Bike: Historical Ridership and Station Demand Analysis

## Project Overview

This project develops a dimensional data warehouse in Google BigQuery using publicly available NYC Citi Bike trip data from 2013–2018. The warehouse follows a three-layer architecture (Raw, Curated, and Serving) to transform historical trip observations into analysis-ready ridership data.

The pipeline addresses duplicate records, validates trip durations, and flags potential data quality issues while preserving usable trip information. The Curated layer implements a star schema, while the Serving layer provides aggregated data and analytical views designed for reporting in Power BI.

The primary audience is the Citi Bike operations planning team. The warehouse supports analysis of seasonal and temporal ridership patterns, weekday and weekend demand, trip duration patterns, and differences in usage between membership groups. These insights can help inform operational planning and identify historical patterns in bike usage.

The project also demonstrates data quality monitoring, cross-layer reconciliation, reproducibility, and the controlled propagation of input changes through the warehouse.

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

