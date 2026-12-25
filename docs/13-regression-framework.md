# Manufacturing Regression Framework — M6 and M6.3

## 1. Objective

Document the automated regression framework used to validate the manufacturing database implementation in a controlled Oracle test environment.

The framework executes approved SQL regression scripts through one SQL*Plus session and records execution output in a timestamped log.

## 2. Execution Environment

- Database: Oracle AI Database 26ai Free
- Schema: MFG_DEPLOY_TEST
- PDB: FREEPDB1
- Client: SQL*Plus
- Runner: Windows PowerShell 5.1

All regression execution is restricted to the dedicated test schema.

Production schemas are outside the scope of this framework.

## 3. Approved Regression Suite

The runner executes these scripts in order:

| Order | Script | Purpose |
|---:|---|---|
| 1 | tests/regression/preflight_mfg.sql | Connection, schema-object and environment validation |
| 2 | tests/regression/manufacturing/goods_receipt/test_goods_receipt_posting.sql | Goods-receipt posting and validation |
| 3 | tests/regression/manufacturing/procurement/test_purchase_order_constraints.sql | Procurement table constraints |
| 4 | tests/regression/manufacturing/inventory/test_inventory_ledger_integrity.sql | Production inventory source integrity and stock reconciliation |

## 4. Execution

From the repository root, run:

```powershell
.\scripts\run_regression.ps1
```

The runner:

1. Validates the approved SQL script paths.
2. Creates a temporary SQL*Plus driver.
3. Opens one SQL*Plus session.
4. Prompts for the MFG_DEPLOY_TEST password.
5. Executes the approved scripts in sequence.
6. Uses SQL*Plus SPOOL to create a timestamped log under results/regression.
7. Checks the SQL*Plus exit code.
8. Checks for SQL*Plus SP2 command errors.
9. Verifies expected test success markers.
10. Verifies rollback confirmations for DML regression tests.

A successful run reports:

`=== M6.3 REGRESSION RUN PASSED ===`

A missing success marker, missing rollback confirmation, SQL*Plus command error, or nonzero SQL*Plus exit code causes the runner to fail.

## 5. Expected Test Coverage

| Regression area | Expected checks |
|---|---:|
| Preflight | Environment and object validation |
| Goods receipt | 8 |
| Procurement | 10 |
| Inventory ledger | 15 |

The expected procurement and inventory counts are explicitly verified by their SQL test scripts.

## 6. Transaction and Data-Safety Rules

Regression scripts must:

- Use isolated test fixtures.
- Establish a savepoint before fixture DML.
- Roll back fixture DML after successful execution.
- Roll back to the savepoint on failure.
- Avoid COMMIT statements.
- Avoid DDL and deployment operations.
- Preserve existing business records.

Oracle identity sequences may advance even when fixture DML is rolled back. Sequence gaps are not treated as failed rollback.

The runner must not execute installation or deployment scripts.

## 7. Log Management

Execution logs are stored under:

`results/regression/`

The directory is excluded from Git version control.

SQL*Plus SPOOL captures the execution output in timestamped log files.

Logs should be retained locally for troubleshooting and evidence of test execution.

The temporary SQL*Plus driver is created under the Windows temporary directory and removed after execution.

## 8. Repeatability Validation

A repeatability check consists of:

1. Execute the complete regression runner.
2. Confirm the runner reports success.
3. Execute the complete regression runner a second time.
4. Confirm the second run also reports success.
5. Verify that no regression fixture records remain.
6. Verify that inventory stock balances match the pre-test baseline.
7. Verify that no orphan receipt, production issue, or production output movements remain.

Repeatability evidence must include both run logs and independent database verification results.

## 9. Current Validation Status

M6.2 established the initial integrated regression baseline.

M6.3 hardened the runner with:

- Required success-marker verification.
- Required rollback-marker verification.
- SQL*Plus SP2 command-error detection.
- SQL*Plus exit-code validation.
- Timestamped SQL*Plus spool logs.

Two successful integrated regression executions have been completed.

Recorded successful logs:

- `regression-20261221-095418-320.log`
- `regression-20261221-101607-658.log`

Both executions completed the approved regression suite successfully:

- Preflight passed.
- Goods-receipt regression passed.
- Procurement checks passed: 10.
- Inventory-ledger checks passed: 15.
- Required rollback confirmations were found.
- Integrated regression runner passed.
- No SQL*Plus SP2 errors or Oracle errors were observed in the reviewed logs.

Independent database verification after the second run confirmed:

- Goods-receipt fixture counts: all zero.
- Procurement fixture counts: both zero.
- Production fixture counts: all zero.
- Raw inventory balance: 60.
- Finished inventory balance: 101.
- Orphan receipt movements: 0.
- Orphan production issue movements: 0.
- Orphan production output movements: 0.

The independent verification confirms that regression fixtures were rolled back and the established inventory balances were preserved.

**M6.3 repeatability validation: PASSED.**

## 10. Future Testing

The current framework does not claim to provide:

- Automated concurrent-session stress testing.
- Deadlock testing.
- Performance benchmarking.
- Backup and recovery validation.
- Production deployment validation.

These activities require separate test plans and evidence.
