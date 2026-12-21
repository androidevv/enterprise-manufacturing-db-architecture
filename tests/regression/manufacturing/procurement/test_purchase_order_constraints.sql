
-- Milestone 6.2: Procurement constraints regression.
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only.
--
-- Positive control:
--   Create one valid purchase order and one valid purchase order line.
--
-- Negative coverage:
--   1. Duplicate PO number.
--   2. Invalid PO status.
--   3. Invalid currency code.
--   4. Nonexistent supplier.
--   5. Zero line number.
--   6. Zero ordered quantity.
--   7. Negative unit price.
--   8. Duplicate PO line number.
--   9. Nonexistent item.
--  10. Nonexistent UOM.
--
-- All fixture DML is rolled back.
-- No COMMIT or DDL is issued.
-- Oracle identity sequences may advance after rollback.

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

SET SERVEROUTPUT ON
SET VERIFY OFF
SET FEEDBACK ON
SET LINESIZE 200

PROMPT ============================================================
PROMPT M6.2 PROCUREMENT CONSTRAINTS REGRESSION
PROMPT ============================================================

DECLARE
    v_po_id          PURCHASE_ORDERS.PO_ID%TYPE;
    v_test_count     PLS_INTEGER := 0;
    v_actual_code    PLS_INTEGER;

    PROCEDURE expect_error (
        p_label          IN VARCHAR2,
        p_sql            IN VARCHAR2,
        p_expected_code  IN PLS_INTEGER
    )
    IS
    BEGIN
        BEGIN
            EXECUTE IMMEDIATE p_sql;

            RAISE_APPLICATION_ERROR(
                -20991,
                'Expected error was not raised: ' || p_label
            );
        EXCEPTION
            WHEN OTHERS THEN
                v_actual_code := SQLCODE;

                IF v_actual_code = -20991 THEN
                    RAISE;
                END IF;

                IF v_actual_code <> p_expected_code THEN
                    RAISE_APPLICATION_ERROR(
                        -20992,
                        p_label ||
                        ': expected SQLCODE ' || p_expected_code ||
                        ', received ' || v_actual_code
                    );
                END IF;

                v_test_count := v_test_count + 1;

                DBMS_OUTPUT.PUT_LINE(
                    'PASS ' || v_test_count || ': ' ||
                    p_label || ' (SQLCODE ' ||
                    v_actual_code || ')'
                );
        END;
    END expect_error;

BEGIN
    SAVEPOINT M62_PROCUREMENT_TEST_SP;

    DBMS_OUTPUT.PUT_LINE('Starting isolated procurement fixtures.');

    -- Positive control: create a valid purchase order.
    INSERT INTO PURCHASE_ORDERS (
        PO_NUMBER,
        SUPPLIER_ID,
        SITE_ID,
        ORDER_DATE,
        CURRENCY_CODE,
        STATUS
    )
    VALUES (
        'M62-PO-BASE-20261219',
        1,
        1,
        TRUNC(SYSDATE),
        'USD',
        'DRAFT'
    )
    RETURNING PO_ID INTO v_po_id;

    DBMS_OUTPUT.PUT_LINE(
        'Positive control PO created. PO_ID = ' || v_po_id
    );

    -- Positive control: create a valid PO line.
    INSERT INTO PURCHASE_ORDER_LINES (
        PO_ID,
        LINE_NUMBER,
        ITEM_ID,
        UOM_ID,
        ORDERED_QTY,
        UNIT_PRICE
    )
    VALUES (
        v_po_id,
        1,
        1,
        2,
        10,
        5
    );

    DBMS_OUTPUT.PUT_LINE(
        'Positive control PO line created.'
    );

    -- 1. Duplicate PO number.
    expect_error(
        'Duplicate PO number',
        q'[
            INSERT INTO PURCHASE_ORDERS (
                PO_NUMBER, SUPPLIER_ID, SITE_ID,
                ORDER_DATE, CURRENCY_CODE, STATUS
            )
            VALUES (
                'M62-PO-BASE-20261219', 1, 1,
                TRUNC(SYSDATE), 'USD', 'DRAFT'
            )
        ]',
        -1
    );

    -- 2. Invalid PO status.
    expect_error(
        'Invalid PO status',
        q'[
            INSERT INTO PURCHASE_ORDERS (
                PO_NUMBER, SUPPLIER_ID, SITE_ID,
                ORDER_DATE, CURRENCY_CODE, STATUS
            )
            VALUES (
                'M62-PO-INVALID-STATUS', 1, 1,
                TRUNC(SYSDATE), 'USD', 'INVALID'
            )
        ]',
        -2290
    );

    -- 3. Invalid currency code.
    expect_error(
        'Invalid currency code',
        q'[
            INSERT INTO PURCHASE_ORDERS (
                PO_NUMBER, SUPPLIER_ID, SITE_ID,
                ORDER_DATE, CURRENCY_CODE, STATUS
            )
            VALUES (
                'M62-PO-INVALID-CURRENCY', 1, 1,
                TRUNC(SYSDATE), 'US1', 'DRAFT'
            )
        ]',
        -2290
    );

    -- 4. Nonexistent supplier.
    expect_error(
        'Nonexistent supplier',
        q'[
            INSERT INTO PURCHASE_ORDERS (
                PO_NUMBER, SUPPLIER_ID, SITE_ID,
                ORDER_DATE, CURRENCY_CODE, STATUS
            )
            VALUES (
                'M62-PO-INVALID-SUPPLIER', 999999, 1,
                TRUNC(SYSDATE), 'USD', 'DRAFT'
            )
        ]',
        -2291
    );

    -- 5. Zero line number.
    expect_error(
        'Zero PO line number',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 0, 1, 2, 1, 1)',
        -2290
    );

    -- 6. Zero ordered quantity.
    expect_error(
        'Zero ordered quantity',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 2, 1, 2, 0, 1)',
        -2290
    );

    -- 7. Negative unit price.
    expect_error(
        'Negative unit price',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 2, 1, 2, 1, -1)',
        -2290
    );

    -- 8. Duplicate PO line number.
    expect_error(
        'Duplicate PO line number',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 1, 1, 2, 1, 1)',
        -1
    );

    -- 9. Nonexistent item.
    expect_error(
        'Nonexistent item',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 2, 999999, 2, 1, 1)',
        -2291
    );

    -- 10. Nonexistent UOM.
    expect_error(
        'Nonexistent UOM',
        'INSERT INTO PURCHASE_ORDER_LINES ' ||
        '(PO_ID, LINE_NUMBER, ITEM_ID, UOM_ID, ORDERED_QTY, UNIT_PRICE) ' ||
        'VALUES (' || v_po_id || ', 2, 1, 999999, 1, 1)',
        -2291
    );

    IF v_test_count <> 10 THEN
        RAISE_APPLICATION_ERROR(
            -20993,
            'Unexpected procurement test count: ' || v_test_count
        );
    END IF;

    ROLLBACK TO M62_PROCUREMENT_TEST_SP;

    DBMS_OUTPUT.PUT_LINE('PROCUREMENT CHECKS PASSED: ' || v_test_count);
    DBMS_OUTPUT.PUT_LINE('All test fixture DML rolled back successfully.');
    DBMS_OUTPUT.PUT_LINE('No COMMIT was issued.');

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO M62_PROCUREMENT_TEST_SP;
        DBMS_OUTPUT.PUT_LINE('PROCUREMENT REGRESSION FAILED: ' || SQLERRM);
        RAISE;
END;
/

PROMPT ============================================================
PROMPT M6.2 PROCUREMENT REGRESSION COMPLETED
PROMPT ============================================================