-- Controlled goods receipt posting API.
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only.
-- The procedure never commits the caller's transaction.
-- Reserved savepoint name: GR_POST_RECEIPT_SP.

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE
SET ECHO ON
SET FEEDBACK ON
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON

DECLARE
    l_user      VARCHAR2(128);
    l_container VARCHAR2(128);
BEGIN
    l_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_container := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF l_user <> 'MFG_DEPLOY_TEST'
       OR l_container <> 'FREEPDB1'
    THEN
        RAISE_APPLICATION_ERROR(
            -20060,
            'Safety stop: run only as MFG_DEPLOY_TEST in FREEPDB1.'
        );
    END IF;
END;
/

CREATE OR REPLACE PACKAGE PKG_GOODS_RECEIPT_POSTING AS
    PROCEDURE POST_RECEIPT (
        p_receipt_id IN GOODS_RECEIPTS.RECEIPT_ID%TYPE
    );
END PKG_GOODS_RECEIPT_POSTING;
/

CREATE OR REPLACE PACKAGE BODY PKG_GOODS_RECEIPT_POSTING AS

    PROCEDURE POST_RECEIPT (
        p_receipt_id IN GOODS_RECEIPTS.RECEIPT_ID%TYPE
    )
    IS
        l_po_id          GOODS_RECEIPTS.PO_ID%TYPE;
        l_receipt_status GOODS_RECEIPTS.STATUS%TYPE;
        l_po_status      PURCHASE_ORDERS.STATUS%TYPE;
        l_ordered_qty    PURCHASE_ORDER_LINES.ORDERED_QTY%TYPE;
        l_received_qty   NUMBER;
        l_line_count     PLS_INTEGER;
        l_movement_count PLS_INTEGER;
        l_quality_exception_count PLS_INTEGER;
    BEGIN
        SAVEPOINT GR_POST_RECEIPT_SP;

                -- Read the PO ID before acquiring locks.
        SELECT PO_ID
          INTO l_po_id
          FROM GOODS_RECEIPTS
         WHERE RECEIPT_ID = p_receipt_id;

        -- Lock PO lines in deterministic order, matching the receipt-line API.
        FOR r IN (
            SELECT DISTINCT PO_ID, PO_LINE_ID
              FROM GOODS_RECEIPT_LINES
             WHERE RECEIPT_ID = p_receipt_id
             ORDER BY PO_ID, PO_LINE_ID
        )
        LOOP
            SELECT ORDERED_QTY
              INTO l_ordered_qty
              FROM PURCHASE_ORDER_LINES
             WHERE PO_ID = r.PO_ID
               AND PO_LINE_ID = r.PO_LINE_ID
             FOR UPDATE;
        END LOOP;

        -- Lock the PO header and validate its status.
        SELECT STATUS
          INTO l_po_status
          FROM PURCHASE_ORDERS
         WHERE PO_ID = l_po_id
         FOR UPDATE;

        IF l_po_status IS NULL
           OR l_po_status NOT IN ('APPROVED', 'PARTIALLY_RECEIVED')
        THEN
            RAISE_APPLICATION_ERROR(
                -20052,
                'Purchase order must be APPROVED or PARTIALLY_RECEIVED.'
            );
        END IF;

        -- Lock and validate the receipt header.
        SELECT PO_ID, STATUS
          INTO l_po_id, l_receipt_status
          FROM GOODS_RECEIPTS
         WHERE RECEIPT_ID = p_receipt_id
         FOR UPDATE;

        IF l_receipt_status IS NULL
           OR l_receipt_status <> 'DRAFT'
        THEN
            RAISE_APPLICATION_ERROR(
                -20051,
                'Only DRAFT receipts can be posted.'
            );
        END IF;

        SELECT COUNT(*)
          INTO l_line_count
          FROM GOODS_RECEIPT_LINES
         WHERE RECEIPT_ID = p_receipt_id;

        IF l_line_count = 0 THEN
            RAISE_APPLICATION_ERROR(
                -20053,
                'Cannot post a receipt with no lines.'
            );
        END IF;

        -- Revalidate cumulative received quantities while the PO lines
        -- are locked. Reject over-receipt before creating ledger rows.
        FOR r IN (
            SELECT DISTINCT PO_ID, PO_LINE_ID
              FROM GOODS_RECEIPT_LINES
             WHERE RECEIPT_ID = p_receipt_id
             ORDER BY PO_ID, PO_LINE_ID
        )
        LOOP
            SELECT ORDERED_QTY
              INTO l_ordered_qty
              FROM PURCHASE_ORDER_LINES
             WHERE PO_ID = r.PO_ID
               AND PO_LINE_ID = r.PO_LINE_ID;

             SELECT NVL(SUM(grl.RECEIVED_QTY), 0)
              INTO l_received_qty
              FROM GOODS_RECEIPT_LINES grl
              JOIN GOODS_RECEIPTS gr
                ON gr.RECEIPT_ID = grl.RECEIPT_ID
             WHERE grl.PO_ID = r.PO_ID
               AND grl.PO_LINE_ID = r.PO_LINE_ID
               AND gr.STATUS <> 'CANCELLED';

            IF l_received_qty > l_ordered_qty THEN
                RAISE_APPLICATION_ERROR(
                    -20054,
                    'Cumulative received quantity exceeds ordered quantity.'
                );
            END IF;
        END LOOP;

        -- M5.1 QUALITY GATE:
        -- Every receipt line must have exactly one matching PASS inspection.
        -- The unique source index on QUALITY_INSPECTIONS enforces one row per line.
        SELECT COUNT(*)
          INTO l_quality_exception_count
          FROM GOODS_RECEIPT_LINES grl
          LEFT JOIN QUALITY_INSPECTIONS qi
            ON qi.RECEIPT_LINE_ID = grl.RECEIPT_LINE_ID
           AND qi.INSPECTION_TYPE = 'INCOMING'
         WHERE grl.RECEIPT_ID = p_receipt_id
           AND (
               qi.INSPECTION_ID IS NULL
               OR qi.INSPECTION_STATUS <> 'PASS'
               OR qi.INSPECTED_QTY IS NULL
               OR qi.INSPECTED_QTY <> grl.RECEIVED_QTY
           );

        IF l_quality_exception_count > 0 THEN
            RAISE_APPLICATION_ERROR(
                -20057,
                'Receipt posting blocked: every receipt line requires a matching PASS quality inspection.'
            );
        END IF;

        -- Derive item and warehouse from authoritative source rows.
        INSERT INTO INVENTORY_MOVEMENTS (
            MOVEMENT_TYPE,
            SOURCE_RECEIPT_ID,
            SOURCE_RECEIPT_LINE_ID,
            ITEM_ID,
            WAREHOUSE_ID,
            QUANTITY,
            MOVEMENT_AT,
            POSTED_BY,
            CREATED_AT
        )
        SELECT
            'RECEIPT',
            gr.RECEIPT_ID,
            grl.RECEIPT_LINE_ID,
            pol.ITEM_ID,
            gr.WAREHOUSE_ID,
            grl.RECEIVED_QTY,
            SYSTIMESTAMP,
            SYS_CONTEXT('USERENV', 'SESSION_USER'),
            SYSTIMESTAMP
        FROM GOODS_RECEIPTS gr
        JOIN GOODS_RECEIPT_LINES grl
          ON grl.RECEIPT_ID = gr.RECEIPT_ID
        JOIN PURCHASE_ORDER_LINES pol
          ON pol.PO_ID = grl.PO_ID
         AND pol.PO_LINE_ID = grl.PO_LINE_ID
        WHERE gr.RECEIPT_ID = p_receipt_id;

        l_movement_count := SQL%ROWCOUNT;

        IF l_movement_count <> l_line_count THEN
            RAISE_APPLICATION_ERROR(
                -20055,
                'Movement count does not match receipt line count.'
            );
        END IF;

        UPDATE GOODS_RECEIPTS
           SET STATUS = 'POSTED'
         WHERE RECEIPT_ID = p_receipt_id
           AND STATUS = 'DRAFT';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20056,
                'Receipt status changed before posting completed.'
            );
        END IF;

        DBMS_OUTPUT.PUT_LINE(
            'Receipt ' || TO_CHAR(p_receipt_id) ||
            ' posted; movements created: ' ||
            TO_CHAR(l_movement_count) ||
            '. No COMMIT performed.'
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO GR_POST_RECEIPT_SP;
            RAISE;
    END POST_RECEIPT;

END PKG_GOODS_RECEIPT_POSTING;
/

SHOW ERRORS PACKAGE PKG_GOODS_RECEIPT_POSTING
SHOW ERRORS PACKAGE BODY PKG_GOODS_RECEIPT_POSTING

SELECT OBJECT_NAME, OBJECT_TYPE, STATUS
FROM USER_OBJECTS
WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT_POSTING'
ORDER BY OBJECT_TYPE;
