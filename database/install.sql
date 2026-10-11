-- Manufacturing database installation entry point.
-- Run only in a fresh, dedicated, empty target schema.
-- NEVER run against MFG_OWNER or existing MFG_DEPLOY_TEST.
-- Launch from the repository root using scripts/install.ps1.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE

SET ECHO ON
SET FEEDBACK ON
SET SERVEROUTPUT ON

PROMPT === Step 1: Creating master-data tables ===
@database/ddl/01_create_master_tables.sql

PROMPT === Step 2: Creating procurement tables ===
@database/ddl/03_create_procurement_tables.sql

PROMPT === Step 3: Installing goods-receipt quantity trigger ===
@database/triggers/trg_grl_check_order_qty.sql

PROMPT === Step 4: Creating controlled goods-receipt package ===
@database/packages/pkg_goods_receipt.sql

PROMPT === Step 5: Validating master-data tables ===
@database/ddl/02_validate_master_tables.sql

PROMPT === Step 6: Validating procurement tables and trigger ===
@database/ddl/05_validate_procurement_tables.sql

PROMPT === Step 7: Validating goods-receipt package ===
@database/ddl/06_validate_goods_receipt_package.sql

PROMPT === Manufacturing database installation completed ===
EXIT SUCCESS
