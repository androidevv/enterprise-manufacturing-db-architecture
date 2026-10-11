
-- Manufacturing database installation entry point.
-- Run only in a dedicated, empty target schema.
-- NEVER run against the populated MFG_OWNER or existing MFG_DEPLOY_TEST schema.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE

SET ECHO ON
SET FEEDBACK ON
SET SERVEROUTPUT ON

PROMPT === Step 1: Creating master-data tables ===
@@ddl\01_create_master_tables.sql

PROMPT === Step 2: Creating procurement tables ===
@@ddl\03_create_procurement_tables.sql

PROMPT === Step 3: Installing goods-receipt quantity trigger ===
@@triggers\trg_grl_check_order_qty.sql

PROMPT === Step 4: Creating controlled goods-receipt package ===
@@packages\pkg_goods_receipt.sql

PROMPT === Step 5: Validating master-data tables ===
@@ddl\02_validate_master_tables.sql

PROMPT === Step 6: Validating procurement tables and trigger ===
@@ddl\05_validate_procurement_tables.sql

PROMPT === Step 7: Validating goods-receipt package ===
@@ddl\06_validate_goods_receipt_package.sql

PROMPT === Manufacturing database installation completed ===
EXIT SUCCESS
