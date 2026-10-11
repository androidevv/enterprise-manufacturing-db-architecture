-- Validate the controlled goods-receipt package.
-- Run in the intended deployment schema.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE
SET SERVEROUTPUT ON

DECLARE
    l_spec_count PLS_INTEGER;
    l_body_count PLS_INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO l_spec_count
      FROM USER_OBJECTS
     WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT'
       AND OBJECT_TYPE = 'PACKAGE'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO l_body_count
      FROM USER_OBJECTS
     WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT'
       AND OBJECT_TYPE = 'PACKAGE BODY'
       AND STATUS = 'VALID';

    DBMS_OUTPUT.PUT_LINE(
        'Valid package specifications: ' || l_spec_count || ' / 1'
    );
    DBMS_OUTPUT.PUT_LINE(
        'Valid package bodies: ' || l_body_count || ' / 1'
    );

    IF l_spec_count <> 1 OR l_body_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20051,
            'Goods-receipt package validation failed.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE('GOODS-RECEIPT PACKAGE VALIDATION PASSED');
END;
/
