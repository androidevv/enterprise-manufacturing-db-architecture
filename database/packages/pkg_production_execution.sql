
-- ============================================================
-- M4.4 - PRODUCTION EXECUTION PACKAGE
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only
--
-- API:
--   CREATE_MATERIAL_ISSUE
--   ADD_MATERIAL_ISSUE_LINE
--   POST_MATERIAL_ISSUE
--   CREATE_PRODUCTION_OUTPUT
--   POST_PRODUCTION_OUTPUT
--
-- Inventory movement quantity: NUMBER(14,3)
-- Maximum supported quantity: 99999999999.999
--
-- No explicit COMMIT or full ROLLBACK is issued.
-- Procedures use savepoints and rollback to their savepoints.
-- Oracle DDL implicitly commits.
-- ============================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE

SET SERVEROUTPUT ON
SET FEEDBACK ON
SET ECHO ON
SET VERIFY OFF
SET SQLBLANKLINES ON
SET DEFINE OFF
SET LINESIZE 200
SET PAGESIZE 100

-- ============================================================
-- 1. DEPLOYMENT SAFETY CHECK
-- ============================================================

DECLARE
    v_session_user VARCHAR2(128);
    v_container    VARCHAR2(128);
BEGIN
    v_session_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_container    := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF v_session_user <> 'MFG_DEPLOY_TEST' THEN
        RAISE_APPLICATION_ERROR(
            -20001,
            'Deployment blocked: connect as MFG_DEPLOY_TEST.'
        );
    END IF;

    IF v_container <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(
            -20002,
            'Deployment blocked: connect to FREEPDB1.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Safety check passed: MFG_DEPLOY_TEST / FREEPDB1'
    );
END;
/

-- ============================================================
-- 2. PACKAGE SPECIFICATION
-- ============================================================

CREATE OR REPLACE PACKAGE PKG_PRODUCTION_EXECUTION AS

    PROCEDURE CREATE_MATERIAL_ISSUE (
        p_issue_number        IN  VARCHAR2,
        p_production_order_id IN  NUMBER,
        p_issue_id            OUT NUMBER
    );

    PROCEDURE ADD_MATERIAL_ISSUE_LINE (
        p_issue_id                     IN NUMBER,
        p_production_order_material_id IN NUMBER,
        p_issue_qty                    IN NUMBER
    );

    PROCEDURE POST_MATERIAL_ISSUE (
        p_issue_id IN NUMBER
    );

    PROCEDURE CREATE_PRODUCTION_OUTPUT (
        p_output_number        IN  VARCHAR2,
        p_production_order_id  IN  NUMBER,
        p_output_qty           IN  NUMBER,
        p_production_output_id OUT NUMBER
    );

    PROCEDURE POST_PRODUCTION_OUTPUT (
        p_production_output_id IN NUMBER
    );

END PKG_PRODUCTION_EXECUTION;
/

SHOW ERRORS PACKAGE PKG_PRODUCTION_EXECUTION

-- ============================================================
-- 3. PACKAGE BODY
-- ============================================================

CREATE OR REPLACE PACKAGE BODY PKG_PRODUCTION_EXECUTION AS

    c_max_ledger_qty CONSTANT NUMBER := 99999999999.999;

    -- --------------------------------------------------------
    -- CREATE MATERIAL ISSUE HEADER
    -- --------------------------------------------------------

    PROCEDURE CREATE_MATERIAL_ISSUE (
        p_issue_number        IN  VARCHAR2,
        p_production_order_id IN  NUMBER,
        p_issue_id            OUT NUMBER
    )
    IS
        v_order_status PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
    BEGIN
        SAVEPOINT PE_CREATE_ISSUE_SP;

        IF p_issue_number IS NULL
           OR TRIM(p_issue_number) IS NULL
        THEN
            RAISE_APPLICATION_ERROR(
                -20010,
                'Issue number is required.'
            );
        END IF;

        SELECT ORDER_STATUS
        INTO v_order_status
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
        FOR UPDATE;

        IF v_order_status <> 'IN_PROGRESS' THEN
            RAISE_APPLICATION_ERROR(
                -20011,
                'Material issue requires an IN_PROGRESS production order.'
            );
        END IF;

        INSERT INTO PRODUCTION_MATERIAL_ISSUES (
            ISSUE_NUMBER,
            PRODUCTION_ORDER_ID,
            ISSUE_STATUS
        )
        VALUES (
            TRIM(p_issue_number),
            p_production_order_id,
            'DRAFT'
        )
        RETURNING ISSUE_ID INTO p_issue_id;

        DBMS_OUTPUT.PUT_LINE(
            'Material issue created. ISSUE_ID = ' || p_issue_id
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PE_CREATE_ISSUE_SP;
            RAISE;
    END CREATE_MATERIAL_ISSUE;


    -- --------------------------------------------------------
    -- ADD MATERIAL ISSUE LINE
    -- --------------------------------------------------------

    PROCEDURE ADD_MATERIAL_ISSUE_LINE (
        p_issue_id                     IN NUMBER,
        p_production_order_material_id IN NUMBER,
        p_issue_qty                    IN NUMBER
    )
    IS
        v_order_id       PRODUCTION_ORDERS.PRODUCTION_ORDER_ID%TYPE;
        v_order_status   PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
        v_issue_status   PRODUCTION_MATERIAL_ISSUES.ISSUE_STATUS%TYPE;
        v_material_order PRODUCTION_ORDER_MATERIALS.PRODUCTION_ORDER_ID%TYPE;
        v_planned_qty    PRODUCTION_ORDER_MATERIALS.PLANNED_REQUIRED_QTY%TYPE;
    BEGIN
        SAVEPOINT PE_ADD_ISSUE_LINE_SP;

        IF p_issue_qty IS NULL OR p_issue_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(
                -20012,
                'Issue quantity must be greater than zero.'
            );
        END IF;

        IF p_issue_qty <> ROUND(p_issue_qty, 3) THEN
            RAISE_APPLICATION_ERROR(
                -20013,
                'Issue quantity cannot exceed three decimal places.'
            );
        END IF;

        IF p_issue_qty > c_max_ledger_qty THEN
            RAISE_APPLICATION_ERROR(
                -20014,
                'Issue quantity exceeds inventory ledger capacity.'
            );
        END IF;

        -- Read the owning order ID.
        SELECT PRODUCTION_ORDER_ID
        INTO v_order_id
        FROM PRODUCTION_MATERIAL_ISSUES
        WHERE ISSUE_ID = p_issue_id;

        -- Lock order first.
        SELECT ORDER_STATUS
        INTO v_order_status
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = v_order_id
        FOR UPDATE;

        IF v_order_status <> 'IN_PROGRESS' THEN
            RAISE_APPLICATION_ERROR(
                -20015,
                'Material issue requires an IN_PROGRESS production order.'
            );
        END IF;

        -- Lock issue header.
        SELECT ISSUE_STATUS
        INTO v_issue_status
        FROM PRODUCTION_MATERIAL_ISSUES
        WHERE ISSUE_ID = p_issue_id
        FOR UPDATE;

        IF v_issue_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20016,
                'Only DRAFT material issues can be modified.'
            );
        END IF;

        -- Lock and validate material snapshot.
        SELECT
            PRODUCTION_ORDER_ID,
            PLANNED_REQUIRED_QTY
        INTO
            v_material_order,
            v_planned_qty
        FROM PRODUCTION_ORDER_MATERIALS
        WHERE PRODUCTION_ORDER_MATERIAL_ID =
              p_production_order_material_id
        FOR UPDATE;

        IF v_material_order <> v_order_id THEN
            RAISE_APPLICATION_ERROR(
                -20017,
                'Material snapshot does not belong to this production order.'
            );
        END IF;

        IF v_planned_qty <> ROUND(v_planned_qty, 3) THEN
            RAISE_APPLICATION_ERROR(
                -20018,
                'Planned material quantity cannot be represented exactly '
                || 'by the three-decimal inventory ledger.'
            );
        END IF;

        IF v_planned_qty > c_max_ledger_qty THEN
            RAISE_APPLICATION_ERROR(
                -20019,
                'Planned material quantity exceeds inventory ledger capacity.'
            );
        END IF;

        INSERT INTO PRODUCTION_MATERIAL_ISSUE_LINES (
            ISSUE_ID,
            PRODUCTION_ORDER_MATERIAL_ID,
            ISSUE_QTY
        )
        VALUES (
            p_issue_id,
            p_production_order_material_id,
            p_issue_qty
        );

        DBMS_OUTPUT.PUT_LINE(
            'Material issue line added. Quantity = ' || p_issue_qty
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PE_ADD_ISSUE_LINE_SP;
            RAISE;
    END ADD_MATERIAL_ISSUE_LINE;


    -- --------------------------------------------------------
    -- POST MATERIAL ISSUE
    -- --------------------------------------------------------

    PROCEDURE POST_MATERIAL_ISSUE (
        p_issue_id IN NUMBER
    )
    IS
        v_order_id       PRODUCTION_ORDERS.PRODUCTION_ORDER_ID%TYPE;
        v_order_status   PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
        v_issue_status   PRODUCTION_MATERIAL_ISSUES.ISSUE_STATUS%TYPE;
        v_warehouse_id   PRODUCTION_ORDERS.WAREHOUSE_ID%TYPE;
        v_material_order PRODUCTION_ORDER_MATERIALS.PRODUCTION_ORDER_ID%TYPE;
        v_planned_qty    PRODUCTION_ORDER_MATERIALS.PLANNED_REQUIRED_QTY%TYPE;
        v_prior_issued   NUMBER;
        v_on_hand_qty    NUMBER;
        v_item_id        ITEMS.ITEM_ID%TYPE;
        v_line_count     PLS_INTEGER;
        v_insert_count   PLS_INTEGER;
        v_required_qty   NUMBER;
    BEGIN
        SAVEPOINT PE_POST_ISSUE_SP;

        -- Read owning order ID before acquiring locks.
        SELECT PRODUCTION_ORDER_ID
        INTO v_order_id
        FROM PRODUCTION_MATERIAL_ISSUES
        WHERE ISSUE_ID = p_issue_id;

        -- Lock production order first.
        SELECT ORDER_STATUS, WAREHOUSE_ID
        INTO v_order_status, v_warehouse_id
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = v_order_id
        FOR UPDATE;

        IF v_order_status <> 'IN_PROGRESS' THEN
            RAISE_APPLICATION_ERROR(
                -20020,
                'Only IN_PROGRESS production orders can issue materials.'
            );
        END IF;

        -- Lock issue header.
        SELECT ISSUE_STATUS
        INTO v_issue_status
        FROM PRODUCTION_MATERIAL_ISSUES
        WHERE ISSUE_ID = p_issue_id
        FOR UPDATE;

        IF v_issue_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20021,
                'Only DRAFT material issues can be posted.'
            );
        END IF;

        SELECT COUNT(*)
        INTO v_line_count
        FROM PRODUCTION_MATERIAL_ISSUE_LINES
        WHERE ISSUE_ID = p_issue_id;

        IF v_line_count = 0 THEN
            RAISE_APPLICATION_ERROR(
                -20022,
                'Cannot post a material issue without lines.'
            );
        END IF;

        -- Lock snapshot rows in deterministic order.
        -- Revalidate ownership and quantity precision at posting time.
        FOR r IN (
            SELECT
                L.PRODUCTION_ORDER_MATERIAL_ID,
                L.ISSUE_QTY
            FROM PRODUCTION_MATERIAL_ISSUE_LINES L
            WHERE L.ISSUE_ID = p_issue_id
            ORDER BY L.PRODUCTION_ORDER_MATERIAL_ID
        )
        LOOP
            SELECT
                PRODUCTION_ORDER_ID,
                PLANNED_REQUIRED_QTY
            INTO
                v_material_order,
                v_planned_qty
            FROM PRODUCTION_ORDER_MATERIALS
            WHERE PRODUCTION_ORDER_MATERIAL_ID =
                  r.PRODUCTION_ORDER_MATERIAL_ID
            FOR UPDATE;

            IF v_material_order <> v_order_id THEN
                RAISE_APPLICATION_ERROR(
                    -20023,
                    'Issue line references a material snapshot from '
                    || 'a different production order.'
                );
            END IF;

            IF r.ISSUE_QTY <= 0
               OR r.ISSUE_QTY <> ROUND(r.ISSUE_QTY, 3)
               OR r.ISSUE_QTY > c_max_ledger_qty
            THEN
                RAISE_APPLICATION_ERROR(
                    -20024,
                    'Issue line quantity is invalid for the inventory ledger.'
                );
            END IF;

            IF v_planned_qty <> ROUND(v_planned_qty, 3)
               OR v_planned_qty > c_max_ledger_qty
            THEN
                RAISE_APPLICATION_ERROR(
                    -20025,
                    'Planned material quantity cannot be fulfilled exactly '
                    || 'with the inventory ledger.'
                );
            END IF;

            -- Total already posted against this snapshot row.
            SELECT NVL(SUM(L.ISSUE_QTY), 0)
            INTO v_prior_issued
            FROM PRODUCTION_MATERIAL_ISSUE_LINES L
            JOIN PRODUCTION_MATERIAL_ISSUES H
              ON H.ISSUE_ID = L.ISSUE_ID
            WHERE L.PRODUCTION_ORDER_MATERIAL_ID =
                  r.PRODUCTION_ORDER_MATERIAL_ID
              AND H.ISSUE_STATUS = 'POSTED';

            IF v_prior_issued + r.ISSUE_QTY > v_planned_qty THEN
                RAISE_APPLICATION_ERROR(
                    -20026,
                    'Cumulative material issue exceeds the planned '
                    || 'production material requirement.'
                );
            END IF;
        END LOOP;

        -- Lock affected item rows in ascending item ID.
        -- This serializes production issue posting for shared items.
        FOR r IN (
            SELECT M.COMPONENT_ITEM_ID
            FROM PRODUCTION_MATERIAL_ISSUE_LINES L
            JOIN PRODUCTION_ORDER_MATERIALS M
              ON M.PRODUCTION_ORDER_MATERIAL_ID =
                 L.PRODUCTION_ORDER_MATERIAL_ID
            WHERE L.ISSUE_ID = p_issue_id
            GROUP BY M.COMPONENT_ITEM_ID
            ORDER BY M.COMPONENT_ITEM_ID
        )
        LOOP
            SELECT ITEM_ID
            INTO v_item_id
            FROM ITEMS
            WHERE ITEM_ID = r.COMPONENT_ITEM_ID
            FOR UPDATE;

            SELECT NVL(MAX(ON_HAND_QTY), 0)
            INTO v_on_hand_qty
            FROM V_INVENTORY_STOCK_BALANCE
            WHERE ITEM_ID = r.COMPONENT_ITEM_ID
              AND WAREHOUSE_ID = v_warehouse_id;

            SELECT SUM(L.ISSUE_QTY)
            INTO v_required_qty
            FROM PRODUCTION_MATERIAL_ISSUE_LINES L
            JOIN PRODUCTION_ORDER_MATERIALS M
              ON M.PRODUCTION_ORDER_MATERIAL_ID =
                 L.PRODUCTION_ORDER_MATERIAL_ID
            WHERE L.ISSUE_ID = p_issue_id
              AND M.COMPONENT_ITEM_ID = r.COMPONENT_ITEM_ID;

            IF v_on_hand_qty < v_required_qty THEN
                RAISE_APPLICATION_ERROR(
                    -20027,
                    'Insufficient inventory for component item ID '
                    || r.COMPONENT_ITEM_ID
                    || '. Available = ' || v_on_hand_qty
                    || ', required = ' || v_required_qty
                );
            END IF;
        END LOOP;

        -- Insert one ledger movement per material issue line.
        INSERT INTO INVENTORY_MOVEMENTS (
            MOVEMENT_TYPE,
            SOURCE_RECEIPT_ID,
            SOURCE_RECEIPT_LINE_ID,
            ITEM_ID,
            WAREHOUSE_ID,
            QUANTITY,
            MOVEMENT_AT,
            POSTED_BY,
            CREATED_AT,
            SOURCE_PRODUCTION_ISSUE_LINE_ID,
            SOURCE_PRODUCTION_OUTPUT_ID
        )
        SELECT
            'PRODUCTION_ISSUE',
            NULL,
            NULL,
            M.COMPONENT_ITEM_ID,
            v_warehouse_id,
            L.ISSUE_QTY,
            H.ISSUE_AT,
            SYS_CONTEXT('USERENV', 'SESSION_USER'),
            SYSTIMESTAMP,
            L.ISSUE_LINE_ID,
            NULL
        FROM PRODUCTION_MATERIAL_ISSUE_LINES L
        JOIN PRODUCTION_MATERIAL_ISSUES H
          ON H.ISSUE_ID = L.ISSUE_ID
        JOIN PRODUCTION_ORDER_MATERIALS M
          ON M.PRODUCTION_ORDER_MATERIAL_ID =
             L.PRODUCTION_ORDER_MATERIAL_ID
        WHERE L.ISSUE_ID = p_issue_id
          AND M.PRODUCTION_ORDER_ID = v_order_id;

        v_insert_count := SQL%ROWCOUNT;

        IF v_insert_count <> v_line_count THEN
            RAISE_APPLICATION_ERROR(
                -20028,
                'Inventory movement count does not match issue line count.'
            );
        END IF;

        UPDATE PRODUCTION_MATERIAL_ISSUES
        SET ISSUE_STATUS = 'POSTED',
            POSTED_AT = SYSTIMESTAMP,
            POSTED_BY = SYS_CONTEXT('USERENV', 'SESSION_USER')
        WHERE ISSUE_ID = p_issue_id
          AND ISSUE_STATUS = 'DRAFT';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20029,
                'Material issue status update failed.'
            );
        END IF;

        DBMS_OUTPUT.PUT_LINE(
            'Material issue posted. Inventory movements created = '
            || v_insert_count
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PE_POST_ISSUE_SP;
            RAISE;
    END POST_MATERIAL_ISSUE;


    -- --------------------------------------------------------
    -- CREATE PRODUCTION OUTPUT
    -- --------------------------------------------------------

    PROCEDURE CREATE_PRODUCTION_OUTPUT (
        p_output_number        IN  VARCHAR2,
        p_production_order_id  IN  NUMBER,
        p_output_qty           IN  NUMBER,
        p_production_output_id OUT NUMBER
    )
    IS
        v_order_status PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
    BEGIN
        SAVEPOINT PE_CREATE_OUTPUT_SP;

        IF p_output_number IS NULL
           OR TRIM(p_output_number) IS NULL
        THEN
            RAISE_APPLICATION_ERROR(
                -20030,
                'Output number is required.'
            );
        END IF;

        IF p_output_qty IS NULL OR p_output_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(
                -20031,
                'Output quantity must be greater than zero.'
            );
        END IF;

        IF p_output_qty <> ROUND(p_output_qty, 3) THEN
            RAISE_APPLICATION_ERROR(
                -20032,
                'Output quantity cannot exceed three decimal places.'
            );
        END IF;

        IF p_output_qty > c_max_ledger_qty THEN
            RAISE_APPLICATION_ERROR(
                -20033,
                'Output quantity exceeds inventory ledger capacity.'
            );
        END IF;

        SELECT ORDER_STATUS
        INTO v_order_status
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
        FOR UPDATE;

        IF v_order_status <> 'IN_PROGRESS' THEN
            RAISE_APPLICATION_ERROR(
                -20034,
                'Production output requires an IN_PROGRESS order.'
            );
        END IF;

        INSERT INTO PRODUCTION_OUTPUTS (
            OUTPUT_NUMBER,
            PRODUCTION_ORDER_ID,
            OUTPUT_QTY,
            OUTPUT_STATUS
        )
        VALUES (
            TRIM(p_output_number),
            p_production_order_id,
            p_output_qty,
            'DRAFT'
        )
        RETURNING PRODUCTION_OUTPUT_ID
        INTO p_production_output_id;

        DBMS_OUTPUT.PUT_LINE(
            'Production output created. OUTPUT_ID = '
            || p_production_output_id
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PE_CREATE_OUTPUT_SP;
            RAISE;
    END CREATE_PRODUCTION_OUTPUT;


    -- --------------------------------------------------------
    -- POST PRODUCTION OUTPUT
    -- --------------------------------------------------------

    PROCEDURE POST_PRODUCTION_OUTPUT (
        p_production_output_id IN NUMBER
    )
    IS
        v_order_id        PRODUCTION_ORDERS.PRODUCTION_ORDER_ID%TYPE;
        v_order_status    PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
        v_item_id         PRODUCTION_ORDERS.ITEM_ID%TYPE;
        v_warehouse_id    PRODUCTION_ORDERS.WAREHOUSE_ID%TYPE;
        v_planned_qty     PRODUCTION_ORDERS.PLANNED_QTY%TYPE;
        v_completed_qty   PRODUCTION_ORDERS.COMPLETED_QTY%TYPE;
        v_actual_start    PRODUCTION_ORDERS.ACTUAL_START_DATE%TYPE;
        v_output_qty      PRODUCTION_OUTPUTS.OUTPUT_QTY%TYPE;
        v_output_status   PRODUCTION_OUTPUTS.OUTPUT_STATUS%TYPE;
        v_output_at       PRODUCTION_OUTPUTS.OUTPUT_AT%TYPE;
        v_posted_qty      NUMBER;
        v_new_completed   NUMBER;
        v_locked_item_id  ITEMS.ITEM_ID%TYPE;
        v_new_status      PRODUCTION_ORDERS.ORDER_STATUS%TYPE;
        v_quality_count   PLS_INTEGER;
    BEGIN
        SAVEPOINT PE_POST_OUTPUT_SP;

        -- Read owning order ID before acquiring locks.
        SELECT PRODUCTION_ORDER_ID
        INTO v_order_id
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_OUTPUT_ID = p_production_output_id;

        -- Lock production order first.
        SELECT
            ORDER_STATUS,
            ITEM_ID,
            WAREHOUSE_ID,
            PLANNED_QTY,
            COMPLETED_QTY,
            ACTUAL_START_DATE
        INTO
            v_order_status,
            v_item_id,
            v_warehouse_id,
            v_planned_qty,
            v_completed_qty,
            v_actual_start
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = v_order_id
        FOR UPDATE;

        IF v_order_status <> 'IN_PROGRESS' THEN
            RAISE_APPLICATION_ERROR(
                -20040,
                'Only IN_PROGRESS production orders can receive output.'
            );
        END IF;

        IF v_planned_qty <> ROUND(v_planned_qty, 3)
           OR v_planned_qty > c_max_ledger_qty
        THEN
            RAISE_APPLICATION_ERROR(
                -20041,
                'Planned production quantity cannot be fulfilled exactly '
                || 'with the three-decimal inventory ledger.'
            );
        END IF;

        -- Lock output header after order.
        SELECT
            OUTPUT_STATUS,
            OUTPUT_QTY,
            OUTPUT_AT
        INTO
            v_output_status,
            v_output_qty,
            v_output_at
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_OUTPUT_ID = p_production_output_id
        FOR UPDATE;

        IF v_output_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20042,
                'Only DRAFT production outputs can be posted.'
            );
        END IF;

        IF v_output_qty IS NULL
           OR v_output_qty <= 0
           OR v_output_qty <> ROUND(v_output_qty, 3)
           OR v_output_qty > c_max_ledger_qty
        THEN
            RAISE_APPLICATION_ERROR(
                -20043,
                'Output quantity is invalid for the inventory ledger.'
            );
        END IF;

        -- Verify production order quantity against posted output history.
        SELECT NVL(SUM(OUTPUT_QTY), 0)
        INTO v_posted_qty
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_ORDER_ID = v_order_id
          AND OUTPUT_STATUS = 'POSTED';

        IF v_posted_qty <> v_completed_qty THEN
            RAISE_APPLICATION_ERROR(
                -20044,
                'Completed quantity does not match posted output history.'
            );
        END IF;

        v_new_completed := v_completed_qty + v_output_qty;

        IF v_new_completed > v_planned_qty THEN
            RAISE_APPLICATION_ERROR(
                -20045,
                'Cumulative production output exceeds planned quantity.'
            );
        END IF;

        -- A completed order must have a recorded actual start date.
        IF v_new_completed = v_planned_qty
           AND v_actual_start IS NULL
        THEN
            RAISE_APPLICATION_ERROR(
                -20046,
                'Cannot complete production order without an actual start date. '
                || 'Start the order first.'
            );
        END IF;

        -- Lock finished-goods item row.
        SELECT ITEM_ID
        INTO v_locked_item_id
        FROM ITEMS
        WHERE ITEM_ID = v_item_id
        FOR UPDATE;

        -- M5.1 QUALITY GATE:
        -- Production output requires one matching PASS inspection.
        SELECT COUNT(*)
          INTO v_quality_count
          FROM QUALITY_INSPECTIONS
         WHERE PRODUCTION_OUTPUT_ID = p_production_output_id
           AND INSPECTION_TYPE = 'PRODUCTION'
           AND INSPECTION_STATUS = 'PASS'
           AND INSPECTED_QTY = v_output_qty;

        IF v_quality_count <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20049,
                'Production output posting blocked: a matching PASS quality inspection is required.'
            );
        END IF;

        -- Create production output inventory movement.
        INSERT INTO INVENTORY_MOVEMENTS (
            MOVEMENT_TYPE,
            SOURCE_RECEIPT_ID,
            SOURCE_RECEIPT_LINE_ID,
            ITEM_ID,
            WAREHOUSE_ID,
            QUANTITY,
            MOVEMENT_AT,
            POSTED_BY,
            CREATED_AT,
            SOURCE_PRODUCTION_ISSUE_LINE_ID,
            SOURCE_PRODUCTION_OUTPUT_ID
        )
        VALUES (
            'PRODUCTION_OUTPUT',
            NULL,
            NULL,
            v_item_id,
            v_warehouse_id,
            v_output_qty,
            v_output_at,
            SYS_CONTEXT('USERENV', 'SESSION_USER'),
            SYSTIMESTAMP,
            NULL,
            p_production_output_id
        );

        IF v_new_completed = v_planned_qty THEN
            v_new_status := 'COMPLETED';
        ELSE
            v_new_status := 'IN_PROGRESS';
        END IF;

        UPDATE PRODUCTION_OUTPUTS
        SET OUTPUT_STATUS = 'POSTED',
            POSTED_AT = SYSTIMESTAMP,
            POSTED_BY = SYS_CONTEXT('USERENV', 'SESSION_USER')
        WHERE PRODUCTION_OUTPUT_ID = p_production_output_id
          AND OUTPUT_STATUS = 'DRAFT';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20047,
                'Production output status update failed.'
            );
        END IF;

        UPDATE PRODUCTION_ORDERS
        SET COMPLETED_QTY = v_new_completed,
            ORDER_STATUS = v_new_status,
            ACTUAL_END_DATE =
                CASE
                    WHEN v_new_status = 'COMPLETED' THEN SYSDATE
                    ELSE ACTUAL_END_DATE
                END
        WHERE PRODUCTION_ORDER_ID = v_order_id;

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20048,
                'Production order completion update failed.'
            );
        END IF;

        DBMS_OUTPUT.PUT_LINE(
            'Production output posted. Output quantity = '
            || v_output_qty
        );

        DBMS_OUTPUT.PUT_LINE(
            'Cumulative completed quantity = '
            || v_new_completed
        );

        DBMS_OUTPUT.PUT_LINE(
            'Production order status = ' || v_new_status
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PE_POST_OUTPUT_SP;
            RAISE;
    END POST_PRODUCTION_OUTPUT;

END PKG_PRODUCTION_EXECUTION;
/

SHOW ERRORS PACKAGE BODY PKG_PRODUCTION_EXECUTION

-- ============================================================
-- 4. DEPLOYMENT VALIDATION
-- ============================================================

DECLARE
    v_spec_status USER_OBJECTS.STATUS%TYPE;
    v_body_status USER_OBJECTS.STATUS%TYPE;
BEGIN
    SELECT STATUS
    INTO v_spec_status
    FROM USER_OBJECTS
    WHERE OBJECT_NAME = 'PKG_PRODUCTION_EXECUTION'
      AND OBJECT_TYPE = 'PACKAGE';

    SELECT STATUS
    INTO v_body_status
    FROM USER_OBJECTS
    WHERE OBJECT_NAME = 'PKG_PRODUCTION_EXECUTION'
      AND OBJECT_TYPE = 'PACKAGE BODY';

    DBMS_OUTPUT.PUT_LINE(
        'PACKAGE STATUS: ' || v_spec_status
    );

    DBMS_OUTPUT.PUT_LINE(
        'PACKAGE BODY STATUS: ' || v_body_status
    );

    IF v_spec_status <> 'VALID'
       OR v_body_status <> 'VALID'
    THEN
        RAISE_APPLICATION_ERROR(
            -20090,
            'PKG_PRODUCTION_EXECUTION deployment validation failed.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'PKG_PRODUCTION_EXECUTION compiled and validated successfully.'
    );
END;
/

COLUMN OBJECT_NAME FORMAT A35
COLUMN OBJECT_TYPE FORMAT A15
COLUMN STATUS FORMAT A10

SELECT
    OBJECT_NAME,
    OBJECT_TYPE,
    STATUS
FROM USER_OBJECTS
WHERE OBJECT_NAME = 'PKG_PRODUCTION_EXECUTION'
ORDER BY OBJECT_TYPE;

EXIT SUCCESS