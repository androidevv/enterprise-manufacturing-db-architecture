# Master-Data Relationship Validation

## 1. Environment

- **Database:** Oracle AI Database 26ai Free
- **Service:** `FREEPDB1`
- **Schema:** `MFG_OWNER`
- **Validation method:** Read-only Oracle data dictionary and SQL queries

## 2. Foreign-Key Validation

Three foreign-key relationships were inspected through `USER_CONSTRAINTS` and `USER_CONS_COLUMNS`.

| Child table | Child column | Parent table | Parent column | Status |
|---|---|---|---|---|
| ITEMS | UOM_ID | UOMS | UOM_ID | ENABLED / VALIDATED |
| SITES | COMPANY_ID | COMPANIES | COMPANY_ID | ENABLED / VALIDATED |
| WAREHOUSES | SITE_ID | SITES | SITE_ID | ENABLED / VALIDATED |

All three relationships reference the expected parent columns. The database reports every foreign key as enabled and validated.

## 3. Master-Data Row Counts

| Table | Observed rows |
|---|---:|
| COMPANIES | 1 |
| CUSTOMERS | 1 |
| ITEMS | 2 |
| SITES | 1 |
| SUPPLIERS | 1 |
| UOMS | 2 |
| WAREHOUSES | 2 |
| **Total** | **10** |

The observed counts match the existing master-data validation baseline.

## 4. Orphan-Record Checks

| Relationship | Orphan records |
|---|---:|
| SITES -> COMPANIES | 0 |
| WAREHOUSES -> SITES | 0 |
| ITEMS -> UOMS | 0 |
| **Total** | **0** |

Each check used a read-only query to identify child rows with a non-null foreign-key value for which no matching parent row exists.

## 5. Conclusion

The validation confirms that:

- All three expected master-data foreign keys exist.
- All three foreign keys are enabled and validated.
- The seven master-data tables contain 10 rows, matching the documented baseline.
- No orphan records were found in the three tested relationships.

**Result: PASS for the checks performed.**

## 6. Scope and Limitations

This is a point-in-time validation of the existing MFG_OWNER schema. It does not establish concurrency safety, authorization controls, performance, deployment repeatability, backup/recovery readiness, or the absence of every possible data-quality issue. Future changes should be followed by rerunning the relevant validation queries.

## 7. Unified Validation Entry Point

The master-data checks can be executed through a single SQL*Plus entry point:

`tests/sql/run_master_data_validation.sql`

The script consolidates the following checks:

1. Existing master-table schema validation using `database/ddl/02_validate_master_tables.sql`.
2. Row counts for all seven master-data tables.
3. Verification of the three expected foreign-key mappings, including enabled and validated status.
4. Read-only orphan-record checks for the three foreign-key relationships.

### Execution

Run the command from the repository root using the `MFG_OWNER` account connected to `FREEPDB1`:

```powershell
sqlplus -L MFG_OWNER@localhost:1521/FREEPDB1 "@C:\AI-Engineer\enterprise-manufacturing-db-architecture\tests\sql\run_master_data_validation.sql"
```

Enter the database password when prompted. The entry point is intended to be read-only and terminates with an error if a checked validation fails.

### Validation Result

The entry point completed successfully and printed:

`=== MASTER-DATA VALIDATION PASSED ===`

The observed schema counts, row counts, foreign-key mappings, and orphan checks matched the expected results documented above.

### Version-Control Evidence

- **Commit:** `88efc10`
- **Commit message:** `Add unified master-data validation entry point`
- **Script:** `tests/sql/run_master_data_validation.sql`

The commit was verified locally. This records local Git evidence; it does not imply that the change has been pushed to GitHub.
