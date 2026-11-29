# Milestone 4.4 — Production Execution and Inventory Integration

## 1. Objective

Extend the manufacturing database architecture with controlled production execution.

This milestone introduces production material issue transactions, finished-goods output transactions, and integration with the inventory movement ledger.

## 2. Scope

Included:
- Production material issue headers and detail lines.
- Production output transaction records.
- Controlled material issue posting.
- Controlled finished-goods output posting.
- Inventory ledger integration for production movements.
- Partial material issue and partial production output.
- Production-order quantity tracking and completion.
- Three-decimal quantity precision enforcement.
- Posting audit fields and duplicate-posting prevention.
- Transaction savepoint handling.
- Inventory stock-balance view integration.

Excluded:
- Production scheduling and capacity planning.
- Machine and work-center execution tracking.
- Labor and production costing.
- Scrap and rework management.
- Quality inspection and non-conformance workflows.
- Finished-goods valuation.
- Automated concurrent-session stress testing.

## 3. Architecture Decisions

1. `PRODUCTION_ORDERS` remains the production-order lifecycle record.
2. `PRODUCTION_ORDER_MATERIALS` stores frozen material requirements.
3. `PRODUCTION_MATERIAL_ISSUES` stores material issue headers.
4. `PRODUCTION_MATERIAL_ISSUE_LINES` stores issued materials and quantities.
5. `PRODUCTION_OUTPUTS` stores finished-goods output transactions.
6. `PKG_PRODUCTION_EXECUTION` controls issue and output posting.
7. The package does not commit the caller's transaction.
8. Posting operations use savepoints to avoid partial work after failures.
9. `PRODUCTION_ISSUE` movements decrease inventory.
10. `PRODUCTION_OUTPUT` movements increase inventory.
11. Ledger quantities remain positive; movement type determines stock effect.
12. Partial material issues are allowed, but cumulative posted issues cannot exceed frozen requirements.
13. Partial production outputs are allowed, but cumulative posted output cannot exceed planned production quantity.
14. A production order becomes `COMPLETED` when cumulative posted output reaches its planned quantity.
15. The inventory balance view derives stock from the movement ledger.
16. Three-decimal precision is enforced by package validations and database check constraints.

## 4. Inventory Movement Integration

| Movement type | Stock effect | Source |
|---|---|---|
| RECEIPT | Increase | Goods receipt line |
| ISSUE | Decrease | Existing issue workflow |
| RETURN | Increase | Existing return workflow |
| ADJUSTMENT | Existing behavior retained | Existing workflow |
| PRODUCTION_ISSUE | Decrease | Production material issue line |
| PRODUCTION_OUTPUT | Increase | Production output record |

The `V_INVENTORY_STOCK_BALANCE` view includes receipt, issue, return, and production movement types. Adjustment movements remain excluded, preserving existing behavior.

## 5. Quantity and Integrity Controls

- Issue and output quantities must be greater than zero.
- Issue and output quantities must not exceed three decimal places.
- The inventory ledger stores quantities using `NUMBER(14,3)`.
- Package validations reject quantities with more than three decimal places.
- `CK_PMIL_ISSUE_PRECISION` and `CK_PROD_OUTPUT_PRECISION` enforce database-level precision.
- Material issue posting validates the production-order material snapshot.
- Cumulative posted material issues cannot exceed planned requirements.
- Material issue posting validates available stock.
- Production output posting validates cumulative output against planned production quantity.
- Duplicate posting attempts are rejected.
- Posting audit fields are populated when transactions are posted.

## 6. Validation Evidence

The implementation was deployed and tested in `MFG_DEPLOY_TEST` / `FREEPDB1`.

### 6.1 Deployment validation

Successfully created and validated:
- `PRODUCTION_MATERIAL_ISSUES`
- `PRODUCTION_MATERIAL_ISSUE_LINES`
- `PRODUCTION_OUTPUTS`
- Supporting indexes and integrity constraints.
- Inventory ledger production source columns and constraints.
- Updated inventory stock-balance view.
- `PKG_PRODUCTION_EXECUTION` specification and body.

The package specification and body compiled successfully with `VALID` status.

### 6.2 Material issue posting

A material issue was created and posted successfully. Validation confirmed:
- A production material issue record was created.
- The issue line was linked to the production-order material snapshot.
- A `PRODUCTION_ISSUE` movement was created.
- Inventory stock decreased by the posted issue quantity.
- Posting audit information was populated.

### 6.3 Partial production output

Three output transactions were posted successfully, with quantities of 30, 40, and 30, for a total of 100.

Validation confirmed:
- Each output created a corresponding `PRODUCTION_OUTPUT` movement.
- Finished-goods inventory increased by the output quantity.
- Cumulative output reached the production order's planned quantity.
- The production order reached `COMPLETED` status.

### 6.4 Negative validation

The following negative cases were tested:
- Duplicate output posting was rejected.
- Output exceeding planned production quantity was rejected.
- Material issue posting with insufficient stock was rejected.
- Cumulative material issue exceeding frozen requirements was rejected.
- Four-decimal material issue quantity was rejected.
- Four-decimal production output quantity was rejected.
- A material issue linked to an unrelated order-material snapshot was rejected.

Failed posting attempts did not leave unintended inventory movements or partial posted transactions.

### 6.5 Precision validation

| Quantity | Expected result | Observed result |
|---|---|---|
| 1.2345 | Reject | Rejected |
| 0.125 | Accept | Accepted |

Database precision constraints were verified as `ENABLED` and `VALIDATED`.

### 6.6 Inventory reconciliation

Committed test data was verified against the inventory movement ledger.

| Movement type | Count | Total quantity |
|---|---:|---:|
| RECEIPT | 2 | 70 |
| PRODUCTION_ISSUE | 1 | 10 |
| PRODUCTION_OUTPUT | 3 | 100 |

Resulting stock balances were also checked against the derived inventory view.

## 7. Transaction and Concurrency Design

The production execution package uses savepoints and leaves transaction completion to the caller.

Production-order and material-snapshot rows are locked during relevant posting operations to protect cumulative quantity validations.

Dedicated concurrent-session stress testing remains future work.

## 8. Safety

All implementation and validation must be performed in:

- Schema: `MFG_DEPLOY_TEST`
- PDB: `FREEPDB1`

Do not execute installation scripts against production schemas. Do not modify `MFG_OWNER` or production.

Oracle DDL implicitly commits. Review DDL carefully before execution.

## 9. Remaining Work

- Build repeatable automated production-execution tests.
- Perform concurrent-session and deadlock testing.
- Complete application-role security and least-privilege grants.
- Formalize migration and deployment procedures.
- Perform performance benchmarking.
- Validate backup and recovery procedures.
- Extend production execution with quality, costing, scheduling, and work-center capabilities.

## 10. Milestone Status

M4.4 production execution and inventory integration have been deployed and functionally validated in the dedicated test schema.

The implementation provides controlled material consumption, finished-goods output posting, and inventory ledger integration while retaining caller-owned transaction control.
