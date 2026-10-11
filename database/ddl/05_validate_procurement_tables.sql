
-- Validate procurement tables, constraints, trigger, and receipt package.
-- Run in the intended deployment schema.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE
SET SERVEROUTPUT ON
SET FEEDBACK ON

DECLARE
    l_tables       PLS_INTEGER;
    l_pks          PLS_INTEGER;
    l_fks          PLS_INTEGER;
    l_checks       PLS_INTEGER;
    l_trigger      PLS_INTEGER;
    l_package_spec PLS_INTEGER;
    l_package_body PLS_INTEGER;
    l_invalid      PLS_INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO l_tables
      FROM USER_TABLES
     WHERE TABLE_NAME IN (
        'PURCHASE_ORDERS',
        'PURCHASE_ORDER_LINES',
        'GOODS_RECEIPTS',
        'GOODS_RECEIPT_LINES'
     );

    SELECT COUNT(*)
      INTO l_pks
      FROM USER_CONSTRAINTS
     WHERE CONSTRAINT_TYPE = 'P'
       AND TABLE_NAME IN (
        'PURCHASE_ORDERS',
        'PURCHASE_ORDER_LINES',
        'GOODS_RECEIPTS',
        'GOODS_RECEIPT_LINES'
     );

    SELECT COUNT(*)
      INTO l_fks
      FROM USER_CONSTRAINTS
     WHERE CONSTRAINT_TYPE = 'R'
       AND TABLE_NAME IN (
        'PURCHASE_ORDERS',
        'PURCHASE_ORDER_LINES',
        'GOODS_RECEIPTS',
        'GOODS_RECEIPT_LINES'
     );

    SELECT COUNT(*)
      INTO l_checks
      FROM USER_CONSTRAINTS
     WHERE CONSTRAINT_TYPE = 'C'
       AND CONSTRAINT_NAME LIKE 'CK\_%' ESCAPE '\'
       AND TABLE_NAME IN (
        'PURCHASE_ORDERS',
        'PURCHASE_ORDER_LINES',
        'GOODS_RECEIPTS',
        'GOODS_RECEIPT_LINES'
     );

    SELECT COUNT(*)
      INTO l_trigger
      FROM USER_TRIGGERS
     WHERE TRIGGER_NAME = 'TRG_GRL_CHECK_ORDER_QTY'
       AND STATUS = 'ENABLED'
       AND TRIGGER_TYPE LIKE '%COMPOUND%';

    SELECT COUNT(*)
      INTO l_package_spec
      FROM USER_OBJECTS
     WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT'
       AND OBJECT_TYPE = 'PACKAGE'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO l_package_body
      FROM USER_OBJECTS
     WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT'
       AND OBJECT_TYPE = 'PACKAGE BODY'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO l_invalid
      FROM USER_OBJECTS
     WHERE OBJECT_NAME IN (
        'TRG_GRL_CHECK_ORDER_QTY',
        'PKG_GOODS_RECEIPT'
     )
       AND STATUS <> 'VALID';

    DBMS_OUTPUT.PUT_LINE('Procurement tables: ' || l_tables || ' / 4');
    DBMS_OUTPUT.PUT_LINE('Primary keys: ' || l_pks || ' / 4');
    DBMS_OUTPUT.PUT_LINE('Foreign keys: ' || l_fks || ' / 9');
    DBMS_OUTPUT.PUT_LINE('Named business checks: ' || l_checks || ' / 7');
    DBMS_OUTPUT.PUT_LINE('Enabled compound trigger: ' || l_trigger);
    DBMS_OUTPUT.PUT_LINE('Valid package specification: ' || l_package_spec);
    DBMS_OUTPUT.PUT_LINE('Valid package body: ' || l_package_body);
    DBMS_OUTPUT.PUT_LINE('Invalid trigger/package objects: ' || l_invalid);

    IF l_tables <> 4
       OR l_pks <> 4
       OR l_fks <> 9
       OR l_checks <> 7
       OR l_trigger <> 1
       OR l_package_spec <> 1
       OR l_package_body <> 1
       OR l_invalid <> 0
    THEN
        RAISE_APPLICATION_ERROR(
            -20031,
            'Procurement schema validation failed.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE('PROCUREMENT VALIDATION PASSED');
END;
/
