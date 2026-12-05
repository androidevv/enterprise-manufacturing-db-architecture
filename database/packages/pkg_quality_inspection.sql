-- ============================================================
-- M5.1 - QUALITY INSPECTION PACKAGE
-- Target: MFG_DEPLOY_TEST / FREEPDB1 ONLY
--
-- Purpose:
--   Create incoming-material and production-output inspections.
--   Record PASS / FAIL inspection results.
--
-- Transaction behavior:
--   - No COMMIT or ROLLBACK is issued.
--   - Each procedure uses a savepoint and rolls back only its
--     own work if an error occurs.
--   - The caller controls the final transaction.
--
-- Deployment:
--   Review this script before execution.
--   Run as MFG_DEPLOY_TEST in FREEPDB1.
-- ============================================================

SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- 1. PACKAGE SPECIFICATION
-- ------------------------------------------------------------

CREATE OR REPLACE PACKAGE PKG_QUALITY_INSPECTION AS

    PROCEDURE CREATE_INCOMING_INSPECTION (
        p_receipt_line_id IN  GOODS_RECEIPT_LINES.RECEIPT_LINE_ID%TYPE,
        p_inspected_qty   IN  QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE,
        p_inspection_id   OUT QUALITY_INSPECTIONS.INSPECTION_ID%TYPE
    );

    PROCEDURE CREATE_PRODUCTION_INSPECTION (
        p_production_output_id IN  PRODUCTION_OUTPUTS.PRODUCTION_OUTPUT_ID%TYPE,
        p_inspected_qty        IN  QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE,
        p_inspection_id        OUT QUALITY_INSPECTIONS.INSPECTION_ID%TYPE
    );

    PROCEDURE RECORD_RESULT (
        p_inspection_id IN QUALITY_INSPECTIONS.INSPECTION_ID%TYPE,
        p_result        IN VARCHAR2,
        p_remarks       IN QUALITY_INSPECTIONS.INSPECTION_REMARKS%TYPE DEFAULT NULL
    );

END PKG_QUALITY_INSPECTION;
/

-- ------------------------------------------------------------
-- 2. PACKAGE BODY
-- ------------------------------------------------------------

CREATE OR REPLACE PACKAGE BODY PKG_QUALITY_INSPECTION AS

    PROCEDURE CREATE_INCOMING_INSPECTION (
        p_receipt_line_id IN  GOODS_RECEIPT_LINES.RECEIPT_LINE_ID%TYPE,
        p_inspected_qty   IN  QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE,
        p_inspection_id   OUT QUALITY_INSPECTIONS.INSPECTION_ID%TYPE
    ) IS
        v_received_qty GOODS_RECEIPT_LINES.RECEIVED_QTY%TYPE;
        v_receipt_status GOODS_RECEIPTS.STATUS%TYPE;
    BEGIN
        SAVEPOINT QI_CREATE_INCOMING_SP;

        IF p_receipt_line_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20101, 'Receipt line ID is required.');
        END IF;

        IF p_inspected_qty IS NULL OR p_inspected_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(-20102, 'Inspected quantity must be greater than zero.');
        END IF;

        -- Lock the receipt header so receipt posting cannot proceed
        -- concurrently while this inspection is being created.
        SELECT
            gr.STATUS,
            grl.RECEIVED_QTY
        INTO
            v_receipt_status,
            v_received_qty
        FROM GOODS_RECEIPTS gr
        JOIN GOODS_RECEIPT_LINES grl
          ON grl.RECEIPT_ID = gr.RECEIPT_ID
        WHERE grl.RECEIPT_LINE_ID = p_receipt_line_id
        FOR UPDATE OF gr.STATUS;

        IF v_receipt_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20103,
                'Incoming inspection can only be created for a DRAFT receipt.'
            );
        END IF;

        IF p_inspected_qty <> v_received_qty THEN
            RAISE_APPLICATION_ERROR(
                -20104,
                'Inspected quantity must equal the receipt line received quantity.'
            );
        END IF;

        INSERT INTO QUALITY_INSPECTIONS (
            INSPECTION_TYPE,
            RECEIPT_LINE_ID,
            PRODUCTION_OUTPUT_ID,
            INSPECTION_STATUS,
            INSPECTED_QTY
        )
        VALUES (
            'INCOMING',
            p_receipt_line_id,
            NULL,
            'PENDING',
            p_inspected_qty
        )
        RETURNING INSPECTION_ID INTO p_inspection_id;

        DBMS_OUTPUT.PUT_LINE(
            'Incoming inspection created. INSPECTION_ID = ' || p_inspection_id
        );

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO QI_CREATE_INCOMING_SP;
            RAISE_APPLICATION_ERROR(-20105, 'Receipt line was not found.');

        WHEN OTHERS THEN
            ROLLBACK TO QI_CREATE_INCOMING_SP;
            RAISE;
    END CREATE_INCOMING_INSPECTION;


    PROCEDURE CREATE_PRODUCTION_INSPECTION (
        p_production_output_id IN  PRODUCTION_OUTPUTS.PRODUCTION_OUTPUT_ID%TYPE,
        p_inspected_qty        IN  QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE,
        p_inspection_id        OUT QUALITY_INSPECTIONS.INSPECTION_ID%TYPE
    ) IS
        v_output_qty PRODUCTION_OUTPUTS.OUTPUT_QTY%TYPE;
        v_output_status PRODUCTION_OUTPUTS.OUTPUT_STATUS%TYPE;
    BEGIN
        SAVEPOINT QI_CREATE_PRODUCTION_SP;

        IF p_production_output_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20106, 'Production output ID is required.');
        END IF;

        IF p_inspected_qty IS NULL OR p_inspected_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(-20107, 'Inspected quantity must be greater than zero.');
        END IF;

        -- Lock the output so production posting cannot proceed
        -- concurrently while this inspection is being created.
        SELECT
            OUTPUT_QTY,
            OUTPUT_STATUS
        INTO
            v_output_qty,
            v_output_status
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_OUTPUT_ID = p_production_output_id
        FOR UPDATE;

        IF v_output_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20108,
                'Production inspection can only be created for a DRAFT output.'
            );
        END IF;

        IF p_inspected_qty <> v_output_qty THEN
            RAISE_APPLICATION_ERROR(
                -20109,
                'Inspected quantity must equal the production output quantity.'
            );
        END IF;

        INSERT INTO QUALITY_INSPECTIONS (
            INSPECTION_TYPE,
            RECEIPT_LINE_ID,
            PRODUCTION_OUTPUT_ID,
            INSPECTION_STATUS,
            INSPECTED_QTY
        )
        VALUES (
            'PRODUCTION',
            NULL,
            p_production_output_id,
            'PENDING',
            p_inspected_qty
        )
        RETURNING INSPECTION_ID INTO p_inspection_id;

        DBMS_OUTPUT.PUT_LINE(
            'Production inspection created. INSPECTION_ID = ' || p_inspection_id
        );

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO QI_CREATE_PRODUCTION_SP;
            RAISE_APPLICATION_ERROR(-20110, 'Production output was not found.');

        WHEN OTHERS THEN
            ROLLBACK TO QI_CREATE_PRODUCTION_SP;
            RAISE;
    END CREATE_PRODUCTION_INSPECTION;


    PROCEDURE RECORD_RESULT (
        p_inspection_id IN QUALITY_INSPECTIONS.INSPECTION_ID%TYPE,
        p_result        IN VARCHAR2,
        p_remarks       IN QUALITY_INSPECTIONS.INSPECTION_REMARKS%TYPE DEFAULT NULL
    ) IS
        v_inspection_type QUALITY_INSPECTIONS.INSPECTION_TYPE%TYPE;
        v_receipt_line_id QUALITY_INSPECTIONS.RECEIPT_LINE_ID%TYPE;
        v_production_output_id QUALITY_INSPECTIONS.PRODUCTION_OUTPUT_ID%TYPE;
        v_inspected_qty QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE;
        v_inspection_status QUALITY_INSPECTIONS.INSPECTION_STATUS%TYPE;

        v_source_qty NUMBER;
        v_source_status VARCHAR2(20);
    BEGIN
        SAVEPOINT QI_RECORD_RESULT_SP;

        IF p_inspection_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20111, 'Inspection ID is required.');
        END IF;

        IF p_result IS NULL OR UPPER(TRIM(p_result)) NOT IN ('PASS', 'FAIL') THEN
            RAISE_APPLICATION_ERROR(-20112, 'Inspection result must be PASS or FAIL.');
        END IF;

        IF UPPER(TRIM(p_result)) = 'FAIL'
           AND (p_remarks IS NULL OR LENGTH(TRIM(p_remarks)) = 0) THEN
            RAISE_APPLICATION_ERROR(
                -20113,
                'Remarks are required when an inspection fails.'
            );
        END IF;

        -- Read the source reference first without locking the inspection.
        -- Source rows are locked before the inspection row to maintain
        -- the same lock order as the posting procedures.
        SELECT
            INSPECTION_TYPE,
            RECEIPT_LINE_ID,
            PRODUCTION_OUTPUT_ID,
            INSPECTED_QTY
        INTO
            v_inspection_type,
            v_receipt_line_id,
            v_production_output_id,
            v_inspected_qty
        FROM QUALITY_INSPECTIONS
        WHERE INSPECTION_ID = p_inspection_id;

        IF v_inspection_type = 'INCOMING' THEN

            SELECT
                grl.RECEIVED_QTY,
                gr.STATUS
            INTO
                v_source_qty,
                v_source_status
            FROM GOODS_RECEIPT_LINES grl
            JOIN GOODS_RECEIPTS gr
              ON gr.RECEIPT_ID = grl.RECEIPT_ID
            WHERE grl.RECEIPT_LINE_ID = v_receipt_line_id
            FOR UPDATE OF gr.STATUS;

            IF v_source_status <> 'DRAFT' THEN
                RAISE_APPLICATION_ERROR(
                    -20114,
                    'Incoming inspection result can only be recorded while the receipt is DRAFT.'
                );
            END IF;

        ELSIF v_inspection_type = 'PRODUCTION' THEN

            SELECT
                OUTPUT_QTY,
                OUTPUT_STATUS
            INTO
                v_source_qty,
                v_source_status
            FROM PRODUCTION_OUTPUTS
            WHERE PRODUCTION_OUTPUT_ID = v_production_output_id
            FOR UPDATE;

            IF v_source_status <> 'DRAFT' THEN
                RAISE_APPLICATION_ERROR(
                    -20115,
                    'Production inspection result can only be recorded while the output is DRAFT.'
                );
            END IF;

        ELSE
            RAISE_APPLICATION_ERROR(-20116, 'Unsupported inspection type.');
        END IF;

        IF v_source_qty <> v_inspected_qty THEN
            RAISE_APPLICATION_ERROR(
                -20117,
                'Inspection quantity no longer matches its source quantity.'
            );
        END IF;

        -- Lock and re-check the inspection after locking its source.
        SELECT INSPECTION_STATUS
        INTO v_inspection_status
        FROM QUALITY_INSPECTIONS
        WHERE INSPECTION_ID = p_inspection_id
        FOR UPDATE;

        IF v_inspection_status <> 'PENDING' THEN
            RAISE_APPLICATION_ERROR(
                -20118,
                'Only PENDING inspections can receive a result.'
            );
        END IF;

        UPDATE QUALITY_INSPECTIONS
        SET
            INSPECTION_STATUS = UPPER(TRIM(p_result)),
            INSPECTION_REMARKS = p_remarks,
            INSPECTED_AT = SYSTIMESTAMP,
            INSPECTED_BY = SYS_CONTEXT('USERENV', 'SESSION_USER')
        WHERE INSPECTION_ID = p_inspection_id;

        DBMS_OUTPUT.PUT_LINE(
            'Inspection result recorded. INSPECTION_ID = ' ||
            p_inspection_id || ', RESULT = ' || UPPER(TRIM(p_result))
        );

    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            ROLLBACK TO QI_RECORD_RESULT_SP;
            RAISE_APPLICATION_ERROR(-20119, 'Inspection or its source record was not found.');

        WHEN OTHERS THEN
            ROLLBACK TO QI_RECORD_RESULT_SP;
            RAISE;
    END RECORD_RESULT;

END PKG_QUALITY_INSPECTION;
/

-- ------------------------------------------------------------
-- 3. DEPLOYMENT VALIDATION
-- ------------------------------------------------------------

SHOW ERRORS PACKAGE PKG_QUALITY_INSPECTION
SHOW ERRORS PACKAGE BODY PKG_QUALITY_INSPECTION

SELECT
    OBJECT_NAME,
    OBJECT_TYPE,
    STATUS
FROM USER_OBJECTS
WHERE OBJECT_NAME = 'PKG_QUALITY_INSPECTION'
ORDER BY OBJECT_TYPE;

PROMPT M5.1 quality inspection package deployment script completed.
PROMPT No COMMIT was issued. Caller controls the transaction.
