-- Goods-receipt package negative regression tests.
-- Run only as MFG_DEPLOY_TEST in FREEPDB1.
-- All test work is rolled back. No COMMIT is issued.

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE

SET SERVEROUTPUT ON
SET VERIFY OFF

DECLARE
    l_user          VARCHAR2(128);
    l_container     VARCHAR2(128);
    l_before_count  PLS_INTEGER;
    l_before_total  NUMBER;
    l_after_count   PLS_INTEGER;
    l_after_total   NUMBER;
    l_pass_count    PLS_INTEGER := 0;

    PROCEDURE expect_error(
        p_test_name     IN VARCHAR2,
        p_receipt_id    IN NUMBER,
        p_po_id         IN NUMBER,
        p_po_line_id    IN NUMBER,
        p_qty           IN NUMBER,
        p_expected_code IN NUMBER
    ) IS
    BEGIN
        SAVEPOINT individual_test;

        BEGIN
            PKG_GOODS_RECEIPT.ADD_RECEIPT_LINE(
                p_receipt_id   => p_receipt_id,
                p_po_id        => p_po_id,
                p_po_line_id   => p_po_line_id,
                p_received_qty => p_qty
            );

            ROLLBACK TO individual_test;

            RAISE_APPLICATION_ERROR(
                -20999,
                'FAIL: ' || p_test_name || ' unexpectedly succeeded.'
            );
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE = -20999 THEN
                    RAISE;
                ELSIF SQLCODE = p_expected_code THEN
                    ROLLBACK TO individual_test;
                    l_pass_count := l_pass_count + 1;
                    DBMS_OUTPUT.PUT_LINE('PASS: ' || p_test_name);
                ELSE
                    ROLLBACK TO individual_test;
                    DBMS_OUTPUT.PUT_LINE(
                        'FAIL: ' || p_test_name || ' - ' || SQLERRM
                    );
                    RAISE;
                END IF;
        END;
    END expect_error;

BEGIN
    l_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_container := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF l_user <> 'MFG_DEPLOY_TEST'
       OR l_container <> 'FREEPDB1'
    THEN
        RAISE_APPLICATION_ERROR(
            -20998,
            'Safety stop: connect as MFG_DEPLOY_TEST in FREEPDB1.'
        );
    END IF;

    SELECT COUNT(*), NVL(SUM(RECEIVED_QTY), 0)
      INTO l_before_count, l_before_total
      FROM GOODS_RECEIPT_LINES
     WHERE PO_ID = 1
       AND PO_LINE_ID = 1;

    IF l_before_count <> 1 OR l_before_total <> 40 THEN
        RAISE_APPLICATION_ERROR(
            -20997,
            'Safety stop: expected baseline count=1 and total=40.'
        );
    END IF;

    SAVEPOINT regression_test_start;

    -- Invalid quantity must be rejected with ORA-20041.
    expect_error(
        'Zero quantity rejected',
        4, 1, 1, 0, -20041
    );

    -- Only 60 units remain; 61 must be rejected with ORA-20044.
    expect_error(
        'Over-receipt rejected',
        4, 1, 1, 61, -20044
    );

    ROLLBACK TO regression_test_start;

    SELECT COUNT(*), NVL(SUM(RECEIVED_QTY), 0)
      INTO l_after_count, l_after_total
      FROM GOODS_RECEIPT_LINES
     WHERE PO_ID = 1
       AND PO_LINE_ID = 1;

    IF l_after_count <> l_before_count
       OR l_after_total <> l_before_total
    THEN
        RAISE_APPLICATION_ERROR(
            -20996,
            'FAIL: baseline changed after regression tests.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE('PASS: Baseline unchanged after tests.');
    DBMS_OUTPUT.PUT_LINE('PASS COUNT: ' || l_pass_count);
    DBMS_OUTPUT.PUT_LINE(
        'FINAL TOTAL: ' || TO_CHAR(l_after_total)
    );

    ROLLBACK;
END;
/
