-- ============================================================
-- M5.2 - QUALITY NONCONFORMANCE PACKAGE
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only
-- Review this script before execution.
-- No COMMIT or full transaction ROLLBACK is issued.
-- Exceptions roll back only to each procedure's local savepoint.
-- ============================================================

CREATE OR REPLACE PACKAGE PKG_QUALITY_NONCONFORMANCE AS

    PROCEDURE CREATE_NONCONFORMANCE (
        p_inspection_id       IN  NUMBER,
        p_reason              IN  VARCHAR2,
        p_nonconformance_id   OUT NUMBER
    );

    PROCEDURE CLOSE_NONCONFORMANCE (
        p_nonconformance_id   IN NUMBER,
        p_disposition         IN VARCHAR2,
        p_remarks             IN VARCHAR2
    );

END PKG_QUALITY_NONCONFORMANCE;
/

CREATE OR REPLACE PACKAGE BODY PKG_QUALITY_NONCONFORMANCE AS

    PROCEDURE CREATE_NONCONFORMANCE (
        p_inspection_id       IN  NUMBER,
        p_reason              IN  VARCHAR2,
        p_nonconformance_id   OUT NUMBER
    )
    IS
        v_inspection_status  QUALITY_INSPECTIONS.INSPECTION_STATUS%TYPE;
        v_inspected_qty      QUALITY_INSPECTIONS.INSPECTED_QTY%TYPE;
        v_existing_count     PLS_INTEGER;
        v_reason             QUALITY_NONCONFORMANCES.NONCONFORMANCE_REASON%TYPE;
        v_created_by         QUALITY_NONCONFORMANCES.CREATED_BY%TYPE;
    BEGIN
        SAVEPOINT sp_create_nonconformance;

        IF p_inspection_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20060,
                'Inspection ID is required.');
        END IF;

        v_reason := TRIM(p_reason);

        IF v_reason IS NULL THEN
            RAISE_APPLICATION_ERROR(-20061,
                'Nonconformance reason is required.');
        END IF;

        -- Lock the finalized inspection to serialize duplicate creation.
        BEGIN
            SELECT INSPECTION_STATUS, INSPECTED_QTY
              INTO v_inspection_status, v_inspected_qty
              FROM QUALITY_INSPECTIONS
             WHERE INSPECTION_ID = p_inspection_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20062,
                    'Quality inspection does not exist.');
        END;

        IF v_inspection_status <> 'FAIL' THEN
            RAISE_APPLICATION_ERROR(-20063,
                'A nonconformance can only be created for a FAIL inspection.');
        END IF;

        IF v_inspected_qty IS NULL OR v_inspected_qty <= 0 THEN
            RAISE_APPLICATION_ERROR(-20064,
                'Failed inspection quantity must be greater than zero.');
        END IF;

        SELECT COUNT(*)
          INTO v_existing_count
          FROM QUALITY_NONCONFORMANCES
         WHERE INSPECTION_ID = p_inspection_id;

        IF v_existing_count > 0 THEN
            RAISE_APPLICATION_ERROR(-20065,
                'A nonconformance already exists for this inspection.');
        END IF;

        v_created_by := SYS_CONTEXT('USERENV', 'SESSION_USER');

        INSERT INTO QUALITY_NONCONFORMANCES (
            INSPECTION_ID,
            REJECTED_QTY,
            NONCONFORMANCE_REASON,
            NONCONFORMANCE_STATUS,
            CREATED_AT,
            CREATED_BY
        )
        VALUES (
            p_inspection_id,
            v_inspected_qty,
            v_reason,
            'OPEN',
            SYSTIMESTAMP,
            v_created_by
        )
        RETURNING NONCONFORMANCE_ID
             INTO p_nonconformance_id;

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO sp_create_nonconformance;
            RAISE;
    END CREATE_NONCONFORMANCE;


    PROCEDURE CLOSE_NONCONFORMANCE (
        p_nonconformance_id   IN NUMBER,
        p_disposition         IN VARCHAR2,
        p_remarks             IN VARCHAR2
    )
    IS
        v_status       QUALITY_NONCONFORMANCES.NONCONFORMANCE_STATUS%TYPE;
        v_disposition  QUALITY_NONCONFORMANCES.DISPOSITION%TYPE;
        v_remarks      QUALITY_NONCONFORMANCES.DISPOSITION_REMARKS%TYPE;
        v_closed_by    QUALITY_NONCONFORMANCES.CLOSED_BY%TYPE;
    BEGIN
        SAVEPOINT sp_close_nonconformance;

        IF p_nonconformance_id IS NULL THEN
            RAISE_APPLICATION_ERROR(-20066,
                'Nonconformance ID is required.');
        END IF;

        v_disposition := UPPER(TRIM(p_disposition));
        v_remarks := TRIM(p_remarks);

        IF v_disposition IS NULL
           OR v_disposition NOT IN (
                'RETURN_TO_SUPPLIER',
                'SCRAP',
                'REWORK'
           )
        THEN
            RAISE_APPLICATION_ERROR(-20067,
                'Invalid disposition. Use RETURN_TO_SUPPLIER, SCRAP, or REWORK.');
        END IF;

        IF v_remarks IS NULL THEN
            RAISE_APPLICATION_ERROR(-20068,
                'Disposition remarks are required to close a nonconformance.');
        END IF;

        BEGIN
            SELECT NONCONFORMANCE_STATUS
              INTO v_status
              FROM QUALITY_NONCONFORMANCES
             WHERE NONCONFORMANCE_ID = p_nonconformance_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20069,
                    'Nonconformance record does not exist.');
        END;

        IF v_status <> 'OPEN' THEN
            RAISE_APPLICATION_ERROR(-20070,
                'Only an OPEN nonconformance can be closed.');
        END IF;

        v_closed_by := SYS_CONTEXT('USERENV', 'SESSION_USER');

        UPDATE QUALITY_NONCONFORMANCES
           SET DISPOSITION = v_disposition,
               DISPOSITION_REMARKS = v_remarks,
               NONCONFORMANCE_STATUS = 'CLOSED',
               CLOSED_AT = SYSTIMESTAMP,
               CLOSED_BY = v_closed_by
         WHERE NONCONFORMANCE_ID = p_nonconformance_id;

    EXCEPTION
        WHEN OTHERS THEN
            ROLLBACK TO sp_close_nonconformance;
            RAISE;
    END CLOSE_NONCONFORMANCE;

END PKG_QUALITY_NONCONFORMANCE;
/

PROMPT M5.2 PKG_QUALITY_NONCONFORMANCE SCRIPT COMPLETED
