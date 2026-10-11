-- Master-data validation entry point.
-- Run as MFG_OWNER against FREEPDB1.
-- Read-only: does not modify application data or schema objects.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE

SET SERVEROUTPUT ON
SET VERIFY OFF
SET FEEDBACK ON
SET PAGESIZE 100
SET LINESIZE 180

PROMPT
PROMPT === 1. Master-data schema validation ===
@database/ddl/02_validate_master_tables.sql

PROMPT
PROMPT === 2. Master-data row counts ===

SELECT 'COMPANIES' AS table_name, COUNT(*) AS row_count FROM COMPANIES
UNION ALL
SELECT 'CUSTOMERS', COUNT(*) FROM CUSTOMERS
UNION ALL
SELECT 'ITEMS', COUNT(*) FROM ITEMS
UNION ALL
SELECT 'SITES', COUNT(*) FROM SITES
UNION ALL
SELECT 'SUPPLIERS', COUNT(*) FROM SUPPLIERS
UNION ALL
SELECT 'UOMS', COUNT(*) FROM UOMS
UNION ALL
SELECT 'WAREHOUSES', COUNT(*) FROM WAREHOUSES
ORDER BY 1;

PROMPT
PROMPT === 3. Foreign-key relationship and status validation ===

DECLARE
    l_fk_count        PLS_INTEGER;
    l_enabled_count   PLS_INTEGER;
    l_validated_count PLS_INTEGER;
BEGIN
    SELECT COUNT(*),
           NVL(SUM(CASE WHEN fk.status = 'ENABLED'
                        THEN 1 ELSE 0 END), 0),
           NVL(SUM(CASE WHEN fk.validated = 'VALIDATED'
                        THEN 1 ELSE 0 END), 0)
      INTO l_fk_count, l_enabled_count, l_validated_count
      FROM USER_CONSTRAINTS fk
      JOIN USER_CONS_COLUMNS child_col
        ON child_col.constraint_name = fk.constraint_name
       AND child_col.table_name = fk.table_name
      JOIN USER_CONSTRAINTS pk
        ON pk.constraint_name = fk.r_constraint_name
       AND pk.constraint_type IN ('P', 'U')
      JOIN USER_CONS_COLUMNS parent_col
        ON parent_col.constraint_name = pk.constraint_name
       AND parent_col.table_name = pk.table_name
       AND parent_col.position = child_col.position
     WHERE fk.constraint_type = 'R'
       AND (
            (fk.table_name = 'SITES'
             AND child_col.column_name = 'COMPANY_ID'
             AND pk.table_name = 'COMPANIES'
             AND parent_col.column_name = 'COMPANY_ID')
         OR (fk.table_name = 'WAREHOUSES'
             AND child_col.column_name = 'SITE_ID'
             AND pk.table_name = 'SITES'
             AND parent_col.column_name = 'SITE_ID')
         OR (fk.table_name = 'ITEMS'
             AND child_col.column_name = 'UOM_ID'
             AND pk.table_name = 'UOMS'
             AND parent_col.column_name = 'UOM_ID')
       );

    DBMS_OUTPUT.PUT_LINE('Expected FK mappings found: ' || l_fk_count);
    DBMS_OUTPUT.PUT_LINE('Enabled FK mappings: ' || l_enabled_count);
    DBMS_OUTPUT.PUT_LINE('Validated FK mappings: ' || l_validated_count);

    IF l_fk_count <> 3
       OR l_enabled_count <> 3
       OR l_validated_count <> 3
    THEN
        RAISE_APPLICATION_ERROR(
            -20002,
            'Foreign-key mapping, enabled status, or validation check failed.'
        );
    END IF;
END;
/

PROMPT
PROMPT === 4. Foreign-key relationship details ===

SELECT fk.table_name,
       child_col.column_name,
       pk.table_name AS parent_table,
       parent_col.column_name AS parent_column,
       fk.status,
       fk.validated
  FROM USER_CONSTRAINTS fk
  JOIN USER_CONS_COLUMNS child_col
    ON child_col.constraint_name = fk.constraint_name
   AND child_col.table_name = fk.table_name
  JOIN USER_CONSTRAINTS pk
    ON pk.constraint_name = fk.r_constraint_name
   AND pk.constraint_type IN ('P', 'U')
  JOIN USER_CONS_COLUMNS parent_col
    ON parent_col.constraint_name = pk.constraint_name
   AND parent_col.table_name = pk.table_name
   AND parent_col.position = child_col.position
 WHERE fk.constraint_type = 'R'
   AND (
        (fk.table_name = 'SITES'
         AND child_col.column_name = 'COMPANY_ID'
         AND pk.table_name = 'COMPANIES'
         AND parent_col.column_name = 'COMPANY_ID')
     OR (fk.table_name = 'WAREHOUSES'
         AND child_col.column_name = 'SITE_ID'
         AND pk.table_name = 'SITES'
         AND parent_col.column_name = 'SITE_ID')
     OR (fk.table_name = 'ITEMS'
         AND child_col.column_name = 'UOM_ID'
         AND pk.table_name = 'UOMS'
         AND parent_col.column_name = 'UOM_ID')
   )
 ORDER BY fk.table_name;

PROMPT
PROMPT === 5. Orphan-record validation ===

DECLARE
    l_site_orphans      PLS_INTEGER;
    l_warehouse_orphans PLS_INTEGER;
    l_item_orphans      PLS_INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO l_site_orphans
      FROM SITES c
     WHERE c.COMPANY_ID IS NOT NULL
       AND NOT EXISTS (
           SELECT 1 FROM COMPANIES p
            WHERE p.COMPANY_ID = c.COMPANY_ID
       );

    SELECT COUNT(*)
      INTO l_warehouse_orphans
      FROM WAREHOUSES c
     WHERE c.SITE_ID IS NOT NULL
       AND NOT EXISTS (
           SELECT 1 FROM SITES p
            WHERE p.SITE_ID = c.SITE_ID
       );

    SELECT COUNT(*)
      INTO l_item_orphans
      FROM ITEMS c
     WHERE c.UOM_ID IS NOT NULL
       AND NOT EXISTS (
           SELECT 1 FROM UOMS p
            WHERE p.UOM_ID = c.UOM_ID
       );

    DBMS_OUTPUT.PUT_LINE('SITES -> COMPANIES orphans: ' || l_site_orphans);
    DBMS_OUTPUT.PUT_LINE('WAREHOUSES -> SITES orphans: ' || l_warehouse_orphans);
    DBMS_OUTPUT.PUT_LINE('ITEMS -> UOMS orphans: ' || l_item_orphans);

    IF l_site_orphans <> 0
       OR l_warehouse_orphans <> 0
       OR l_item_orphans <> 0
    THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Orphan-record validation failed.'
        );
    END IF;
END;
/

PROMPT
PROMPT === MASTER-DATA VALIDATION PASSED ===
EXIT SUCCESS
