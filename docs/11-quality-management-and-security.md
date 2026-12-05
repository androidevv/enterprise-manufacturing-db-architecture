# Milestone 5 — Quality Management and Database Security

## 1. Objective

Extend the manufacturing database architecture with controlled quality inspections, nonconformance management, and least-privilege application access.

This milestone introduces quality gates for incoming receipts and production outputs. It also establishes a runtime application role that uses controlled package APIs rather than direct table DML.

## 2. Scope

Included:
- Incoming material quality inspections.
- Production output quality inspections.
- Inspection lifecycle controls: `PENDING`, `PASS`, and `FAIL`.
- Quality inspection validation before inventory posting.
- Nonconformance records for failed inspections.
- Rejected quantity and disposition tracking.
- Controlled nonconformance closure.
- Database-level inspection lifecycle enforcement.
- Application role and runtime user security.
- Package-based application access.
- Final database object, constraint, index, and inventory validation.

Excluded:
- Partial acceptance of an inspected quantity.
- Automatic supplier returns.
- Automatic scrap inventory movements.
- Rework execution and reinspection automation.
- Quality sampling plans and statistical process control.
- Quality certificates and document attachments.
- Automated concurrent-session stress testing.
- Full automated regression test suite.

## 3. Architecture Decisions

1. `QUALITY_INSPECTIONS` stores inspection records for incoming receipt lines and production output records.
2. An inspection must reference exactly one source record.
3. Each source record can have only one inspection record in this release.
4. New inspections start in `PENDING` status.
5. Only `PENDING` inspections may transition to `PASS` or `FAIL`.
6. Inspection quantity must exactly match the source transaction quantity.
7. Incoming inspection sources must remain in `DRAFT` status during inspection creation and finalization.
8. Production output sources must remain in `DRAFT` status during inspection creation and finalization.
9. Finalized inspections cannot be updated or deleted.
10. Inspection identity, source references, inspected quantity, and creation timestamp are immutable.
11. Failed inspections require nonblank remarks and cannot authorize inventory posting.
12. `PKG_QUALITY_INSPECTION` controls inspection creation and result recording.
13. `TRG_QI_ENFORCE_LIFECYCLE` independently enforces inspection lifecycle rules at database level.
14. `QUALITY_NONCONFORMANCES` stores the rejected quantity and disposition workflow associated with a failed inspection.
15. Only one nonconformance can be created for an inspection.
16. Nonconformance closure requires a valid disposition and closure remarks.
17. Nonconformance records do not independently create inventory movements.
18. Package APIs use savepoints and leave transaction completion to the caller.
19. Historical posted transactions are not retroactively changed by the new quality gates.

## 4. Quality Inspection Architecture

### 4.1 Inspection records

The `QUALITY_INSPECTIONS` table stores:
- Inspection type: `INCOMING` or `PRODUCTION`.
- Source receipt line or production output.
- Inspection status.
- Inspected quantity.
- Inspection remarks.
- Inspector and inspection timestamp.
- Record creation timestamp.

The source relationship is enforced using foreign keys, source constraints, and unique indexes.

### 4.2 Inspection lifecycle

| Current status | Requested operation | Result |
|---|---|---|
| New record | Create inspection | PENDING |
| PENDING | Record PASS | PASS |
| PENDING | Record FAIL | FAIL |
| PASS | Update or delete | Rejected |
| FAIL | Update or delete | Rejected |
| Any inspection | Delete | Rejected |

Finalization requires an inspection timestamp and inspector. A FAIL result also requires nonblank remarks.

### 4.3 Quality inspection package

`PKG_QUALITY_INSPECTION` provides:

- `CREATE_INCOMING_INSPECTION`
- `CREATE_PRODUCTION_INSPECTION`
- `RECORD_RESULT`

The package validates the source record, source status, inspected quantity, and inspection lifecycle.

Source rows are locked during inspection operations to protect source integrity.

### 4.4 Database trigger

`TRG_QI_ENFORCE_LIFECYCLE` enforces:
- New inspections must be PENDING.
- Only PENDING inspections can be finalized.
- Finalized inspections cannot be modified.
- Inspection records cannot be deleted.
- Source references and quantities cannot be changed.
- Source transactions must remain DRAFT.
- Inspected quantity must match source quantity.
- Finalization audit fields are mandatory.
- FAIL results require remarks.

## 5. Quality Gates for Inventory Posting

Quality validation was integrated into the existing posting packages.

| Posting operation | Required inspection | Failure behavior |
|---|---|---|
| Goods receipt posting | Matching INCOMING inspection with PASS status and exact quantity | ORA-20057 |
| Production output posting | Matching PRODUCTION inspection with PASS status and exact quantity | ORA-20049 |

The quality checks execute before inventory movement insertion.

A missing, pending, failed, or quantity-mismatched inspection prevents posting.

The existing package savepoints and caller-owned transaction model remain in place. No explicit COMMIT was added to the posting packages.

Previously posted transactions remain unchanged.

## 6. Nonconformance Management

### 6.1 Nonconformance records

`QUALITY_NONCONFORMANCES` stores:
- Failed inspection reference.
- Rejected quantity.
- Nonconformance reason.
- Disposition.
- Workflow status.
- Creation and closure audit information.

A unique constraint prevents multiple nonconformance records for the same inspection.

### 6.2 Disposition workflow

Supported dispositions:

- `RETURN_TO_SUPPLIER`
- `SCRAP`
- `REWORK`

Lifecycle:

| Status | Operation | Result |
|---|---|---|
| No record | Create from FAIL inspection | OPEN |
| OPEN | Close with valid disposition and remarks | CLOSED |
| CLOSED | Attempt to close again | Rejected |

A nonconformance can only be created from a failed inspection.

### 6.3 Nonconformance package

`PKG_QUALITY_NONCONFORMANCE` provides:

- `CREATE_NONCONFORMANCE`
- `CLOSE_NONCONFORMANCE`

The package validates the failed inspection, rejected quantity, duplicate prevention, disposition, and closure audit fields.

Nonconformance creation and closure use local savepoints. The package does not commit or fully roll back the caller's transaction.

**Inventory treatment:** This release records rejected quantities and their dispositions but does not automatically remove stock, post supplier returns, or execute rework. Those operations require separate controlled inventory workflows.

## 7. Database Security Architecture

### 7.1 Security principals

| Principal | Responsibility |
|---|---|
| MFG_DEPLOY_TEST | Deployment and schema ownership |
| MFG_APP_ROLE | Runtime application permissions |
| MFG_APP_TEST | Runtime application login |

All deployment and validation were performed in `MFG_DEPLOY_TEST` / `FREEPDB1`.

### 7.2 Runtime privileges

`MFG_APP_ROLE` receives EXECUTE privileges on:

- `PKG_GOODS_RECEIPT`
- `PKG_GOODS_RECEIPT_POSTING`
- `PKG_PRODUCTION_ORDER`
- `PKG_PRODUCTION_EXECUTION`
- `PKG_QUALITY_INSPECTION`
- `PKG_QUALITY_NONCONFORMANCE`

It also receives SELECT access to:

- `V_INVENTORY_STOCK_BALANCE`

`MFG_APP_TEST` receives `CREATE SESSION` and uses `MFG_APP_ROLE` as its default role.

No direct table DML privileges were granted to the runtime user or application role.

No broad `INSERT ANY TABLE`, `UPDATE ANY TABLE`, `DELETE ANY TABLE`, or `SELECT ANY TABLE` privileges were granted.

### 7.3 Package execution model

All six application packages were verified as `AUTHID DEFINER`.

The application uses package APIs to perform controlled business operations rather than modifying underlying tables directly.

Oracle package EXECUTE privileges apply to the public package interface, not individual procedures. Therefore, the package set defines the runtime API boundary.

### 7.4 Security validation

Validation confirmed:
- Runtime login succeeded.
- `MFG_APP_ROLE` was active in the runtime session.
- All six package EXECUTE grants were present.
- Inventory view SELECT access succeeded.
- Direct INSERT, UPDATE, and DELETE attempts against quality tables returned ORA-00942.
- No direct quality table privileges were granted to the runtime role or user.
- No powerful ANY TABLE privileges were granted.
- All six packages use definer rights.

The ORA-00942 results indicate that the runtime account cannot access those underlying tables directly; the objects were independently verified as existing by the schema owner.

## 8. Validation Evidence

All M5 implementation and functional validation was performed in `MFG_DEPLOY_TEST` / `FREEPDB1`.

### 8.1 M5.1 — Quality inspection and posting gates

A production-order test was created with planned quantity 1.

Validation confirmed:
- Production output without an inspection was rejected with ORA-20049.
- Production output with a PENDING inspection was rejected with ORA-20049.
- A PASS inspection allowed output posting.
- The posted output created its corresponding inventory movement.
- The production order automatically reached COMPLETED status.

The successful output was quantity 1, linked to production inspection ID 1 and production output ID 21.

### 8.2 M5.2 — Nonconformance validation

A separate production output test was created with quantity 1.

Validation confirmed:
- The inspection was finalized as FAIL.
- One nonconformance record was created for the failed inspection.
- Rejected quantity was recorded as 1.
- The nonconformance was closed with disposition `SCRAP`.
- Duplicate nonconformance creation was rejected with ORA-20065.
- Duplicate closure was rejected with ORA-20070.
- The failed output remained in DRAFT status.
- No inventory movement was created for the failed output.

The test transaction was explicitly committed after validation.

### 8.3 M5.3 — Security validation

Runtime access was tested using `MFG_APP_TEST`.

Validation confirmed:
- Runtime connection to `FREEPDB1`.
- Default application role activation.
- Package EXECUTE privileges.
- Inventory view access.
- No direct quality table DML access.
- No broad ANY TABLE privileges.
- Definer-rights package configuration.

### 8.4 M5.4 — Final database validation

Final schema validation returned:

| Object type | Valid count |
|---|---:|
| INDEX | 64 |
| PACKAGE | 7 |
| PACKAGE BODY | 7 |
| SEQUENCE | 21 |
| TABLE | 21 |
| TRIGGER | 2 |
| VIEW | 1 |
| **Total** | **123** |

No invalid database objects were reported.

Constraint validation:

| Constraint type | Enabled count |
|---|---:|
| CHECK | 171 |
| PRIMARY KEY | 21 |
| FOREIGN KEY | 37 |
| UNIQUE | 23 |
| **Total** | **252** |

All reported constraints were ENABLED. No disabled constraints were found.

All 64 indexes were VALID. No invalid indexes or compilation errors were reported.

### 8.5 Inventory reconciliation

Final inventory movement totals:

| Movement type | Count | Total quantity |
|---|---:|---:|
| RECEIPT | 2 | 70 |
| PRODUCTION_ISSUE | 1 | 10 |
| PRODUCTION_OUTPUT | 4 | 101 |

Final inventory view balances:

| Item ID | Warehouse ID | On-hand quantity |
|---:|---:|---:|
| 1 | 1 | 60 |
| 2 | 1 | 101 |

The production output associated with the failed inspection had no inventory movement.

The recorded `SCRAP` disposition is a quality workflow record only; it does not create an inventory deduction in this release.

## 9. Transaction and Concurrency Design

Quality package operations use local savepoints and do not commit the caller's transaction.

Inspection operations lock source records before creating or finalizing inspections.

Posting packages perform quality validation before inventory movement insertion.

The implementation has been functionally validated, but dedicated concurrent-session stress testing and deadlock testing remain future work.

## 10. Safety and Deployment Controls

All implementation and validation must be performed in:

- Schema: `MFG_DEPLOY_TEST`
- PDB: `FREEPDB1`

Do not execute installation scripts against production schemas. Do not modify `MFG_OWNER` or production.

Oracle DDL implicitly commits. Review all DDL carefully before execution.

The deployment schema owner is trusted and retains administrative schema privileges. Runtime application access is restricted through the application role and package APIs.

## 11. Remaining Work

- Implement controlled inventory transactions for supplier returns and scrap.
- Implement rework execution and controlled reinspection.
- Add automated quality-management regression tests.
- Perform concurrent-session and deadlock testing.
- Add quality sampling plans and inspection measurement support.
- Formalize repeatable deployment and migration procedures.
- Perform performance benchmarking.
- Validate backup and recovery procedures.

## 12. Milestone Status

M5 quality management and database security have been deployed and functionally validated in the dedicated test schema.

The implementation provides controlled inspection lifecycles, quality-gated receipt and production posting, nonconformance tracking, and least-privilege runtime package access.

The release retains caller-owned transaction control and does not introduce automatic inventory adjustments for rejected material.