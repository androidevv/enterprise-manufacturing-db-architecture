# Enterprise Manufacturing Database Architecture

## Project Overview

Design and implement a modular Oracle-based enterprise database architecture for a manufacturing organization.

The architecture integrates enterprise master data, procurement, inventory, bill of materials, and production execution, with a foundation for future HR, payroll, finance, fleet management, and reporting domains.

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

Requirements and architecture decisions will be documented before database implementation. All performance and reliability claims must be supported by reproducible tests.

## Current Implementation Status

### Implemented and validated

- Seven enterprise master-data tables.
- Procurement and goods-receipt management.
- Primary, unique, and foreign-key constraints and business checks.
- Compound trigger for goods-receipt quantity validation.
- Reusable PL/SQL goods-receipt packages.
- Inventory movement ledger and derived stock-balance view.
- Bill of Materials (BOM) management.
- Production-order lifecycle management.
- Frozen production-order material requirements.
- Production material issue transactions and inventory deductions.
- Partial finished-goods output transactions and inventory additions.
- Automatic production-order completion when planned output is reached.
- Three-decimal quantity precision enforced by package validations and database constraints.
- Duplicate-posting prevention and transaction savepoint handling.
- SQL*Plus installation and validation workflows.
- Functional and negative testing in the dedicated test schema.
- Quality inspection and nonconformance management.
- Quality gates for inventory posting.
- Database security architecture and privilege validation.
- Production-output and inventory-ledger reconciliation.

### Remaining work

- Repeatable automated production-execution test suite.
- Concurrency and transaction-boundary testing.
- Application-role security and least-privilege grants.
- Repeatable deployment and migration strategy.
- Performance benchmarking.
- Backup and recovery validation.
- Additional enterprise domains and reporting.

## Milestone Documentation

- `docs/06-fresh-install-validation.md` — deployment and functional-test evidence.
- `docs/09-controlled-goods-receipt-posting.md` — inventory ledger introduction and controlled receipt posting.
- `docs/10-production-execution-validation.md` — production material issue, output posting, and inventory integration.
- `docs/11-quality-management-and-security.md` — quality management, nonconformance workflows, and database security.
- `docs/12-production-inventory-ledger-reconciliation.md` — cross-milestone production and inventory reconciliation.
- `docs/13-regression-framework.md` — automated manufacturing regression execution, safety controls, and repeatability validation.

All database implementation and testing must remain isolated to `MFG_DEPLOY_TEST` / `FREEPDB1`. Production schemas are outside the scope of this project.
