# Milestone 3 — Controlled Goods Receipt Posting

## 1. Objective

Extend the procurement module to post validated goods receipts into an
inventory movement ledger. The milestone covers incoming receipts only.

## 2. Scope

Included:
- Inventory movement ledger for posted goods-receipt lines.
- Controlled receipt-posting procedure.
- Atomic posting with caller-owned transaction control.
- Duplicate-posting prevention.
- Inventory balance view derived from posted ledger movements.
- Posting audit fields.
- Automated positive, negative, rollback, and idempotency tests.

Excluded:
- Material issues and consumption.
- Supplier returns.
- Stock adjustments and transfers.
- Cost accounting and valuation.
- A separately maintained inventory-balance table.

## 3. Architecture Decisions

1. GOODS_RECEIPTS remains the receipt header and lifecycle record.
2. GOODS_RECEIPT_LINES remains the source of received quantities.
3. A new inventory movement ledger records the stock effect of posted
   receipt lines.
4. The initial implemented movement type is RECEIPT. The schema should
   permit future movement types without implementing them in this milestone.
5. Each receipt line can create at most one receipt movement.
6. Receipt validation, ledger insertion, and the POSTED status update
   occur in one database transaction.
7. The posting package must not COMMIT or ROLLBACK the caller's transaction.
   On failure, it must avoid leaving partial posting work; savepoint behavior
   must be documented and tested.
8. A balance view derives stock from posted ledger movements. It must not
   count draft or cancelled receipts.
9. Ledger changes are restricted through database privileges and controlled
   package operations.
10. Lock acquisition order must be consistent across receipt-line entry and
    posting operations.

## 4. Initial Ledger Requirements

The proposed ledger should contain:
- A generated movement identifier.
- A movement type.
- Item and warehouse references.
- Quantity and movement timestamp.
- Source receipt and source receipt-line references.
- Posting user and audit timestamp.
- Constraints preventing invalid quantities and duplicate source movements.

The final columns, foreign keys, and uniqueness constraints must be reviewed
against the existing master-data and procurement definitions before DDL is
approved.

## 5. Acceptance Criteria

- A valid DRAFT receipt posts successfully.
- Every eligible receipt line creates one corresponding ledger movement.
- A second posting attempt cannot duplicate movements.
- A CANCELLED or otherwise ineligible receipt cannot be posted.
- Ordered-quantity limits remain enforced.
- Posting failure does not leave partial ledger entries or a POSTED status.
- Direct table access cannot bypass the approved posting rules.
- Concurrent posting attempts are safe.
- The inventory balance view equals the net sum of eligible ledger movements.
- All automated tests pass in MFG_DEPLOY_TEST.
- Installation and validation scripts detect missing or invalid objects.
- Documentation and test evidence are committed locally.

## 6. Safety

All implementation and testing must be performed in the dedicated
MFG_DEPLOY_TEST schema. Do not rerun the installation or seed scripts
against existing schemas. Do not modify MFG_OWNER or production.
Do not push to a remote repository without explicit approval.

## 7. Open Design Checks

Before final DDL:
- Confirm item and warehouse key definitions.
- Confirm how posted receipts relate to purchase-order and receipt statuses.
- Define posting failure and savepoint semantics.
- Confirm which database principals may execute posting and read the ledger.
- Test whether the existing trigger and package locking strategy can deadlock
  with the proposed posting flow.
