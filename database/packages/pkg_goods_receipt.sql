
-- Controlled goods-receipt line insertion.
-- The caller owns the transaction; this package does not COMMIT.
-- Test in MFG_DEPLOY_TEST before considering production deployment.

CREATE OR REPLACE PACKAGE PKG_GOODS_RECEIPT AS

    PROCEDURE ADD_RECEIPT_LINE (
        p_receipt_id  IN GOODS_RECEIPTS.RECEIPT_ID%TYPE,
        p_po_id       IN PURCHASE_ORDER_LINES.PO_ID%TYPE,
        p_po_line_id  IN PURCHASE_ORDER_LINES.PO_LINE_ID%TYPE,
        p_received_qty IN GOODS_RECEIPT_LINES.RECEIVED_QTY%TYPE
    );

END PKG_GOODS_RECEIPT;
/

SHOW ERRORS PACKAGE PKG_GOODS_RECEIPT

CREATE OR REPLACE PACKAGE BODY PKG_GOODS_RECEIPT AS

    PROCEDURE ADD_RECEIPT_LINE (
        p_receipt_id   IN GOODS_RECEIPTS.RECEIPT_ID%TYPE,
        p_po_id        IN PURCHASE_ORDER_LINES.PO_ID%TYPE,
        p_po_line_id   IN PURCHASE_ORDER_LINES.PO_LINE_ID%TYPE,
        p_received_qty IN GOODS_RECEIPT_LINES.RECEIVED_QTY%TYPE
    )
    IS
        l_ordered_qty   PURCHASE_ORDER_LINES.ORDERED_QTY%TYPE;
        l_received_qty  NUMBER;
        l_receipt_po_id GOODS_RECEIPTS.PO_ID%TYPE;
        l_receipt_status GOODS_RECEIPTS.STATUS%TYPE;
    BEGIN
        IF p_received_qty IS NULL OR p_received_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(
                -20041,
                'Received quantity must be greater than zero.'
            );
        END IF;

        -- Lock the order line first. All package calls for this line
        -- must acquire this lock before checking receipt totals.
        SELECT ORDERED_QTY
          INTO l_ordered_qty
          FROM PURCHASE_ORDER_LINES
         WHERE PO_ID = p_po_id
           AND PO_LINE_ID = p_po_line_id
         FOR UPDATE;

        -- Lock and validate the receipt header.
        SELECT PO_ID, STATUS
          INTO l_receipt_po_id, l_receipt_status
          FROM GOODS_RECEIPTS
         WHERE RECEIPT_ID = p_receipt_id
         FOR UPDATE;

        IF l_receipt_po_id <> p_po_id THEN
            RAISE_APPLICATION_ERROR(
                -20042,
                'Receipt header does not belong to the supplied purchase order.'
            );
        END IF;

        IF l_receipt_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20043,
                'Receipt lines can only be added to DRAFT receipts.'
            );
        END IF;

          SELECT NVL(SUM(grl.RECEIVED_QTY), 0)
          INTO l_received_qty
          FROM GOODS_RECEIPT_LINES grl
          JOIN GOODS_RECEIPTS gr
            ON gr.RECEIPT_ID = grl.RECEIPT_ID
         WHERE grl.PO_ID = p_po_id
           AND grl.PO_LINE_ID = p_po_line_id
           AND gr.STATUS <> 'CANCELLED';
        IF l_received_qty + p_received_qty > l_ordered_qty THEN
            RAISE_APPLICATION_ERROR(
                -20044,
                'Receipt would exceed the purchase-order line quantity.'
            );
        END IF;

        INSERT INTO GOODS_RECEIPT_LINES (
            RECEIPT_ID,
            PO_ID,
            PO_LINE_ID,
            RECEIVED_QTY
        )
        VALUES (
            p_receipt_id,
            p_po_id,
            p_po_line_id,
            p_received_qty
        );

        DBMS_OUTPUT.PUT_LINE(
            'Receipt line added. Existing total: ' ||
            TO_CHAR(l_received_qty) ||
            '; new quantity: ' ||
            TO_CHAR(p_received_qty) ||
            '; ordered quantity: ' ||
            TO_CHAR(l_ordered_qty)
        );

        -- Intentionally no COMMIT: transaction control belongs to caller.
    END ADD_RECEIPT_LINE;

END PKG_GOODS_RECEIPT;
/

SHOW ERRORS PACKAGE BODY PKG_GOODS_RECEIPT

PROMPT === Package compilation status ===

SELECT OBJECT_NAME, OBJECT_TYPE, STATUS
FROM USER_OBJECTS
WHERE OBJECT_NAME = 'PKG_GOODS_RECEIPT'
ORDER BY OBJECT_TYPE;
