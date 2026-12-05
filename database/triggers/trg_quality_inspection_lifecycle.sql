-- ============================================================
-- M5.1 - QUALITY INSPECTION LIFECYCLE TRIGGER
-- File: trg_quality_inspection_lifecycle.sql
-- Target: MFG_DEPLOY_TEST / FREEPDB1 ONLY
--
-- Purpose:
--   Enforce inspection lifecycle and source integrity at database
--   level, independently of the package API.
--
-- Rules:
--   1. New inspections must be PENDING and have no result audit.
--   2. Only PENDING -> PASS or PENDING -> FAIL is permitted.
--   3. Finalized inspections cannot be updated or deleted.
--   4. Inspection identity, source, quantity and CREATED_AT are immutable.
--   5. Source record must still be DRAFT when an inspection is created
--      or finalized.
--   6. INSPECTED_QTY must exactly match the source quantity.
--   7. Finalized records require timestamp and inspector.
--   8. FAIL requires nonblank remarks.
--
-- IMPORTANT:
--   CREATE OR REPLACE TRIGGER is Oracle DDL and implicitly commits.
--   Confirm MFG_DEPLOY_TEST / FREEPDB1 before execution.
--   No COMMIT or ROLLBACK is issued by this script.
-- ============================================================

SET DEFINE OFF
SET SERVEROUTPUT ON

CREATE OR REPLACE TRIGGER TRG_QI_ENFORCE_LIFECYCLE
    BEFORE INSERT OR UPDATE OR DELETE
    ON QUALITY_INSPECTIONS
    FOR EACH ROW
DECLARE
    v_source_status  VARCHAR2(20);
    v_source_qty     NUMBER;
BEGIN
    -- --------------------------------------------------------
    -- DELETE: inspections are retained as an audit record.
    -- --------------------------------------------------------
    IF DELETING THEN
        RAISE_APPLICATION_ERROR(
            -20120,
            'Quality inspection records cannot be deleted.'
        );
    END IF;

    -- --------------------------------------------------------
    -- INSERT: only a new PENDING inspection is permitted.
    -- --------------------------------------------------------
    IF INSERTING THEN
        IF :NEW.INSPECTION_STATUS <> 'PENDING'
           OR :NEW.INSPECTION_STATUS IS NULL THEN
            RAISE_APPLICATION_ERROR(
                -20121,
                'New inspections must be created with PENDING status.'
            );
        END IF;

        IF :NEW.INSPECTED_AT IS NOT NULL
           OR :NEW.INSPECTED_BY IS NOT NULL THEN
            RAISE_APPLICATION_ERROR(
                -20122,
                'New PENDING inspections cannot contain result audit details.'
            );
        END IF;

        IF :NEW.CREATED_AT IS NULL THEN
            RAISE_APPLICATION_ERROR(
                -20123,
                'Inspection creation timestamp is required.'
            );
        END IF;

    -- --------------------------------------------------------
    -- UPDATE: allow exactly one PENDING -> PASS/FAIL transition.
    -- --------------------------------------------------------
    ELSIF UPDATING THEN
        IF :OLD.INSPECTION_STATUS IN ('PASS', 'FAIL') THEN
            RAISE_APPLICATION_ERROR(
                -20124,
                'Finalized inspections cannot be modified.'
            );
        END IF;

        IF :OLD.INSPECTION_STATUS <> 'PENDING' THEN
            RAISE_APPLICATION_ERROR(
                -20125,
                'Only PENDING inspections may be finalized.'
            );
        END IF;

        IF :NEW.INSPECTION_STATUS NOT IN ('PASS', 'FAIL')
           OR :NEW.INSPECTION_STATUS IS NULL THEN
            RAISE_APPLICATION_ERROR(
                -20126,
                'Only PENDING inspections may transition to PASS or FAIL.'
            );
        END IF;

        -- Protect inspection identity, type, source and quantity.
        IF :NEW.INSPECTION_ID <> :OLD.INSPECTION_ID
           OR :NEW.INSPECTION_TYPE <> :OLD.INSPECTION_TYPE
           OR :NEW.INSPECTED_QTY <> :OLD.INSPECTED_QTY
           OR :NEW.CREATED_AT <> :OLD.CREATED_AT THEN
            RAISE_APPLICATION_ERROR(
                -20127,
                'Inspection identity, type, quantity and creation timestamp cannot be changed.'
            );
        END IF;

        -- Null-safe comparison for the optional source columns.
        IF (:NEW.RECEIPT_LINE_ID IS NULL
                AND :OLD.RECEIPT_LINE_ID IS NOT NULL)
           OR (:NEW.RECEIPT_LINE_ID IS NOT NULL
                AND :OLD.RECEIPT_LINE_ID IS NULL)
           OR (:NEW.RECEIPT_LINE_ID IS NOT NULL
                AND :OLD.RECEIPT_LINE_ID IS NOT NULL
                AND :NEW.RECEIPT_LINE_ID <> :OLD.RECEIPT_LINE_ID) THEN
            RAISE_APPLICATION_ERROR(
                -20128,
                'Inspection receipt source cannot be changed.'
            );
        END IF;

        IF (:NEW.PRODUCTION_OUTPUT_ID IS NULL
                AND :OLD.PRODUCTION_OUTPUT_ID IS NOT NULL)
           OR (:NEW.PRODUCTION_OUTPUT_ID IS NOT NULL
                AND :OLD.PRODUCTION_OUTPUT_ID IS NULL)
           OR (:NEW.PRODUCTION_OUTPUT_ID IS NOT NULL
                AND :OLD.PRODUCTION_OUTPUT_ID IS NOT NULL
                AND :NEW.PRODUCTION_OUTPUT_ID <> :OLD.PRODUCTION_OUTPUT_ID) THEN
            RAISE_APPLICATION_ERROR(
                -20129,
                'Inspection production source cannot be changed.'
            );
        END IF;

        IF :NEW.INSPECTED_AT IS NULL
           OR :NEW.INSPECTED_BY IS NULL
           OR LENGTH(TRIM(:NEW.INSPECTED_BY)) = 0 THEN
            RAISE_APPLICATION_ERROR(
                -20130,
                'Finalized inspections require inspection timestamp and inspector.'
            );
        END IF;

        IF :NEW.INSPECTION_STATUS = 'FAIL'
           AND (
                :NEW.INSPECTION_REMARKS IS NULL
                OR LENGTH(TRIM(:NEW.INSPECTION_REMARKS)) = 0
           ) THEN
            RAISE_APPLICATION_ERROR(
                -20131,
                'Failure remarks are required for FAIL inspections.'
            );
        END IF;
    END IF;

    -- --------------------------------------------------------
    -- Validate source and exact quantity for INSERT and UPDATE.
    -- Lock source rows to prevent concurrent source-state changes
    -- during inspection creation/finalization.
    -- --------------------------------------------------------
    IF :NEW.INSPECTION_TYPE = 'INCOMING' THEN
        SELECT gr.STATUS,
               grl.RECEIVED_QTY
        INTO   v_source_status,
               v_source_qty
        FROM GOODS_RECEIPT_LINES grl
        JOIN GOODS_RECEIPTS gr
          ON gr.RECEIPT_ID = grl.RECEIPT_ID
        WHERE grl.RECEIPT_LINE_ID = :NEW.RECEIPT_LINE_ID
        FOR UPDATE OF gr.STATUS, grl.RECEIVED_QTY;

        IF v_source_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20132,
                'Incoming inspection source receipt must be DRAFT.'
            );
        END IF;

    ELSIF :NEW.INSPECTION_TYPE = 'PRODUCTION' THEN
        SELECT OUTPUT_STATUS,
               OUTPUT_QTY
        INTO   v_source_status,
               v_source_qty
        FROM PRODUCTION_OUTPUTS
        WHERE PRODUCTION_OUTPUT_ID = :NEW.PRODUCTION_OUTPUT_ID
        FOR UPDATE;

        IF v_source_status <> 'DRAFT' THEN
            RAISE_APPLICATION_ERROR(
                -20133,
                'Production inspection source output must be DRAFT.'
            );
        END IF;

    ELSE
        RAISE_APPLICATION_ERROR(
            -20134,
            'Unsupported inspection type.'
        );
    END IF;

    IF :NEW.INSPECTED_QTY <> v_source_qty THEN
        RAISE_APPLICATION_ERROR(
            -20135,
            'Inspected quantity must exactly match the source quantity.'
        );
    END IF;

EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(
            -20136,
            'Inspection source record does not exist.'
        );
END;
/

-- ------------------------------------------------------------
-- DEPLOYMENT VALIDATION
-- ------------------------------------------------------------

SHOW ERRORS TRIGGER TRG_QI_ENFORCE_LIFECYCLE

SELECT
    OBJECT_NAME,
    OBJECT_TYPE,
    STATUS
FROM USER_OBJECTS
WHERE OBJECT_NAME = 'TRG_QI_ENFORCE_LIFECYCLE'
  AND OBJECT_TYPE = 'TRIGGER';

SELECT
    NAME,
    TYPE,
    LINE,
    POSITION,
    TEXT
FROM USER_ERRORS
WHERE NAME = 'TRG_QI_ENFORCE_LIFECYCLE'
ORDER BY SEQUENCE;

PROMPT M5.1 quality inspection lifecycle trigger deployment script completed.
PROMPT No explicit COMMIT or ROLLBACK was issued.
