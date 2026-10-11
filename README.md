# Enterprise Manufacturing Database Architecture

## Project Overview

Design and implement a modular Oracle-based enterprise database architecture
for a manufacturing organization.

The architecture will integrate organization master data, human resources,
payroll, procurement, inventory, finance, fleet management, and reporting.

## Technology Stack

- Oracle AI Database 26ai Free
- SQL and PL/SQL
- Python for selected automation and validation
- Git and GitHub
- Oracle SQL Developer or an equivalent SQL client
- Mermaid and Markdown for architecture documentation

## Project Objectives

1. Establish governed enterprise master data.
2. Define clear boundaries between business domains.
3. Enforce primary keys, foreign keys, and business constraints.
4. Implement reusable PL/SQL business services.
5. Apply role-based security and auditing.
6. Validate data integrity and transaction behavior.
7. Measure query performance using repeatable tests.
8. Document backup and recovery requirements.
9. Provide a foundation for analytics and future AI applications.

## Implementation Principle

Requirements and architecture decisions will be documented before
production schema implementation. All performance and reliability claims
must be supported by reproducible tests.

## Current Implementation Status

### Implemented and validated

- Seven enterprise master-data tables.
- Four procurement and goods-receipt tables.
- Primary, unique, and foreign-key constraints and business checks.
- Compound trigger for goods-receipt quantity validation.
- Reusable PL/SQL goods-receipt package.
- SQL*Plus installation entry point and PowerShell launcher.
- Fresh-schema deployment validation in a dedicated test schema.
- Functional tests for accepted receipts and rejected over-receipts.

### Remaining work

- Concurrency and transaction-boundary testing.
- Application-role security and least-privilege grants.
- Repeatable deployment and migration strategy.
- Performance benchmarking.
- Backup and recovery validation.
- Additional enterprise domains and reporting.

See `docs/06-fresh-install-validation.md` for deployment and functional-test evidence.
