# Fresh-Install Deployment Validation

## Environment

- Database: Oracle AI Database 26ai Free
- PDB/service: FREEPDB1
- Fresh-install test schema: MFG_INSTALL_TEST2
- Functional-test schema: MFG_INSTALL_TEST
- Installation entry point: `database/install.sql`
- PowerShell launcher: `scripts/install.ps1`

## Deployment Result

**Status: PASSED**

The installer was executed against a dedicated test schema. The existing `MFG_OWNER` and `MFG_DEPLOY_TEST` schemas were preserved.

### Installed Object Counts

| Object type | Expected | Actual | Result |
|---|---:|---:|---|
| Master-data tables | 7 | 7 | PASS |
| Procurement tables | 4 | 4 | PASS |
| Total tables | 11 | 11 | PASS |
| Indexes | 23 | 23 | PASS |
| Sequences | 11 | 11 | PASS |
| Trigger | 1 | 1 | PASS |
| Package specification | 1 | 1 | PASS |
| Package body | 1 | 1 | PASS |

The goods-receipt trigger, package specification, and package body were independently verified as `VALID`.

## Structural Validation

### Master Data

| Object or rule | Expected | Actual | Result |
|---|---:|---:|---|
| Master-data tables | 7 | 7 | PASS |
| Primary keys | 7 | 7 | PASS |
| Unique constraints | 7 | 7 | PASS |
| Foreign keys | 3 | 3 | PASS |
| ITEM_TYPE check constraint | 1 | 1 | PASS |

Validation output: `VALIDATION PASSED`

### Procurement

| Object or rule | Expected | Actual | Result |
|---|---:|---:|---|
| Procurement tables | 4 | 4 | PASS |
| Primary keys | 4 | 4 | PASS |
| Foreign keys | 9 | 9 | PASS |
| Named business checks | 7 | 7 | PASS |
| Enabled compound trigger | 1 | 1 | PASS |
| Valid package specification | 1 | 1 | PASS |
| Valid package body | 1 | 1 | PASS |
| Invalid trigger/package objects | 0 | 0 | PASS |

Validation output: `PROCUREMENT VALIDATION PASSED`

The separate goods-receipt package validator also passed.

## Functional Test Evidence

Functional tests were executed in `MFG_INSTALL_TEST`. The purchase-order line had an ordered quantity of 100 units.

| Test | Expected result | Observed result |
|---|---|---|
| Receive 40 units | Accepted | PASS |
| Receive another 61 units | Rejected as over-receipt | PASS |
| Check cumulative received quantity | Remains 40 | PASS |

The package rejected the over-receipt with `ORA-20044`. The stored total remained 40 units.

## Reproduction

From the repository root, run:

```powershell
.\scripts\install.ps1 -Connection "MFG_INSTALL_TEST2@localhost:1521/FREEPDB1"
```

Use a fresh, empty, dedicated schema for each installation test. Supply the test account password securely when prompted.

## Deployment Files

- `database/install.sql`
- `scripts/install.ps1`
- `database/ddl/01_create_master_tables.sql`
- `database/ddl/02_validate_master_tables.sql`
- `database/ddl/03_create_procurement_tables.sql`
- `database/ddl/05_validate_procurement_tables.sql`
- `database/ddl/06_validate_goods_receipt_package.sql`
- `database/triggers/trg_grl_check_order_qty.sql`
- `database/packages/pkg_goods_receipt.sql`

## Scope and Limitations

These results establish successful object creation, structural validation, and selected goods-receipt business-rule behavior.

They do not establish concurrency safety under simultaneous receipts, least-privilege application security, performance, an upgrade/migration strategy, or backup and recovery.

The installer is intended for a fresh, dedicated schema. It is not a migration or upgrade script. The existing `MFG_OWNER` and `MFG_DEPLOY_TEST` schemas were preserved.