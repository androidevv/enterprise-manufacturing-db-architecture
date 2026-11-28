WHENEVER SQLERROR EXIT SQL.SQLCODE
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET DEFINE OFF

DECLARE
    v_user VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_con  VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
BEGIN
    IF v_user <> 'MFG_DEPLOY_TEST'
       OR v_con <> 'FREEPDB1'
    THEN
        RAISE_APPLICATION_ERROR(
            -20060,
            'Deployment restricted to MFG_DEPLOY_TEST on FREEPDB1'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Deployment environment verified: ' || v_user || ' / ' || v_con
    );
END;
/

CREATE OR REPLACE PACKAGE PKG_BOM_MANAGEMENT AS

    PROCEDURE CREATE_BOM (
        p_parent_item_id IN NUMBER,
        p_bom_revision   IN VARCHAR2,
        p_effective_from IN DATE,
        p_effective_to   IN DATE,
        p_bom_id         OUT NUMBER
    );

    PROCEDURE ADD_COMPONENT (
        p_bom_id           IN NUMBER,
        p_line_number      IN NUMBER,
        p_component_item_id IN NUMBER,
        p_required_qty     IN NUMBER
    );

    PROCEDURE ACTIVATE_BOM (
        p_bom_id IN NUMBER
    );

    PROCEDURE OBSOLETE_BOM (
        p_bom_id IN NUMBER
    );

END PKG_BOM_MANAGEMENT;
/

CREATE OR REPLACE PACKAGE BODY PKG_BOM_MANAGEMENT AS

    PROCEDURE CREATE_BOM (
        p_parent_item_id IN NUMBER,
        p_bom_revision   IN VARCHAR2,
        p_effective_from IN DATE,
        p_effective_to   IN DATE,
        p_bom_id         OUT NUMBER
    )
    IS
        v_item_type ITEMS.ITEM_TYPE%TYPE;
    BEGIN
        SAVEPOINT BOM_MGMT_SP;

        IF p_parent_item_id IS NULL
           OR p_bom_revision IS NULL
           OR p_effective_from IS NULL
        THEN
            RAISE_APPLICATION_ERROR(
                -20101,
                'Parent item, revision and effective-from date are required'
            );
        END IF;

        IF p_effective_to IS NOT NULL
           AND p_effective_to < p_effective_from
        THEN
            RAISE_APPLICATION_ERROR(
                -20102,
                'Effective-to date cannot precede effective-from date'
            );
        END IF;

        SELECT ITEM_TYPE
        INTO v_item_type
        FROM ITEMS
        WHERE ITEM_ID = p_parent_item_id;

        IF v_item_type <> 'FINISHED' THEN
            RAISE_APPLICATION_ERROR(
                -20103,
                'BOM parent must be a FINISHED item'
            );
        END IF;

        INSERT INTO BOM_HEADERS (
            PARENT_ITEM_ID,
            BOM_REVISION,
            BOM_STATUS,
            EFFECTIVE_FROM,
            EFFECTIVE_TO
        )
        VALUES (
            p_parent_item_id,
            p_bom_revision,
            'DRAFT',
            p_effective_from,
            p_effective_to
        )
        RETURNING BOM_ID INTO p_bom_id;

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE_APPLICATION_ERROR(-20104, 'Parent item does not exist');

        WHEN OTHERS THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE;
    END CREATE_BOM;


    PROCEDURE ADD_COMPONENT (
        p_bom_id            IN NUMBER,
        p_line_number       IN NUMBER,
        p_component_item_id IN NUMBER,
        p_required_qty      IN NUMBER
    )
    IS
        v_parent_item_id BOM_HEADERS.PARENT_ITEM_ID%TYPE;
        v_bom_status     BOM_HEADERS.BOM_STATUS%TYPE;
        v_item_type      ITEMS.ITEM_TYPE%TYPE;
    BEGIN
        SAVEPOINT BOM_MGMT_SP;

        IF p_line_number IS NULL OR p_line_number <= 0 THEN
            RAISE_APPLICATION_ERROR(
                -20105,
                'Component line number must be greater than zero'
            );
        END IF;

        IF p_required_qty IS NULL OR p_required_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(
                -20106,
                'Required component quantity must be greater than zero'
            );
        END IF;

        SELECT PARENT_ITEM_ID, BOM_STATUS
        INTO v_parent_item_id, v_bom_status
        FROM BOM_HEADERS
        WHERE BOM_ID = p_bom_id
        FOR UPDATE;

        IF v_bom_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20107,
                'Components can only be added to a DRAFT BOM'
            );
        END IF;

        IF p_component_item_id = v_parent_item_id THEN
            RAISE_APPLICATION_ERROR(
                -20108,
                'A BOM cannot contain its own parent item'
            );
        END IF;

        SELECT ITEM_TYPE
        INTO v_item_type
        FROM ITEMS
        WHERE ITEM_ID = p_component_item_id;

        IF v_item_type <> 'RAW' THEN
            RAISE_APPLICATION_ERROR(
                -20109,
                'BOM components must be RAW items'
            );
        END IF;

        INSERT INTO BOM_COMPONENTS (
            BOM_ID,
            LINE_NUMBER,
            COMPONENT_ITEM_ID,
            REQUIRED_QTY
        )
        VALUES (
            p_bom_id,
            p_line_number,
            p_component_item_id,
            p_required_qty
        );

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE_APPLICATION_ERROR(
                -20110,
                'BOM or component item does not exist'
            );

        WHEN OTHERS THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE;
    END ADD_COMPONENT;


    PROCEDURE ACTIVATE_BOM (
        p_bom_id IN NUMBER
    )
    IS
        v_parent_item_id BOM_HEADERS.PARENT_ITEM_ID%TYPE;
        v_lock_item_id   ITEMS.ITEM_ID%TYPE;
        v_bom_status     BOM_HEADERS.BOM_STATUS%TYPE;
        v_effective_from BOM_HEADERS.EFFECTIVE_FROM%TYPE;
        v_effective_to   BOM_HEADERS.EFFECTIVE_TO%TYPE;
        v_component_count NUMBER;
        v_invalid_count   NUMBER;
        v_overlap_count   NUMBER;
    BEGIN
        SAVEPOINT BOM_MGMT_SP;

        -- Read parent ID, then serialize activation by locking the parent.
        SELECT PARENT_ITEM_ID
        INTO v_parent_item_id
        FROM BOM_HEADERS
        WHERE BOM_ID = p_bom_id;

        SELECT ITEM_ID
        INTO v_lock_item_id
        FROM ITEMS
        WHERE ITEM_ID = v_parent_item_id
        FOR UPDATE;

        -- Lock the BOM header after acquiring the parent-item lock.
        SELECT BOM_STATUS, EFFECTIVE_FROM, EFFECTIVE_TO
        INTO v_bom_status, v_effective_from, v_effective_to
        FROM BOM_HEADERS
        WHERE BOM_ID = p_bom_id
        FOR UPDATE;

        IF v_bom_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20111,
                'Only a DRAFT BOM can be activated'
            );
        END IF;

        SELECT COUNT(*)
        INTO v_component_count
        FROM BOM_COMPONENTS
        WHERE BOM_ID = p_bom_id;

        IF v_component_count = 0 THEN
            RAISE_APPLICATION_ERROR(
                -20112,
                'A BOM must contain at least one component before activation'
            );
        END IF;

        SELECT COUNT(*)
        INTO v_invalid_count
        FROM BOM_COMPONENTS BC
        JOIN ITEMS I
          ON I.ITEM_ID = BC.COMPONENT_ITEM_ID
        WHERE BC.BOM_ID = p_bom_id
          AND (
                I.ITEM_TYPE <> 'RAW'
                OR BC.COMPONENT_ITEM_ID = v_parent_item_id
                OR BC.REQUIRED_QTY <= 0
              );

        IF v_invalid_count > 0 THEN
            RAISE_APPLICATION_ERROR(
                -20113,
                'BOM contains an invalid component'
            );
        END IF;

        SELECT COUNT(*)
        INTO v_overlap_count
        FROM BOM_HEADERS B
        WHERE B.PARENT_ITEM_ID = v_parent_item_id
          AND B.BOM_STATUS = 'ACTIVE'
          AND B.BOM_ID <> p_bom_id
          AND B.EFFECTIVE_FROM <=
              NVL(v_effective_to, DATE '9999-12-31')
          AND NVL(B.EFFECTIVE_TO, DATE '9999-12-31') >=
              v_effective_from;

        IF v_overlap_count > 0 THEN
            RAISE_APPLICATION_ERROR(
                -20114,
                'Another ACTIVE BOM revision overlaps this effective period'
            );
        END IF;

        UPDATE BOM_HEADERS
        SET BOM_STATUS = 'ACTIVE'
        WHERE BOM_ID = p_bom_id
          AND BOM_STATUS = 'DRAFT';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20115,
                'BOM activation failed because its status changed'
            );
        END IF;

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE_APPLICATION_ERROR(-20116, 'BOM or parent item does not exist');

        WHEN OTHERS THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE;
    END ACTIVATE_BOM;


    PROCEDURE OBSOLETE_BOM (
        p_bom_id IN NUMBER
    )
    IS
        v_parent_item_id BOM_HEADERS.PARENT_ITEM_ID%TYPE;
        v_lock_item_id   ITEMS.ITEM_ID%TYPE;
        v_bom_status     BOM_HEADERS.BOM_STATUS%TYPE;
    BEGIN
        SAVEPOINT BOM_MGMT_SP;

        SELECT PARENT_ITEM_ID
        INTO v_parent_item_id
        FROM BOM_HEADERS
        WHERE BOM_ID = p_bom_id;

        SELECT ITEM_ID
        INTO v_lock_item_id
        FROM ITEMS
        WHERE ITEM_ID = v_parent_item_id
        FOR UPDATE;

        SELECT BOM_STATUS
        INTO v_bom_status
        FROM BOM_HEADERS
        WHERE BOM_ID = p_bom_id
        FOR UPDATE;

        IF v_bom_status <> 'ACTIVE' THEN
            RAISE_APPLICATION_ERROR(
                -20117,
                'Only an ACTIVE BOM can be made OBSOLETE'
            );
        END IF;

        UPDATE BOM_HEADERS
        SET BOM_STATUS = 'OBSOLETE'
        WHERE BOM_ID = p_bom_id
          AND BOM_STATUS = 'ACTIVE';

        IF SQL%ROWCOUNT <> 1 THEN
            RAISE_APPLICATION_ERROR(
                -20118,
                'BOM obsolescence failed because its status changed'
            );
        END IF;

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE_APPLICATION_ERROR(-20119, 'BOM or parent item does not exist');

        WHEN OTHERS THEN
            ROLLBACK TO BOM_MGMT_SP;
            RAISE;
    END OBSOLETE_BOM;

END PKG_BOM_MANAGEMENT;
/

SHOW ERRORS PACKAGE PKG_BOM_MANAGEMENT
SHOW ERRORS PACKAGE BODY PKG_BOM_MANAGEMENT

PROMPT PKG_BOM_MANAGEMENT installation script completed.
