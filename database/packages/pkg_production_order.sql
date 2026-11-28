SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET DEFINE OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

PROMPT ============================================
PROMPT M4.3.2 - PKG_PRODUCTION_ORDER
PROMPT ============================================

DECLARE
    v_user VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_pdb  VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
BEGIN
    IF v_user <> 'MFG_DEPLOY_TEST' OR v_pdb <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(
            -20060,
            'SAFETY STOP: Run only as MFG_DEPLOY_TEST in FREEPDB1.'
        );
    END IF;
END;
/

CREATE OR REPLACE PACKAGE PKG_PRODUCTION_ORDER AS

    PROCEDURE CREATE_ORDER (
        p_order_number       IN  VARCHAR2,
        p_bom_id             IN  NUMBER,
        p_warehouse_id       IN  NUMBER,
        p_planned_qty        IN  NUMBER,
        p_planned_start_date IN  DATE,
        p_planned_end_date   IN  DATE,
        p_production_order_id OUT NUMBER
    );

    PROCEDURE UPDATE_ORDER (
        p_production_order_id IN NUMBER,
        p_warehouse_id        IN NUMBER,
        p_planned_qty         IN NUMBER,
        p_planned_start_date  IN DATE,
        p_planned_end_date    IN DATE
    );

    PROCEDURE RELEASE_ORDER (
        p_production_order_id IN NUMBER
    );

    PROCEDURE START_ORDER (
        p_production_order_id IN NUMBER
    );

    PROCEDURE CANCEL_ORDER (
        p_production_order_id IN NUMBER
    );

END PKG_PRODUCTION_ORDER;
/

CREATE OR REPLACE PACKAGE BODY PKG_PRODUCTION_ORDER AS

    PROCEDURE CREATE_ORDER (
        p_order_number        IN  VARCHAR2,
        p_bom_id              IN  NUMBER,
        p_warehouse_id        IN  NUMBER,
        p_planned_qty         IN  NUMBER,
        p_planned_start_date  IN  DATE,
        p_planned_end_date    IN  DATE,
        p_production_order_id OUT NUMBER
    ) IS
        v_parent_item_id NUMBER;
        v_bom_revision   VARCHAR2(30);
        v_bom_status     VARCHAR2(20);
        v_effective_from DATE;
        v_effective_to   DATE;
        v_item_type      VARCHAR2(10);
        v_uom_id         NUMBER;
        v_count          NUMBER;
    BEGIN
        SAVEPOINT PO_API_SP;

        IF p_order_number IS NULL OR TRIM(p_order_number) IS NULL
           OR p_bom_id IS NULL
           OR p_warehouse_id IS NULL
           OR p_planned_qty IS NULL
           OR p_planned_start_date IS NULL
        THEN
            RAISE_APPLICATION_ERROR(-20201,
                'Order number, BOM, warehouse, quantity and planned start date are required.');
        END IF;

        IF p_planned_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(-20202,
                'Planned production quantity must be greater than zero.');
        END IF;

        IF p_planned_end_date IS NOT NULL
           AND p_planned_end_date < p_planned_start_date
        THEN
            RAISE_APPLICATION_ERROR(-20203,
                'Planned end date cannot be earlier than planned start date.');
        END IF;

        BEGIN
            SELECT PARENT_ITEM_ID, BOM_REVISION, BOM_STATUS,
                   EFFECTIVE_FROM, EFFECTIVE_TO
            INTO v_parent_item_id, v_bom_revision, v_bom_status,
                 v_effective_from, v_effective_to
            FROM BOM_HEADERS
            WHERE BOM_ID = p_bom_id
            FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20204, 'BOM does not exist.');
        END;

        IF v_bom_status <> 'ACTIVE' THEN
            RAISE_APPLICATION_ERROR(-20205,
                'Production order requires an ACTIVE BOM.');
        END IF;

        IF p_planned_start_date < v_effective_from
           OR (v_effective_to IS NOT NULL
               AND p_planned_start_date > v_effective_to)
        THEN
            RAISE_APPLICATION_ERROR(-20206,
                'BOM is not effective on the planned production start date.');
        END IF;

        BEGIN
            SELECT ITEM_TYPE, UOM_ID
            INTO v_item_type, v_uom_id
            FROM ITEMS
            WHERE ITEM_ID = v_parent_item_id;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20207,
                    'BOM parent item does not exist.');
        END;

        IF v_item_type <> 'FINISHED' THEN
            RAISE_APPLICATION_ERROR(-20208,
                'BOM parent item must be a FINISHED item.');
        END IF;

        SELECT COUNT(*)
        INTO v_count
        FROM WAREHOUSES
        WHERE WAREHOUSE_ID = p_warehouse_id;

        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20209,
                'Specified production warehouse does not exist.');
        END IF;

        INSERT INTO PRODUCTION_ORDERS (
            ORDER_NUMBER,
            BOM_ID,
            BOM_REVISION,
            ITEM_ID,
            PRODUCTION_UOM_ID,
            WAREHOUSE_ID,
            PLANNED_QTY,
            COMPLETED_QTY,
            ORDER_STATUS,
            PLANNED_START_DATE,
            PLANNED_END_DATE,
            CREATED_BY
        )
        VALUES (
            TRIM(p_order_number),
            p_bom_id,
            v_bom_revision,
            v_parent_item_id,
            v_uom_id,
            p_warehouse_id,
            p_planned_qty,
            0,
            'DRAFT',
            p_planned_start_date,
            p_planned_end_date,
            SYS_CONTEXT('USERENV', 'SESSION_USER')
        )
        RETURNING PRODUCTION_ORDER_ID
        INTO p_production_order_id;

        DBMS_OUTPUT.PUT_LINE(
            'Production order created. ID = ' || p_production_order_id
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PO_API_SP;
            RAISE;
    END CREATE_ORDER;


    PROCEDURE UPDATE_ORDER (
        p_production_order_id IN NUMBER,
        p_warehouse_id        IN NUMBER,
        p_planned_qty         IN NUMBER,
        p_planned_start_date  IN DATE,
        p_planned_end_date    IN DATE
    ) IS
        v_status VARCHAR2(20);
        v_count  NUMBER;
    BEGIN
        SAVEPOINT PO_API_SP;

        IF p_planned_qty IS NULL OR p_planned_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(-20210,
                'Planned production quantity must be greater than zero.');
        END IF;

        IF p_planned_start_date IS NULL THEN
            RAISE_APPLICATION_ERROR(-20211,
                'Planned start date is required.');
        END IF;

        IF p_planned_end_date IS NOT NULL
           AND p_planned_end_date < p_planned_start_date
        THEN
            RAISE_APPLICATION_ERROR(-20212,
                'Planned end date cannot be earlier than planned start date.');
        END IF;

        SELECT ORDER_STATUS
        INTO v_status
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
        FOR UPDATE;

        IF v_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(-20213,
                'Only DRAFT production orders can be updated.');
        END IF;

        SELECT COUNT(*)
        INTO v_count
        FROM WAREHOUSES
        WHERE WAREHOUSE_ID = p_warehouse_id;

        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20214,
                'Specified production warehouse does not exist.');
        END IF;

        UPDATE PRODUCTION_ORDERS
        SET WAREHOUSE_ID       = p_warehouse_id,
            PLANNED_QTY        = p_planned_qty,
            PLANNED_START_DATE = p_planned_start_date,
            PLANNED_END_DATE   = p_planned_end_date
        WHERE PRODUCTION_ORDER_ID = p_production_order_id;

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO PO_API_SP;
            RAISE_APPLICATION_ERROR(-20215,
                'Production order does not exist.');
        WHEN OTHERS THEN
            ROLLBACK TO PO_API_SP;
            RAISE;
    END UPDATE_ORDER;


    PROCEDURE RELEASE_ORDER (
        p_production_order_id IN NUMBER
    ) IS
        v_bom_id          NUMBER;
        v_order_item_id   NUMBER;
        v_order_revision  VARCHAR2(30);
        v_planned_qty     NUMBER;
        v_start_date      DATE;
        v_order_status    VARCHAR2(20);
        v_parent_item_id  NUMBER;
        v_bom_revision    VARCHAR2(30);
        v_bom_status      VARCHAR2(20);
        v_effective_from  DATE;
        v_effective_to    DATE;
        v_component_count NUMBER;
        v_invalid_count   NUMBER;
        v_inserted_count  NUMBER;
    BEGIN
        SAVEPOINT PO_API_SP;

        BEGIN
            SELECT BOM_ID, ITEM_ID, BOM_REVISION, PLANNED_QTY,
                   PLANNED_START_DATE, ORDER_STATUS
            INTO v_bom_id, v_order_item_id, v_order_revision,
                 v_planned_qty, v_start_date, v_order_status
            FROM PRODUCTION_ORDERS
            WHERE PRODUCTION_ORDER_ID = p_production_order_id
            FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20220,
                    'Production order does not exist.');
        END;

        IF v_order_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(-20221,
                'Only DRAFT production orders can be released.');
        END IF;

        BEGIN
            SELECT PARENT_ITEM_ID, BOM_REVISION, BOM_STATUS,
                   EFFECTIVE_FROM, EFFECTIVE_TO
            INTO v_parent_item_id, v_bom_revision, v_bom_status,
                 v_effective_from, v_effective_to
            FROM BOM_HEADERS
            WHERE BOM_ID = v_bom_id
            FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20222,
                    'Production order BOM no longer exists.');
        END;

        IF v_bom_status <> 'ACTIVE'
           OR v_bom_revision <> v_order_revision
           OR v_parent_item_id <> v_order_item_id
        THEN
            RAISE_APPLICATION_ERROR(-20223,
                'BOM status, revision or parent item no longer matches the order.');
        END IF;

        IF v_start_date < v_effective_from
           OR (v_effective_to IS NOT NULL
               AND v_start_date > v_effective_to)
        THEN
            RAISE_APPLICATION_ERROR(-20224,
                'BOM is not effective on the planned production start date.');
        END IF;

        SELECT COUNT(*)
        INTO v_component_count
        FROM BOM_COMPONENTS
        WHERE BOM_ID = v_bom_id;

        IF v_component_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20225,
                'Cannot release an order with an empty BOM.');
        END IF;

        SELECT COUNT(*)
        INTO v_invalid_count
        FROM BOM_COMPONENTS BC
        JOIN ITEMS I
          ON I.ITEM_ID = BC.COMPONENT_ITEM_ID
        WHERE BC.BOM_ID = v_bom_id
          AND I.ITEM_TYPE <> 'RAW';

        IF v_invalid_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20226,
                'BOM contains a component that is not a RAW item.');
        END IF;

        INSERT INTO PRODUCTION_ORDER_MATERIALS (
            PRODUCTION_ORDER_ID,
            SOURCE_BOM_COMPONENT_ID,
            LINE_NUMBER,
            COMPONENT_ITEM_ID,
            COMPONENT_UOM_ID,
            REQUIRED_QTY_PER_UNIT,
            PLANNED_REQUIRED_QTY,
            CREATED_BY
        )
        SELECT
            p_production_order_id,
            BC.BOM_COMPONENT_ID,
            BC.LINE_NUMBER,
            BC.COMPONENT_ITEM_ID,
            I.UOM_ID,
            BC.REQUIRED_QTY,
            ROUND(BC.REQUIRED_QTY * v_planned_qty, 6),
            SYS_CONTEXT('USERENV', 'SESSION_USER')
        FROM BOM_COMPONENTS BC
        JOIN ITEMS I
          ON I.ITEM_ID = BC.COMPONENT_ITEM_ID
        WHERE BC.BOM_ID = v_bom_id
        ORDER BY BC.LINE_NUMBER;

        v_inserted_count := SQL%ROWCOUNT;

        IF v_inserted_count <> v_component_count THEN
            RAISE_APPLICATION_ERROR(-20227,
                'Material snapshot count does not match BOM component count.');
        END IF;

        UPDATE PRODUCTION_ORDERS
        SET ORDER_STATUS = 'RELEASED',
            RELEASED_AT  = SYSTIMESTAMP,
            RELEASED_BY  = SYS_CONTEXT('USERENV', 'SESSION_USER')
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
          AND ORDER_STATUS = 'DRAFT';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20228,
                'Production order release status update failed.');
        END IF;

        DBMS_OUTPUT.PUT_LINE(
            'Production order released. Material snapshot rows = '
            || v_inserted_count
        );

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO PO_API_SP;
            RAISE;
    END RELEASE_ORDER;


    PROCEDURE START_ORDER (
        p_production_order_id IN NUMBER
    ) IS
        v_status VARCHAR2(20);
        v_count  NUMBER;
    BEGIN
        SAVEPOINT PO_API_SP;

        SELECT ORDER_STATUS
        INTO v_status
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
        FOR UPDATE;

        IF v_status <> 'RELEASED' THEN
            RAISE_APPLICATION_ERROR(-20230,
                'Only RELEASED production orders can be started.');
        END IF;

        SELECT COUNT(*)
        INTO v_count
        FROM PRODUCTION_ORDER_MATERIALS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id;

        IF v_count = 0 THEN
            RAISE_APPLICATION_ERROR(-20231,
                'Production order has no material snapshot.');
        END IF;

        UPDATE PRODUCTION_ORDERS
        SET ORDER_STATUS = 'IN_PROGRESS',
            ACTUAL_START_DATE = SYSDATE
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
          AND ORDER_STATUS = 'RELEASED';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20232,
                'Production order start status update failed.');
        END IF;

        DBMS_OUTPUT.PUT_LINE('Production order started.');

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO PO_API_SP;
            RAISE_APPLICATION_ERROR(-20233,
                'Production order does not exist.');
        WHEN OTHERS THEN
            ROLLBACK TO PO_API_SP;
            RAISE;
    END START_ORDER;


    PROCEDURE CANCEL_ORDER (
        p_production_order_id IN NUMBER
    ) IS
        v_status       VARCHAR2(20);
        v_completed_qty NUMBER;
    BEGIN
        SAVEPOINT PO_API_SP;

        SELECT ORDER_STATUS, COMPLETED_QTY
        INTO v_status, v_completed_qty
        FROM PRODUCTION_ORDERS
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
        FOR UPDATE;

        IF v_status NOT IN ('DRAFT', 'RELEASED') THEN
            RAISE_APPLICATION_ERROR(-20240,
                'Only DRAFT or RELEASED production orders can be cancelled.');
        END IF;

        IF v_completed_qty <> 0 THEN
            RAISE_APPLICATION_ERROR(-20241,
                'Production order with completed quantity cannot be cancelled.');
        END IF;

        UPDATE PRODUCTION_ORDERS
        SET ORDER_STATUS = 'CANCELLED'
        WHERE PRODUCTION_ORDER_ID = p_production_order_id
          AND ORDER_STATUS IN ('DRAFT', 'RELEASED');

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(-20242,
                'Production order cancellation failed.');
        END IF;

        DBMS_OUTPUT.PUT_LINE('Production order cancelled.');

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO PO_API_SP;
            RAISE_APPLICATION_ERROR(-20243,
                'Production order does not exist.');
        WHEN OTHERS THEN
            ROLLBACK TO PO_API_SP;
            RAISE;
    END CANCEL_ORDER;

END PKG_PRODUCTION_ORDER;
/

SHOW ERRORS PACKAGE PKG_PRODUCTION_ORDER
SHOW ERRORS PACKAGE BODY PKG_PRODUCTION_ORDER

PROMPT ============================================
PROMPT M4.3.2 PACKAGE INSTALLATION FINISHED
PROMPT ============================================

EXIT SUCCESS
