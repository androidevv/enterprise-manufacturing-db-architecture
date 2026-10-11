# Transaction and Concurrency Testing

## 1. Objective

Validate transaction isolation, rollback behavior, and protection against over-receiving goods against a purchase-order line in Oracle AI Database 26ai Free.

## 2. Test Environment

- Database: Oracle AI Database 26ai Free
- PDB: `FREEPDB1`
- Test schema: `MFG_DEPLOY_TEST`
- Purchase order: `TEST-PO-0001` (`PO_ID = 1`)
- Purchase-order line: `PO_LINE_ID = 1`
- Ordered quantity: 100
- Original received quantity: 40
- Original remaining quantity: 60
- Package: `PKG_GOODS_RECEIPT`
- Trigger: `TRG_GRL_CHECK_ORDER_QTY`

## 3. Test Results

### Test 1 — Rollback Integrity

**Procedure:** Insert a test receipt line using the package, then execute `ROLLBACK` before committing.

**Expected:** The uncommitted insert is removed.

**Observed:** The receipt-line count returned to 1 and the total received quantity returned to 40.

**Result:** PASS

### Test 2 — Package Over-Receipt Validation

**Procedure:** Attempt to receive 61 units when only 60 units remain on the purchase-order line.

**Expected:** The package rejects the operation.

**Observed:**

`ORA-20044: Receipt would exceed the purchase-order line quantity.`

The committed baseline remained 40 units.

**Result:** PASS

### Test 3 — Transaction Isolation

**Procedure:**
1. Session A inserted 40 units against receipt 4 without committing.
2. Session B queried the purchase-order line's received quantity.

**Expected:** Session B cannot see Session A's uncommitted insert.

**Observed:** Session B returned one existing receipt line totaling 40 units.

**Result:** PASS

### Test 4 — Concurrent Over-Receipt Protection

**Procedure:**
1. Session A inserted 40 units and held the transaction open.
2. Session B attempted to insert 30 units against the same purchase-order line.
3. The DBA session inspected `V$SESSION`.
4. Oracle reported `enq: TX - row lock contention` for Session B and identified Session A as the blocking session.
5. Session A committed.
6. Session B resumed and evaluated the updated received quantity.

**Expected:** Session B rejects the additional 30 units because the total would be 110, exceeding the ordered quantity of 100.

**Observed:**

`ORA-20044: Receipt would exceed the purchase-order line quantity.`

**Result:** PASS

## 4. Test Cleanup

The committed concurrency-test row was identified as:

- `RECEIPT_LINE_ID = 6`
- `RECEIPT_ID = 4`
- `PO_ID = 1`
- `PO_LINE_ID = 1`
- `RECEIVED_QTY = 40`

The identified test row was deleted and the cleanup transaction committed.

Final verification returned:

| Metric | Final value |
|---|---:|
| Receipt-line count for PO line 1 | 1 |
| Total received quantity | 40 |
| Ordered quantity | 100 |
| Remaining quantity | 60 |

The original baseline was restored.

## 5. Architecture Observations

- The package uses `SELECT ... FOR UPDATE` to serialize receipt processing against the purchase-order line.
- The package does not commit; transaction ownership remains with the caller.
- The package validates the cumulative received quantity before inserting a receipt line.
- Concurrent execution was observed waiting on an Oracle transaction row lock.
- The second transaction was rejected after the first transaction committed, preventing the quantity from exceeding the order.

## 6. Limitations

These tests validate the exercised scenarios in the local test schema. They do not, by themselves, establish production readiness, performance under load, or correctness for every possible transaction interleaving.

Further work should include repeatable automated tests, direct-DML trigger tests, additional integrity edge cases, and review of error handling and transaction boundaries.

## 7. Reproducibility

Run the tests only in the dedicated `MFG_DEPLOY_TEST` schema with known test data. Do not run test setup or cleanup scripts against `MFG_OWNER` or production schemas without an independently reviewed deployment plan.
