
-- Milestone 6: Goods receipt posting regression test.
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only.
--
-- Creates isolated test fixtures using existing master records.
-- No COMMIT is issued. All fixture DML is rolled back.
-- Identity sequences may advance; this is expected Oracle behavior.

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE

SET SERVEROUTPUT ON
SET VERIFY OFF
SET FEEDBACK ON
SET PAGESIZE 100
SET LINESIZE 180

PROMPT ============================================================
PROMPT M6 GOODS RECEIPT POSTING REGRESSION
PROMPT ============================================================

-- Safety guard.
DECLARE
    l_user VARCHAR2(128);
    l_con  VARCHAR2(128);
BEGIN
    l_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_con  := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF l_user <> 'MFG_DEPLOY_TEST' OR l_con <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(
            -20611,
            'Wrong connection. Required: MFG_DEPLOY_TEST / FREEPDB1.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE('Connection guard passed.');
END;
/

DECLARE
    l_supplier_id   SUPPLIERS.SUPPLIER_ID%TYPE;
    l_site_id       SITES.SITE_ID%TYPE;
    l_item_id       ITEMS.ITEM_ID%TYPE;
    l_uom_id        ITEMS.UOM_ID%TYPE;
    l_warehouse_id  WAREHOUSES.WAREHOUSE_ID%TYPE;

    l_po_id         PURCHASE_ORDERS.PO_ID%TYPE;
    l_po_line_id    PURCHASE_ORDER_LINES.PO_LINE_ID%TYPE;

    l_empty_receipt_id GOODS_RECEIPTS.RECEIPT_ID%TYPE;
    l_valid_receipt_id GOODS_RECEIPTS.RECEIPT_ID%TYPE;
    l_extra_receipt_id GOODS_RECEIPTS.RECEIPT_ID%TYPE;

    l_receipt_line_id GOODS_RECEIPT_LINES.RECEIPT_LINE_ID%TYPE;
    l_inspection_id   QUALITY_INSPECTIONS.INSPECTION_ID%TYPE;

    l_suffix       VARCHAR2(30);
    l_count        PLS_INTEGER;
    l_qty          NUMBER;
    l_status       GOODS_RECEIPTS.STATUS%TYPE;

BEGIN
    SAVEPOINT M6_GR_REGRESSION_SP;

    DBMS_OUTPUT.PUT_LINE('Starting isolated fixture setup.');

    -- Resolve existing master records by business keys.
    SELECT SUPPLIER_ID
      INTO l_supplier_id
      FROM SUPPLIERS
     WHERE SUPPLIER_CODE = 'TESTSUP';

    SELECT SITE_ID
      INTO l_site_id
      FROM SITES
     WHERE SITE_CODE = 'TESTSITE';

    SELECT ITEM_ID, UOM_ID
      INTO l_item_id, l_uom_id
      FROM ITEMS
     WHERE ITEM_CODE = 'TEST-RAW-001';

    SELECT WAREHOUSE_ID
      INTO l_warehouse_id
      FROM WAREHOUSES
     WHERE WAREHOUSE_CODE = 'TESTWH'
       AND SITE_ID = l_site_id;

    l_suffix := TO_CHAR(
        SYSTIMESTAMP,
        'YYYYMMDDHH24MISSFF3'
    );

    -- Create an isolated purchase order.
    INSERT INTO PURCHASE_ORDERS (
        PO_NUMBER,
        SUPPLIER_ID,
        SITE_ID,
        ORDER_DATE,
        CURRENCY_CODE,
        STATUS
    )
    VALUES (
        'M6GR-PO-' || l_suffix,
        l_supplier_id,
        l_site_id,
        TRUNC(SYSDATE),
        'USD',
        'DRAFT'
    )
    RETURNING PO_ID INTO l_po_id;

    INSERT INTO PURCHASE_ORDER_LINES (
        PO_ID,
        LINE_NUMBER,
        ITEM_ID,
        UOM_ID,
        ORDERED_QTY,
        UNIT_PRICE
    )
    VALUES (
        l_po_id,
        1,
        l_item_id,
        l_uom_id,
        10,
        1
    )
    RETURNING PO_LINE_ID INTO l_po_line_id;

    DBMS_OUTPUT.PUT_LINE('Temporary purchase order created.');

    -- Receipt A: empty draft receipt.
    INSERT INTO GOODS_RECEIPTS (
        RECEIPT_NUMBER,
        PO_ID,
        WAREHOUSE_ID,
        RECEIPT_DATE,
        STATUS
    )
    VALUES (
        'M6GR-RC-A-' || l_suffix,
        l_po_id,
        l_warehouse_id,
        TRUNC(SYSDATE),
        'DRAFT'
    )
    RETURNING RECEIPT_ID INTO l_empty_receipt_id;

    -- TEST 1: Draft purchase order must not accept posting.
    BEGIN
        PKG_GOODS_RECEIPT_POSTING.POST_RECEIPT(
            l_empty_receipt_id
        );

        RAISE_APPLICATION_ERROR(
            -20991,
            'TEST 1 FAILED: Draft PO was accepted.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20052 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 1: Draft PO rejected (-20052).'
            );
    END;

    -- Approve only the isolated test PO.
    -- This is fixture setup, not a production approval workflow.
    UPDATE PURCHASE_ORDERS
       SET STATUS = 'APPROVED'
     WHERE PO_ID = l_po_id;

    -- TEST 2: Empty receipt must not be posted.
    BEGIN
        PKG_GOODS_RECEIPT_POSTING.POST_RECEIPT(
            l_empty_receipt_id
        );

        RAISE_APPLICATION_ERROR(
            -20992,
            'TEST 2 FAILED: Empty receipt was accepted.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20053 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 2: Empty receipt rejected (-20053).'
            );
    END;

    -- Make receipt A cancelled for status validation.
    UPDATE GOODS_RECEIPTS
       SET STATUS = 'CANCELLED'
     WHERE RECEIPT_ID = l_empty_receipt_id;

    -- TEST 3: Cancelled receipt must not be posted.
    BEGIN
        PKG_GOODS_RECEIPT_POSTING.POST_RECEIPT(
            l_empty_receipt_id
        );

        RAISE_APPLICATION_ERROR(
            -20993,
            'TEST 3 FAILED: Cancelled receipt was accepted.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20051 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 3: Cancelled receipt rejected (-20051).'
            );
    END;

    -- TEST 4: Cannot add lines to a cancelled receipt.
    BEGIN
        PKG_GOODS_RECEIPT.ADD_RECEIPT_LINE(
            l_empty_receipt_id,
            l_po_id,
            l_po_line_id,
            1
        );

        RAISE_APPLICATION_ERROR(
            -20994,
            'TEST 4 FAILED: Line added to cancelled receipt.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20043 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 4: Cancelled receipt line rejected (-20043).'
            );
    END;

    -- Receipt B: valid draft receipt.
    INSERT INTO GOODS_RECEIPTS (
        RECEIPT_NUMBER,
        PO_ID,
        WAREHOUSE_ID,
        RECEIPT_DATE,
        STATUS
    )
    VALUES (
        'M6GR-RC-B-' || l_suffix,
        l_po_id,
        l_warehouse_id,
        TRUNC(SYSDATE),
        'DRAFT'
    )
    RETURNING RECEIPT_ID INTO l_valid_receipt_id;

    -- Add the full ordered quantity.
    PKG_GOODS_RECEIPT.ADD_RECEIPT_LINE(
        l_valid_receipt_id,
        l_po_id,
        l_po_line_id,
        10
    );

    SELECT RECEIPT_LINE_ID
      INTO l_receipt_line_id
      FROM GOODS_RECEIPT_LINES
     WHERE RECEIPT_ID = l_valid_receipt_id;

    DBMS_OUTPUT.PUT_LINE(
        'Valid receipt line created: quantity 10.'
    );

    -- Receipt C: attempt to exceed the PO line balance.
    INSERT INTO GOODS_RECEIPTS (
        RECEIPT_NUMBER,
        PO_ID,
        WAREHOUSE_ID,
        RECEIPT_DATE,
        STATUS
    )
    VALUES (
        'M6GR-RC-C-' || l_suffix,
        l_po_id,
        l_warehouse_id,
        TRUNC(SYSDATE),
        'DRAFT'
    )
    RETURNING RECEIPT_ID INTO l_extra_receipt_id;

    -- TEST 5: Package API must reject cumulative over-receipt.
    BEGIN
        PKG_GOODS_RECEIPT.ADD_RECEIPT_LINE(
            l_extra_receipt_id,
            l_po_id,
            l_po_line_id,
            1
        );

        RAISE_APPLICATION_ERROR(
            -20995,
            'TEST 5 FAILED: Over-receipt was accepted.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20044 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 5: Over-receipt rejected (-20044).'
            );
    END;

    -- TEST 6: Posting must be blocked without a passing inspection.
    BEGIN
        PKG_GOODS_RECEIPT_POSTING.POST_RECEIPT(
            l_valid_receipt_id
        );

        RAISE_APPLICATION_ERROR(
            -20996,
            'TEST 6 FAILED: Receipt posted without quality PASS.'
        );
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -20057 THEN
                RAISE;
            END IF;

            DBMS_OUTPUT.PUT_LINE(
                'PASS 6: Missing quality PASS rejected (-20057).'
            );
    END;

    -- Create the incoming inspection through the supported API.
    PKG_QUALITY_INSPECTION.CREATE_INCOMING_INSPECTION(
        l_receipt_line_id,
        10,
        l_inspection_id
    );

    -- Record PASS through the supported quality API.
    PKG_QUALITY_INSPECTION.RECORD_RESULT(
        l_inspection_id,
        'PASS'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Incoming inspection created and PASS recorded.'
    );

    -- TEST 7: Valid receipt should now post successfully.
    PKG_GOODS_RECEIPT_POSTING.POST_RECEIPT(
        l_valid_receipt_id
    );

    SELECT STATUS
      INTO l_status
      FROM GOODS_RECEIPTS
     WHERE RECEIPT_ID = l_valid_receipt_id;

    IF l_status <> 'POSTED' THEN
        RAISE_APPLICATION_ERROR(
            -20997,
            'TEST 7 FAILED: Receipt status is not POSTED.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'PASS 7: Valid receipt successfully posted.'
    );

    -- TEST 8: Verify exactly one matching receipt movement.
    SELECT COUNT(*)
      INTO l_count
      FROM INVENTORY_MOVEMENTS
     WHERE SOURCE_RECEIPT_LINE_ID = l_receipt_line_id
       AND MOVEMENT_TYPE = 'RECEIPT';

    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20998,
            'TEST 8 FAILED: Expected exactly one receipt movement.'
        );
    END IF;

    SELECT QUANTITY
      INTO l_qty
      FROM INVENTORY_MOVEMENTS
     WHERE SOURCE_RECEIPT_LINE_ID = l_receipt_line_id
       AND MOVEMENT_TYPE = 'RECEIPT';

    IF l_qty <> 10 THEN
        RAISE_APPLICATION_ERROR(
            -20999,
            'TEST 8 FAILED: Inventory movement quantity mismatch.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'PASS 8: One inventory movement created; quantity = 10.'
    );

    -- Roll back all test fixture records and business changes.
    ROLLBACK TO M6_GR_REGRESSION_SP;

    DBMS_OUTPUT.PUT_LINE(
        'ROLLBACK PASSED: All test fixture DML was undone.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'M6 GOODS RECEIPT POSTING REGRESSION PASSED.'
    );

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO M6_GR_REGRESSION_SP;
        DBMS_OUTPUT.PUT_LINE(
            'REGRESSION FAILED: ' || SQLERRM
        );
        RAISE;
END;
/

-- Exit is managed by the regression runner.
