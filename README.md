# NYC Citi Bike: Historical Ridership and Station Demand Analysis

## Project Overview

This project explores historical NYC Citi Bike ridership data using Google BigQuery, with the goal of developing a dimensional data warehouse and a Tableau dashboard. The proposed dashboard will help identify ridership trends, station demand, trip duration patterns and differences in usage between membership groups.

## P3 files

- [Serving SQL](sql/05_serving.sql) - Serving build, check one number, pipeline rerun with same and changed input

## P2 files

- [P2 Build](docs/p2-build.md) - Curated and Serving Build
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

