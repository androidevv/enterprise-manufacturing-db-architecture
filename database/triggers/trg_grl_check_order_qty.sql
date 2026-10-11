-- Business rule: cumulative goods received must not exceed ordered quantity.
-- Target: schema containing PURCHASE_ORDER_LINES and GOODS_RECEIPT_LINES.
-- Validated in MFG_DEPLOY_TEST; test before any production deployment.

WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE
SET SERVEROUTPUT ON
SET ECHO ON

CREATE OR REPLACE TRIGGER TRG_GRL_CHECK_ORDER_QTY
FOR INSERT OR UPDATE ON GOODS_RECEIPT_LINES
COMPOUND TRIGGER

    TYPE t_line_rec IS RECORD (
        po_id      NUMBER,
        po_line_id NUMBER
    );

    TYPE t_line_tab IS TABLE OF t_line_rec
        INDEX BY PLS_INTEGER;

    g_lines t_line_tab;
    g_count PLS_INTEGER := 0;

    PROCEDURE remember_line (
        p_po_id      NUMBER,
        p_po_line_id NUMBER
    ) IS
    BEGIN
        IF p_po_id IS NOT NULL AND p_po_line_id IS NOT NULL THEN
            g_count := g_count + 1;
            g_lines(g_count).po_id := p_po_id;
            g_lines(g_count).po_line_id := p_po_line_id;
        END IF;
    END remember_line;

    AFTER EACH ROW IS
    BEGIN
        IF UPDATING THEN
            remember_line(:OLD.PO_ID, :OLD.PO_LINE_ID);
        END IF;

        remember_line(:NEW.PO_ID, :NEW.PO_LINE_ID);
    END AFTER EACH ROW;

    AFTER STATEMENT IS
        l_ordered_qty  NUMBER;
        l_received_qty NUMBER;
    BEGIN
        FOR i IN 1 .. g_count LOOP
            SELECT ORDERED_QTY
              INTO l_ordered_qty
              FROM PURCHASE_ORDER_LINES
             WHERE PO_ID = g_lines(i).po_id
               AND PO_LINE_ID = g_lines(i).po_line_id
               FOR UPDATE;

            SELECT NVL(SUM(RECEIVED_QTY), 0)
              INTO l_received_qty
              FROM GOODS_RECEIPT_LINES
             WHERE PO_ID = g_lines(i).po_id
               AND PO_LINE_ID = g_lines(i).po_line_id;

            IF l_received_qty > l_ordered_qty THEN
                RAISE_APPLICATION_ERROR(
                    -20021,
                    'Total received quantity cannot exceed ordered quantity.'
                );
            END IF;
        END LOOP;
    END AFTER STATEMENT;

END TRG_GRL_CHECK_ORDER_QTY;
/

SHOW ERRORS TRIGGER TRG_GRL_CHECK_ORDER_QTY

DECLARE
    l_status USER_TRIGGERS.STATUS%TYPE;
BEGIN
    SELECT STATUS
      INTO l_status
      FROM USER_TRIGGERS
     WHERE TRIGGER_NAME = 'TRG_GRL_CHECK_ORDER_QTY';

    IF l_status <> 'ENABLED' THEN
        RAISE_APPLICATION_ERROR(-20022, 'Trigger is not enabled.');
    END IF;

    DBMS_OUTPUT.PUT_LINE('TRIGGER VALIDATION PASSED');
END;
/