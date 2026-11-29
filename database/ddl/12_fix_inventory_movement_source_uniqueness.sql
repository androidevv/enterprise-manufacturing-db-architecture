-- ============================================================
-- M4.4 - FIX INVENTORY MOVEMENT SOURCE UNIQUENESS
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only
--
-- Purpose:
--   Replace UQ_IM_SOURCE_TYPE (the original two-column unique
--   constraint) with a conditional function-based unique index.
--
--   Legacy movement types retain uniqueness by
--   (SOURCE_RECEIPT_LINE_ID, MOVEMENT_TYPE).
--   Production movement types are protected by their dedicated
--   unique indexes:
--     UQ_IM_PROD_ISSUE_LINE
--     UQ_IM_PROD_OUTPUT
--
-- IMPORTANT:
--   Oracle DDL implicitly commits.
--   Review this script and obtain explicit approval before running.
--   Run only while connected as MFG_DEPLOY_TEST to FREEPDB1.
--   If execution stops after the old constraint is dropped, inspect
--   USER_INDEXES before attempting any rerun.
-- ============================================================

SET SERVEROUTPUT ON
SET VERIFY OFF
SET FEEDBACK ON
SET SQLBLANKLINES ON

-- Stop immediately on SQL or operating-system errors.
-- This prevents later destructive steps from running after a failure.
WHENEVER SQLERROR EXIT SQL.SQLCODE
WHENEVER OSERROR EXIT FAILURE

PROMPT
PROMPT ============================================================
PROMPT M4.4 - PRE-DEPLOYMENT SAFETY AND OBJECT CHECKS
PROMPT ============================================================

DECLARE
    v_session_user       VARCHAR2(128);
    v_container_name     VARCHAR2(128);
    v_constraint_count   PLS_INTEGER;
    v_index_count        PLS_INTEGER;
    v_index_name         VARCHAR2(128);
    v_issue_index_count  PLS_INTEGER;
    v_output_index_count PLS_INTEGER;
BEGIN
    v_session_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    v_container_name := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF v_session_user <> 'MFG_DEPLOY_TEST' THEN
        RAISE_APPLICATION_ERROR(
            -20001,
            'SAFETY STOP: connected user must be MFG_DEPLOY_TEST. Current user='
            || v_session_user
        );
    END IF;

    IF v_container_name <> 'FREEPDB1' THEN
        RAISE_APPLICATION_ERROR(
            -20002,
            'SAFETY STOP: container must be FREEPDB1. Current container='
            || v_container_name
        );
    END IF;

    SELECT COUNT(*), MAX(INDEX_NAME)
      INTO v_constraint_count, v_index_name
      FROM USER_CONSTRAINTS
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND CONSTRAINT_NAME = 'UQ_IM_SOURCE_TYPE'
       AND CONSTRAINT_TYPE = 'U'
       AND STATUS = 'ENABLED'
       AND VALIDATED = 'VALIDATED';

    IF v_constraint_count <> 1 OR v_index_name <> 'UQ_IM_SOURCE_TYPE' THEN
        RAISE_APPLICATION_ERROR(
            -20003,
            'Pre-check failed: enabled and validated UQ_IM_SOURCE_TYPE '
            || 'constraint with matching backing index was not found.'
        );
    END IF;

    SELECT COUNT(*)
      INTO v_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_SOURCE_TYPE'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    IF v_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20004,
            'Pre-check failed: original UQ_IM_SOURCE_TYPE index is not '
            || 'UNIQUE and VALID on INVENTORY_MOVEMENTS.'
        );
    END IF;

    SELECT COUNT(*)
      INTO v_index_count
      FROM USER_INDEXES
     WHERE INDEX_NAME = 'UX_IM_SOURCE_TYPE_TMP';

    IF v_index_count <> 0 THEN
        RAISE_APPLICATION_ERROR(
            -20005,
            'Pre-check failed: UX_IM_SOURCE_TYPE_TMP already exists. '
            || 'Inspect the object before proceeding.'
        );
    END IF;

    SELECT COUNT(*)
      INTO v_issue_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_PROD_ISSUE_LINE'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO v_output_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_PROD_OUTPUT'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    IF v_issue_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20006,
            'Pre-check failed: UQ_IM_PROD_ISSUE_LINE is not UNIQUE '
            || 'and VALID on INVENTORY_MOVEMENTS.'
        );
    END IF;

    IF v_output_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20007,
            'Pre-check failed: UQ_IM_PROD_OUTPUT is not UNIQUE '
            || 'and VALID on INVENTORY_MOVEMENTS.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Safety check passed: MFG_DEPLOY_TEST / FREEPDB1.'
    );
    DBMS_OUTPUT.PUT_LINE(
        'Original and dedicated production uniqueness indexes verified.'
    );
END;
/

PROMPT
PROMPT ============================================================
PROMPT CREATE CONDITIONAL REPLACEMENT UNIQUE INDEX
PROMPT ============================================================

CREATE UNIQUE INDEX UX_IM_SOURCE_TYPE_TMP
ON INVENTORY_MOVEMENTS (
    CASE
        WHEN MOVEMENT_TYPE IN (
            'RECEIPT',
            'ISSUE',
            'RETURN',
            'ADJUSTMENT'
        )
        THEN SOURCE_RECEIPT_LINE_ID
    END,
    CASE
        WHEN MOVEMENT_TYPE IN (
            'RECEIPT',
            'ISSUE',
            'RETURN',
            'ADJUSTMENT'
        )
        THEN MOVEMENT_TYPE
    END
);

PROMPT
PROMPT ============================================================
PROMPT VALIDATE TEMPORARY INDEX BEFORE DROPPING ORIGINAL CONSTRAINT
PROMPT ============================================================

DECLARE
    v_count PLS_INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO v_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UX_IM_SOURCE_TYPE_TMP'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    IF v_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20008,
            'Replacement index UX_IM_SOURCE_TYPE_TMP is not UNIQUE '
            || 'and VALID. Original constraint has NOT been dropped.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Temporary replacement index is UNIQUE and VALID.'
    );
END;
/

PROMPT
PROMPT ============================================================
PROMPT DROP ORIGINAL UNIQUE CONSTRAINT
PROMPT ============================================================

ALTER TABLE INVENTORY_MOVEMENTS
    DROP CONSTRAINT UQ_IM_SOURCE_TYPE;

PROMPT
PROMPT ============================================================
PROMPT RENAME VALIDATED REPLACEMENT INDEX
PROMPT ============================================================

ALTER INDEX UX_IM_SOURCE_TYPE_TMP
    RENAME TO UQ_IM_SOURCE_TYPE;

PROMPT
PROMPT ============================================================
PROMPT FINAL VALIDATION
PROMPT ============================================================

DECLARE
    v_new_index_count    PLS_INTEGER;
    v_old_constraint_cnt PLS_INTEGER;
    v_issue_index_count  PLS_INTEGER;
    v_output_index_count PLS_INTEGER;
BEGIN
    SELECT COUNT(*)
      INTO v_new_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_SOURCE_TYPE'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO v_old_constraint_cnt
      FROM USER_CONSTRAINTS
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND CONSTRAINT_NAME = 'UQ_IM_SOURCE_TYPE';

    SELECT COUNT(*)
      INTO v_issue_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_PROD_ISSUE_LINE'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    SELECT COUNT(*)
      INTO v_output_index_count
      FROM USER_INDEXES
     WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
       AND INDEX_NAME = 'UQ_IM_PROD_OUTPUT'
       AND UNIQUENESS = 'UNIQUE'
       AND STATUS = 'VALID';

    IF v_new_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20009,
            'Final validation failed: replacement UQ_IM_SOURCE_TYPE '
            || 'index is not UNIQUE and VALID.'
        );
    END IF;

    IF v_old_constraint_cnt <> 0 THEN
        RAISE_APPLICATION_ERROR(
            -20010,
            'Final validation failed: old UQ_IM_SOURCE_TYPE constraint '
            || 'still exists.'
        );
    END IF;

    IF v_issue_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20011,
            'Final validation failed: UQ_IM_PROD_ISSUE_LINE is not '
            || 'UNIQUE and VALID on INVENTORY_MOVEMENTS.'
        );
    END IF;

    IF v_output_index_count <> 1 THEN
        RAISE_APPLICATION_ERROR(
            -20012,
            'Final validation failed: UQ_IM_PROD_OUTPUT is not '
            || 'UNIQUE and VALID on INVENTORY_MOVEMENTS.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Final validation passed: conditional legacy uniqueness index '
        || 'is UNIQUE and VALID.'
    );
    DBMS_OUTPUT.PUT_LINE(
        'Dedicated production issue/output uniqueness indexes remain valid.'
    );
    DBMS_OUTPUT.PUT_LINE(
        'UQ_IM_SOURCE_TYPE is now a standalone unique index, not a '
        || 'USER_CONSTRAINTS unique constraint.'
    );
END;
/

PROMPT
PROMPT ============================================================
PROMPT M4.4 INVENTORY SOURCE UNIQUENESS CORRECTION COMPLETED
PROMPT ============================================================

SELECT
    INDEX_NAME,
    TABLE_NAME,
    UNIQUENESS,
    STATUS
FROM USER_INDEXES
WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
  AND INDEX_NAME IN (
      'UQ_IM_SOURCE_TYPE',
      'UQ_IM_PROD_ISSUE_LINE',
      'UQ_IM_PROD_OUTPUT'
  )
ORDER BY INDEX_NAME;

SELECT
    CONSTRAINT_NAME,
    CONSTRAINT_TYPE,
    STATUS
FROM USER_CONSTRAINTS
WHERE TABLE_NAME = 'INVENTORY_MOVEMENTS'
  AND CONSTRAINT_NAME = 'UQ_IM_SOURCE_TYPE';

PROMPT
PROMPT Expected: three UNIQUE / VALID indexes above.
PROMPT Expected: the final constraint query returns no rows.
PROMPT Do not rerun blindly if any step failed; inspect USER_INDEXES first.
PROMPT ============================================================

EXIT SUCCESS
