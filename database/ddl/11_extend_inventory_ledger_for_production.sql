
-- ============================================================
-- M4.4 - EXTEND INVENTORY LEDGER FOR PRODUCTION
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only
--
-- Adds production material issue and production output
-- movement sources to INVENTORY_MOVEMENTS.
--
-- IMPORTANT:
-- 1. Oracle DDL implicitly commits.
-- 2. Review before execution.
-- 3. No explicit COMMIT is issued by this script.
-- 4. Existing receipt movements and receipt constraints
--    are preserved.
-- ============================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
WHENEVER OSERROR EXIT FAILURE

SET ECHO ON
SET FEEDBACK ON
SET SERVEROUTPUT ON
SET SQLBLANKLINES ON
SET DEFINE OFF
SET LINESIZE 180
SET PAGESIZE 100

PROMPT
PROMPT ============================================================
PROMPT M4.4 INVENTORY LEDGER MIGRATION - PRE-DEPLOYMENT CHECK
PROMPT ============================================================

DECLARE
    l_session_user VARCHAR2(128);
    l_container    VARCHAR2(128);
    l_count        PLS_INTEGER;
BEGIN
    l_session_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_container    := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF l_session_user <> 'MFG_DEPLOY_TEST' THEN
        RAISE_APPLICATION_ERROR(
            -20001,
            'Unsafe schema. Expected MFG_DEPLOY_TEST; found '
            || l_session_user
        );
    END IF;

    IF l_container <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(
            -20002,
            'Unsafe container. Expected FREEPDB1; found '
            || l_container
        );
    END IF;

    SELECT COUNT(*)
    INTO l_count
    FROM USER_TABLES
    WHERE TABLE_NAME IN (
        'INVENTORY_MOVEMENTS',
        'PRODUCTION_MATERIAL_ISSUE_LINES',
        'PRODUCTION_OUTPUTS'
    );

    IF l_count <> 3 THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Required inventory or production source tables are missing.'
        );
    END IF;

    SELECT COUNT(*)
    INTO l_count
    FROM USER_TAB_COLUMNS
    WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
      AND COLUMN_NAME IN (
          'SOURCE_PRODUCTION_ISSUE_LINE_ID',
          'SOURCE_PRODUCTION_OUTPUT_ID'
      );

    IF l_count <> 0 THEN
        RAISE_APPLICATION_ERROR(
            -20004,
            'A production source column already exists. '
            || 'Inspect the current schema before continuing.'
        );
    END IF;

    SELECT COUNT(*)
    INTO l_count
    FROM USER_CONSTRAINTS
    WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
      AND CONSTRAINT_NAME IN (
          'FK_IM_PROD_ISSUE_LINE',
          'FK_IM_PROD_OUTPUT',
          'UQ_IM_PROD_ISSUE_LINE',
          'UQ_IM_PROD_OUTPUT',
          'CK_IM_SOURCE_BY_TYPE'
      );

    IF l_count <> 0 THEN
        RAISE_APPLICATION_ERROR(
            -20005,
            'One or more migration constraints already exist. '
            || 'Inspect the current schema before continuing.'
        );
    END IF;

    SELECT COUNT(*)
    INTO l_count
    FROM USER_CONSTRAINTS
    WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
      AND CONSTRAINT_NAME = 'CK_IM_MOVEMENT_TYPE';

    IF l_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20006,
            'Expected CK_IM_MOVEMENT_TYPE was not found.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Pre-deployment checks passed for '
        || l_session_user || ' / ' || l_container
    );
END;
/

PROMPT
PROMPT ============================================================
PROMPT 1. ALLOW NULL RECEIPT SOURCE FOR PRODUCTION MOVEMENTS
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    MODIFY (
        SOURCE_RECEIPT_ID NULL,
        SOURCE_RECEIPT_LINE_ID NULL
    );

PROMPT
PROMPT ============================================================
PROMPT 2. ADD PRODUCTION SOURCE COLUMNS
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    ADD (
        SOURCE_PRODUCTION_ISSUE_LINE_ID NUMBER,
        SOURCE_PRODUCTION_OUTPUT_ID NUMBER
    );

PROMPT
PROMPT ============================================================
PROMPT 3. ADD PRODUCTION SOURCE FOREIGN KEYS
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT FK_IM_PROD_ISSUE_LINE
    FOREIGN KEY (SOURCE_PRODUCTION_ISSUE_LINE_ID)
    REFERENCES PRODUCTION_MATERIAL_ISSUE_LINES (ISSUE_LINE_ID);

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT FK_IM_PROD_OUTPUT
    FOREIGN KEY (SOURCE_PRODUCTION_OUTPUT_ID)
    REFERENCES PRODUCTION_OUTPUTS (PRODUCTION_OUTPUT_ID);

PROMPT
PROMPT ============================================================
PROMPT 4. PREVENT DUPLICATE PRODUCTION LEDGER POSTINGS
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT UQ_IM_PROD_ISSUE_LINE
    UNIQUE (SOURCE_PRODUCTION_ISSUE_LINE_ID);

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT UQ_IM_PROD_OUTPUT
    UNIQUE (SOURCE_PRODUCTION_OUTPUT_ID);

PROMPT
PROMPT ============================================================
PROMPT 5. EXTEND ALLOWED MOVEMENT TYPES
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    DROP CONSTRAINT CK_IM_MOVEMENT_TYPE;

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT CK_IM_MOVEMENT_TYPE
    CHECK (
        MOVEMENT_TYPE IN (
            'RECEIPT',
            'ISSUE',
            'RETURN',
            'ADJUSTMENT',
            'PRODUCTION_ISSUE',
            'PRODUCTION_OUTPUT'
        )
    );

PROMPT
PROMPT ============================================================
PROMPT 6. ENFORCE SOURCE COLUMNS BY MOVEMENT TYPE
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    ADD CONSTRAINT CK_IM_SOURCE_BY_TYPE
    CHECK (
        (
            MOVEMENT_TYPE IN (
                'RECEIPT',
                'ISSUE',
                'RETURN',
                'ADJUSTMENT'
            )
            AND SOURCE_RECEIPT_ID IS NOT NULL
            AND SOURCE_RECEIPT_LINE_ID IS NOT NULL
            AND SOURCE_PRODUCTION_ISSUE_LINE_ID IS NULL
            AND SOURCE_PRODUCTION_OUTPUT_ID IS NULL
        )
        OR
        (
            MOVEMENT_TYPE = 'PRODUCTION_ISSUE'
            AND SOURCE_RECEIPT_ID IS NULL
            AND SOURCE_RECEIPT_LINE_ID IS NULL
            AND SOURCE_PRODUCTION_ISSUE_LINE_ID IS NOT NULL
            AND SOURCE_PRODUCTION_OUTPUT_ID IS NULL
        )
        OR
        (
            MOVEMENT_TYPE = 'PRODUCTION_OUTPUT'
            AND SOURCE_RECEIPT_ID IS NULL
            AND SOURCE_RECEIPT_LINE_ID IS NULL
            AND SOURCE_PRODUCTION_ISSUE_LINE_ID IS NULL
            AND SOURCE_PRODUCTION_OUTPUT_ID IS NOT NULL
        )
    );

PROMPT
PROMPT ============================================================
PROMPT 7. UPDATE INVENTORY STOCK BALANCE VIEW
PROMPT ============================================================

CREATE OR REPLACE VIEW V_INVENTORY_STOCK_BALANCE AS
SELECT
    ITEM_ID,
    WAREHOUSE_ID,
    SUM(
        CASE MOVEMENT_TYPE
            WHEN 'RECEIPT'          THEN QUANTITY
            WHEN 'RETURN'           THEN QUANTITY
            WHEN 'PRODUCTION_OUTPUT' THEN QUANTITY
            WHEN 'ISSUE'            THEN -QUANTITY
            WHEN 'PRODUCTION_ISSUE' THEN -QUANTITY
            ELSE 0
        END
    ) AS ON_HAND_QTY
FROM INVENTORY_MOVEMENTS
WHERE MOVEMENT_TYPE IN (
    'RECEIPT',
    'ISSUE',
    'RETURN',
    'PRODUCTION_ISSUE',
    'PRODUCTION_OUTPUT'
)
GROUP BY ITEM_ID, WAREHOUSE_ID;

PROMPT
PROMPT ============================================================
PROMPT 8. VERIFY MIGRATION OBJECTS
PROMPT ============================================================

COLUMN COLUMN_NAME FORMAT A38
COLUMN CONSTRAINT_NAME FORMAT A36
COLUMN CONSTRAINT_TYPE FORMAT A16
COLUMN STATUS FORMAT A12
COLUMN VALIDATED FORMAT A12

SELECT
    COLUMN_NAME,
    NULLABLE,
    DATA_TYPE
FROM USER_TAB_COLUMNS
WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
  AND COLUMN_NAME IN (
      'SOURCE_RECEIPT_ID',
      'SOURCE_RECEIPT_LINE_ID',
      'SOURCE_PRODUCTION_ISSUE_LINE_ID',
      'SOURCE_PRODUCTION_OUTPUT_ID'
  )
ORDER BY COLUMN_ID;

SELECT
    CONSTRAINT_NAME,
    CONSTRAINT_TYPE,
    STATUS,
    VALIDATED
FROM USER_CONSTRAINTS
WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
ORDER BY CONSTRAINT_TYPE, CONSTRAINT_NAME;

PROMPT
PROMPT ============================================================
PROMPT 9. VERIFY EXISTING AND UPDATED STOCK BALANCE
PROMPT ============================================================

SELECT
    MOVEMENT_TYPE,
    COUNT(*) AS MOVEMENT_COUNT,
    SUM(QUANTITY) AS TOTAL_QUANTITY
FROM INVENTORY_MOVEMENTS
GROUP BY MOVEMENT_TYPE
ORDER BY MOVEMENT_TYPE;

SELECT
    ITEM_ID,
    WAREHOUSE_ID,
    ON_HAND_QTY
FROM V_INVENTORY_STOCK_BALANCE
ORDER BY ITEM_ID, WAREHOUSE_ID;

PROMPT
PROMPT M4.4 INVENTORY LEDGER MIGRATION COMPLETED.
PROMPT Review all verification output.
PROMPT No explicit COMMIT was issued.
PROMPT ============================================================

EXIT SUCCESS