
-- Milestone 6.2: Inventory ledger integrity regression.
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only.
--
-- Scope:
--   1. Create an isolated production order using active BOM 2.
--   2. Release and start the order.
--   3. Post a production material issue.
--   4. Create a production output and finalize its PASS inspection.
--   5. Verify production inventory movements.
--   6. Verify stock balance calculations.
--   7. Verify duplicate-source and ledger constraint protection.
--
-- Safety:
--   - No DDL.
--   - No COMMIT.
--   - All test DML is rolled back to the outer savepoint.
--   - Existing production orders and quality inspections are untouched.
--   - Oracle identity sequences may advance after rollback.

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE

SET SERVEROUTPUT ON SIZE UNLIMITED
SET VERIFY OFF
SET FEEDBACK ON
SET LINESIZE 220

PROMPT ==========================================================
PROMPT M6.2 INVENTORY LEDGER INTEGRITY REGRESSION
PROMPT ==========================================================

DECLARE
    v_order_id          NUMBER;
    v_issue_id          NUMBER;
    v_output_id         NUMBER;
    v_material_id       NUMBER;
    v_issue_line_id     NUMBER;

    v_raw_item_id       NUMBER := 1;
    v_finished_item_id  NUMBER := 2;
    v_warehouse_id      NUMBER := 1;

    v_raw_before        NUMBER;
    v_raw_after         NUMBER;
    v_finished_before   NUMBER;
    v_finished_after    NUMBER;

    v_issue_count       NUMBER;
    v_output_count      NUMBER;
    v_quality_count     NUMBER;

    v_order_number      VARCHAR2(30);
    v_issue_number      VARCHAR2(30);
    v_output_number     VARCHAR2(30);

    v_test_count        NUMBER := 0;

    PROCEDURE assert_true(
        p_condition IN BOOLEAN,
        p_message   IN VARCHAR2
    )
    IS
    BEGIN
        IF p_condition IS NULL OR NOT p_condition THEN
            RAISE_APPLICATION_ERROR(-20990, p_message);
        END IF;

        v_test_count := v_test_count + 1;
        DBMS_OUTPUT.PUT_LINE('PASS: ' || p_message);
    END;

    PROCEDURE expect_error(
        p_sql           IN VARCHAR2,
        p_expected_code IN NUMBER,
        p_test_name     IN VARCHAR2
    )
    IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;

        RAISE_APPLICATION_ERROR(
            -20991,
            p_test_name || ': expected error ' || p_expected_code ||
            ' but statement succeeded.'
        );

    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20991 THEN
                RAISE;
            ELSIF SQLCODE = p_expected_code THEN
                DBMS_OUTPUT.PUT_LINE(
                    'PASS: ' || p_test_name ||
                    ' (SQLCODE ' || SQLCODE || ')'
                );
                v_test_count := v_test_count + 1;
            ELSE
                RAISE_APPLICATION_ERROR(
                    -20992,
                    p_test_name ||
                    ': expected SQLCODE ' || p_expected_code ||
                    ', received ' || SQLCODE ||
                    '. Original error: ' || SQLERRM
                );
            END IF;
    END;

BEGIN
    SAVEPOINT M62_LEDGER_TEST_SP;

    -- ----------------------------------------------------------
    -- 1. Capture existing inventory balances.
    -- ----------------------------------------------------------

    SELECT ON_HAND_QTY
    INTO v_raw_before
    FROM V_INVENTORY_STOCK_BALANCE
    WHERE ITEM_ID = v_raw_item_id
      AND WAREHOUSE_ID = v_warehouse_id;

    SELECT ON_HAND_QTY
    INTO v_finished_before
    FROM V_INVENTORY_STOCK_BALANCE
    WHERE ITEM_ID = v_finished_item_id
      AND WAREHOUSE_ID = v_warehouse_id;

    assert_true(
        v_raw_before >= 6,
        'Sufficient raw material stock exists.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Baseline raw stock: ' || v_raw_before
    );

    DBMS_OUTPUT.PUT_LINE(
        'Baseline finished stock: ' || v_finished_before
    );

    -- ----------------------------------------------------------
    -- 2. Create isolated production order.
    -- BOM 2 revision B: 3 raw units per finished unit.
    -- Planned production: 2 units.
    -- Expected material requirement: 6 units.
    -- ----------------------------------------------------------

    v_order_number :=
        'M62-LDG-' ||
        TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3');

    PKG_PRODUCTION_ORDER.CREATE_ORDER(
        p_order_number        => v_order_number,
        p_bom_id              => 2,
        p_warehouse_id        => v_warehouse_id,
        p_planned_qty         => 2,
        p_planned_start_date  => TRUNC(SYSDATE),
        p_planned_end_date    => TRUNC(SYSDATE) + 1,
        p_production_order_id => v_order_id
    );

    PKG_PRODUCTION_ORDER.RELEASE_ORDER(
        p_production_order_id => v_order_id
    );

    PKG_PRODUCTION_ORDER.START_ORDER(
        p_production_order_id => v_order_id
    );

    SELECT PRODUCTION_ORDER_MATERIAL_ID
    INTO v_material_id
    FROM PRODUCTION_ORDER_MATERIALS
    WHERE PRODUCTION_ORDER_ID = v_order_id;

    assert_true(
        v_material_id IS NOT NULL,
        'Production order material snapshot was created.'
    );

    DBMS_OUTPUT.PUT_LINE(
        'Created and started production order ID: ' || v_order_id
    );

    -- ----------------------------------------------------------
    -- 3. Create and post production material issue.
    -- ----------------------------------------------------------

    v_issue_number :=
        'M62-ISS-' ||
        TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3');

    PKG_PRODUCTION_EXECUTION.CREATE_MATERIAL_ISSUE(
        p_issue_number        => v_issue_number,
        p_production_order_id => v_order_id,
        p_issue_id             => v_issue_id
    );

    PKG_PRODUCTION_EXECUTION.ADD_MATERIAL_ISSUE_LINE(
        p_issue_id                     => v_issue_id,
        p_production_order_material_id => v_material_id,
        p_issue_qty                    => 6
    );

    PKG_PRODUCTION_EXECUTION.POST_MATERIAL_ISSUE(
        p_issue_id => v_issue_id
    );

    SELECT ISSUE_LINE_ID
    INTO v_issue_line_id
    FROM PRODUCTION_MATERIAL_ISSUE_LINES
    WHERE ISSUE_ID = v_issue_id
      AND PRODUCTION_ORDER_MATERIAL_ID = v_material_id;

    SELECT COUNT(*)
    INTO v_issue_count
    FROM INVENTORY_MOVEMENTS
    WHERE SOURCE_PRODUCTION_ISSUE_LINE_ID = v_issue_line_id
      AND MOVEMENT_TYPE = 'PRODUCTION_ISSUE'
      AND ITEM_ID = v_raw_item_id
      AND WAREHOUSE_ID = v_warehouse_id
      AND QUANTITY = 6;

    assert_true(
        v_issue_count = 1,
        'Production issue created exactly one matching movement.'
    );

    -- ----------------------------------------------------------
    -- 4. Create production output.
    -- ----------------------------------------------------------

    v_output_number :=
        'M62-OUT-' ||
        TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3');

    PKG_PRODUCTION_EXECUTION.CREATE_PRODUCTION_OUTPUT(
        p_output_number        => v_output_number,
        p_production_order_id  => v_order_id,
        p_output_qty           => 2,
        p_production_output_id => v_output_id
    );

    -- ----------------------------------------------------------
    -- 5. Zero-quantity protection.
    -- Run BEFORE posting output, so the source ID is unused.
    -- ----------------------------------------------------------

    expect_error(
        'INSERT INTO INVENTORY_MOVEMENTS (' ||
        'MOVEMENT_TYPE, ITEM_ID, WAREHOUSE_ID, QUANTITY, POSTED_BY, ' ||
        'SOURCE_PRODUCTION_OUTPUT_ID' ||
        ') VALUES (' ||
        '''PRODUCTION_OUTPUT'', 2, 1, 0, USER, ' ||
        TO_CHAR(v_output_id, 'FM9999999999999999990') ||
        ')',
        -2290,
        'Zero inventory movement quantity'
    );

    -- ----------------------------------------------------------
    -- 6. Create PENDING production inspection.
    -- The lifecycle trigger requires PENDING at insertion.
    -- ----------------------------------------------------------

    INSERT INTO QUALITY_INSPECTIONS (
        INSPECTION_TYPE,
        PRODUCTION_OUTPUT_ID,
        INSPECTION_STATUS,
        INSPECTED_QTY
    )
    VALUES (
        'PRODUCTION',
        v_output_id,
        'PENDING',
        2
    );

    SELECT COUNT(*)
    INTO v_quality_count
    FROM QUALITY_INSPECTIONS
    WHERE PRODUCTION_OUTPUT_ID = v_output_id
      AND INSPECTION_TYPE = 'PRODUCTION'
      AND INSPECTION_STATUS = 'PENDING'
      AND INSPECTED_QTY = 2;

    assert_true(
        v_quality_count = 1,
        'One matching PENDING production inspection exists.'
    );

    UPDATE QUALITY_INSPECTIONS
    SET INSPECTION_STATUS = 'PASS',
        INSPECTED_AT = SYSTIMESTAMP,
        INSPECTED_BY = USER,
        INSPECTION_REMARKS = 'M62 inventory regression PASS'
    WHERE PRODUCTION_OUTPUT_ID = v_output_id
      AND INSPECTION_TYPE = 'PRODUCTION'
      AND INSPECTION_STATUS = 'PENDING';

    assert_true(
        SQL%ROWCOUNT = 1,
        'Exactly one production inspection was finalized.'
    );

    -- ----------------------------------------------------------
    -- 7. Post production output.
    -- ----------------------------------------------------------

    PKG_PRODUCTION_EXECUTION.POST_PRODUCTION_OUTPUT(
        p_production_output_id => v_output_id
    );

    SELECT COUNT(*)
    INTO v_output_count
    FROM INVENTORY_MOVEMENTS
    WHERE SOURCE_PRODUCTION_OUTPUT_ID = v_output_id
      AND MOVEMENT_TYPE = 'PRODUCTION_OUTPUT'
      AND ITEM_ID = v_finished_item_id
      AND WAREHOUSE_ID = v_warehouse_id
      AND QUANTITY = 2;

    assert_true(
        v_output_count = 1,
        'Production output created exactly one matching movement.'
    );

    -- ----------------------------------------------------------
    -- 8. Verify inventory stock balance calculations.
    -- ----------------------------------------------------------

    SELECT ON_HAND_QTY
    INTO v_raw_after
    FROM V_INVENTORY_STOCK_BALANCE
    WHERE ITEM_ID = v_raw_item_id
      AND WAREHOUSE_ID = v_warehouse_id;

    SELECT ON_HAND_QTY
    INTO v_finished_after
    FROM V_INVENTORY_STOCK_BALANCE
    WHERE ITEM_ID = v_finished_item_id
      AND WAREHOUSE_ID = v_warehouse_id;

    assert_true(
        v_raw_after = v_raw_before - 6,
        'Raw stock decreased by exactly 6 units.'
    );

    assert_true(
        v_finished_after = v_finished_before + 2,
        'Finished stock increased by exactly 2 units.'
    );

    -- ----------------------------------------------------------
    -- 9. Duplicate production issue movement protection.
    -- ----------------------------------------------------------

    expect_error(
        'INSERT INTO INVENTORY_MOVEMENTS (' ||
        'MOVEMENT_TYPE, ITEM_ID, WAREHOUSE_ID, QUANTITY, ' ||
        'POSTED_BY, SOURCE_PRODUCTION_ISSUE_LINE_ID' ||
        ') VALUES (' ||
        '''PRODUCTION_ISSUE'', 1, 1, 6, USER, ' ||
        TO_CHAR(v_issue_line_id, 'FM9999999999999999990') ||
        ')',
        -1,
        'Duplicate production issue movement'
    );

    -- ----------------------------------------------------------
    -- 10. Duplicate production output movement protection.
    -- ----------------------------------------------------------

    expect_error(
        'INSERT INTO INVENTORY_MOVEMENTS (' ||
        'MOVEMENT_TYPE, ITEM_ID, WAREHOUSE_ID, QUANTITY, ' ||
        'POSTED_BY, SOURCE_PRODUCTION_OUTPUT_ID' ||
        ') VALUES (' ||
        '''PRODUCTION_OUTPUT'', 2, 1, 2, USER, ' ||
        TO_CHAR(v_output_id, 'FM9999999999999999990') ||
        ')',
        -1,
        'Duplicate production output movement'
    );

    -- ----------------------------------------------------------
    -- 11. Invalid production source combination.
    -- ----------------------------------------------------------

    expect_error(
        'INSERT INTO INVENTORY_MOVEMENTS (' ||
        'MOVEMENT_TYPE, ITEM_ID, WAREHOUSE_ID, QUANTITY, POSTED_BY' ||
        ') VALUES (' ||
        '''PRODUCTION_OUTPUT'', 2, 1, 1, USER' ||
        ')',
        -2290,
        'Production output without production output source'
    );

    -- ----------------------------------------------------------
    -- 12. Verify final production order and document states.
    -- ----------------------------------------------------------

    DECLARE
        v_order_status  VARCHAR2(30);
        v_issue_status  VARCHAR2(30);
        v_output_status VARCHAR2(30);
        v_completed_qty NUMBER;
    BEGIN
        SELECT ORDER_STATUS, COMPLETED_QTY
        INTO v_order_status, v_completed_qty
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = v_order_id;

        SELECT ISSUE_STATUS
        INTO v_issue_status
        FROM PRODUCTION_MATERIAL_ISSUES
        WHERE ISSUE_ID = v_issue_id;

        SELECT OUTPUT_STATUS
        INTO v_output_status
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_OUTPUT_ID = v_output_id;

        assert_true(
            v_order_status = 'COMPLETED'
            AND v_completed_qty = 2,
            'Production order completed with quantity 2.'
        );

        assert_true(
            v_issue_status = 'POSTED',
            'Production material issue status is POSTED.'
        );

        assert_true(
            v_output_status = 'POSTED',
            'Production output status is POSTED.'
        );
    END;

    -- ----------------------------------------------------------
    -- 13. Roll back all regression test DML.
    -- ----------------------------------------------------------

    ROLLBACK TO M62_LEDGER_TEST_SP;

    DBMS_OUTPUT.PUT_LINE(' ');
    DBMS_OUTPUT.PUT_LINE(
        '=========================================================='
    );
    DBMS_OUTPUT.PUT_LINE(
        'INVENTORY LEDGER CHECKS PASSED: ' || v_test_count
    );
    DBMS_OUTPUT.PUT_LINE(
        'All test DML rolled back successfully.'
    );
    DBMS_OUTPUT.PUT_LINE(
        'No COMMIT was issued.'
    );
    DBMS_OUTPUT.PUT_LINE(
        '=========================================================='
    );

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO M62_LEDGER_TEST_SP;
        DBMS_OUTPUT.PUT_LINE(
            'REGRESSION FAILED: ' || SQLERRM
        );
        RAISE;
END;
/

PROMPT ==========================================================
PROMPT INVENTORY LEDGER REGRESSION SCRIPT FINISHED
PROMPT ==========================================================