
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE
SET SERVEROUTPUT ON
SET ECHO ON
SET SQLBLANKLINES ON

CREATE OR REPLACE TRIGGER TRG_GRL_CHECK_ORDER_QTY
FOR INSERT OR UPDATE OR DELETE ON GOODS_RECEIPT_LINES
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
        IF INSERTING OR UPDATING THEN
            remember_line(:NEW.PO_ID, :NEW.PO_LINE_ID);
        END IF;

        IF UPDATING OR DELETING THEN
            remember_line(:OLD.PO_ID, :OLD.PO_LINE_ID);
        END IF;
    END AFTER EACH ROW;

    AFTER STATEMENT IS
        l_have_last    BOOLEAN := FALSE;
        l_found        BOOLEAN;
        l_last_po_id   NUMBER;
        l_last_line_id NUMBER;
        l_candidate    PLS_INTEGER;
        l_ordered_qty  NUMBER;
        l_received_qty NUMBER;
    BEGIN
        -- Select each distinct affected key in ascending numeric order.
        -- This avoids repeated checks and gives consistent lock ordering.
        LOOP
            l_found := FALSE;
            l_candidate := NULL;

            FOR i IN 1 .. g_count LOOP
                IF NOT l_have_last
                   OR g_lines(i).po_id > l_last_po_id
                   OR (
                       g_lines(i).po_id = l_last_po_id
                       AND g_lines(i).po_line_id > l_last_line_id
                   )
                THEN
                    IF NOT l_found
                       OR g_lines(i).po_id < g_lines(l_candidate).po_id
                       OR (
                           g_lines(i).po_id = g_lines(l_candidate).po_id
                           AND g_lines(i).po_line_id <
                               g_lines(l_candidate).po_line_id
                       )
                    THEN
                        l_candidate := i;
                        l_found := TRUE;
                    END IF;
                END IF;
            END LOOP;

            EXIT WHEN NOT l_found;

            SELECT ORDERED_QTY
              INTO l_ordered_qty
              FROM PURCHASE_ORDER_LINES
             WHERE PO_ID = g_lines(l_candidate).po_id
               AND PO_LINE_ID = g_lines(l_candidate).po_line_id
               FOR UPDATE;

            SELECT NVL(SUM(grl.RECEIVED_QTY), 0)
              INTO l_received_qty
              FROM GOODS_RECEIPT_LINES grl
              JOIN GOODS_RECEIPTS gr
                ON gr.RECEIPT_ID = grl.RECEIPT_ID
             WHERE grl.PO_ID = g_lines(l_candidate).po_id
               AND grl.PO_LINE_ID = g_lines(l_candidate).po_line_id
               AND gr.STATUS <> 'CANCELLED';

            IF l_received_qty > l_ordered_qty THEN
                RAISE_APPLICATION_ERROR(
                    -20021,
                    'Total received quantity cannot exceed ordered quantity.'
                );
            END IF;

            l_last_po_id := g_lines(l_candidate).po_id;
            l_last_line_id := g_lines(l_candidate).po_line_id;
            l_have_last := TRUE;
        END LOOP;
    END AFTER STATEMENT;

END TRG_GRL_CHECK_ORDER_QTY;
/

SHOW ERRORS TRIGGER TRG_GRL_CHECK_ORDER_QTY
