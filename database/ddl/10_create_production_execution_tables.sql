
-- ============================================================
-- M4.4 - PRODUCTION EXECUTION TABLES
-- Target: MFG_DEPLOY_TEST / FREEPDB1 only
-- No COMMIT is issued by this script.
-- Oracle DDL implicitly commits.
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

PROMPT ================================================
PROMPT M4.4 - PRODUCTION EXECUTION TABLES
PROMPT ================================================

-- ------------------------------------------------------------
-- Deployment safety and duplicate-object check
-- ------------------------------------------------------------

DECLARE
    l_user           VARCHAR2(128);
    l_container      VARCHAR2(128);
    l_existing_count PLS_INTEGER;
BEGIN
    l_user := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_container := SYS_CONTEXT('USERENV', 'CON_NAME');

    IF l_user <> 'MFG_DEPLOY_TEST'
       OR l_container <> 'FREEPDB1'
    THEN
        RAISE_APPLICATION_ERROR(
            -20060,
            'SAFETY STOP: Run only as MFG_DEPLOY_TEST in FREEPDB1.'
        );
    END IF;

    SELECT COUNT(*)
      INTO l_existing_count
      FROM USER_TABLES
     WHERE TABLE_NAME IN (
         'PRODUCTION_MATERIAL_ISSUES',
         'PRODUCTION_MATERIAL_ISSUE_LINES',
         'PRODUCTION_OUTPUTS'
     );

    IF l_existing_count > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20061,
            'One or more production execution tables already exist. Inspect before proceeding.'
        );
    END IF;

    DBMS_OUTPUT.PUT_LINE(
        'Deployment environment verified: ' ||
        l_user || ' / ' || l_container
    );
END;
/

-- ------------------------------------------------------------
-- 1. Production material issue headers
-- ------------------------------------------------------------

CREATE TABLE PRODUCTION_MATERIAL_ISSUES (
    ISSUE_ID            NUMBER GENERATED ALWAYS AS IDENTITY,
    ISSUE_NUMBER        VARCHAR2(30) NOT NULL,
    PRODUCTION_ORDER_ID NUMBER NOT NULL,
    ISSUE_STATUS        VARCHAR2(20) DEFAULT 'DRAFT' NOT NULL,
    ISSUE_AT            TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
    CREATED_AT          TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
    CREATED_BY          VARCHAR2(128) DEFAULT USER NOT NULL,
    POSTED_AT           TIMESTAMP,
    POSTED_BY           VARCHAR2(128),

    CONSTRAINT PK_PROD_MAT_ISSUES
        PRIMARY KEY (ISSUE_ID),

    CONSTRAINT UQ_PMI_ISSUE_NUMBER
        UNIQUE (ISSUE_NUMBER),

    CONSTRAINT FK_PMI_PROD_ORDER
        FOREIGN KEY (PRODUCTION_ORDER_ID)
        REFERENCES PRODUCTION_ORDERS (PRODUCTION_ORDER_ID),

    CONSTRAINT CK_PMI_STATUS
        CHECK (ISSUE_STATUS IN (
            'DRAFT',
            'POSTED',
            'CANCELLED'
        )),

    -- Posting audit fields must be populated only for POSTED issues.
    CONSTRAINT CK_PMI_POST_AUDIT
        CHECK (
            (ISSUE_STATUS = 'POSTED'
             AND POSTED_AT IS NOT NULL
             AND POSTED_BY IS NOT NULL)
            OR
            (ISSUE_STATUS <> 'POSTED'
             AND POSTED_AT IS NULL
             AND POSTED_BY IS NULL)
        )
);

-- ------------------------------------------------------------
-- 2. Production material issue lines
-- ------------------------------------------------------------

CREATE TABLE PRODUCTION_MATERIAL_ISSUE_LINES (
    ISSUE_LINE_ID                 NUMBER GENERATED ALWAYS AS IDENTITY,
    ISSUE_ID                      NUMBER NOT NULL,
    PRODUCTION_ORDER_MATERIAL_ID  NUMBER NOT NULL,
    ISSUE_QTY                     NUMBER(18,6) NOT NULL,
    CREATED_AT                    TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
    CREATED_BY                    VARCHAR2(128) DEFAULT USER NOT NULL,

    CONSTRAINT PK_PROD_MAT_ISSUE_LINES
        PRIMARY KEY (ISSUE_LINE_ID),

    CONSTRAINT UQ_PMIL_ISSUE_MATERIAL
        UNIQUE (ISSUE_ID, PRODUCTION_ORDER_MATERIAL_ID),

    CONSTRAINT FK_PMIL_ISSUE
        FOREIGN KEY (ISSUE_ID)
        REFERENCES PRODUCTION_MATERIAL_ISSUES (ISSUE_ID),

    CONSTRAINT FK_PMIL_ORDER_MATERIAL
        FOREIGN KEY (PRODUCTION_ORDER_MATERIAL_ID)
        REFERENCES PRODUCTION_ORDER_MATERIALS (
            PRODUCTION_ORDER_MATERIAL_ID
        ),

    CONSTRAINT CK_PMIL_ISSUE_QTY
		CHECK (ISSUE_QTY > 0),

	CONSTRAINT CK_PMIL_ISSUE_PRECISION
		CHECK (ISSUE_QTY = ROUND(ISSUE_QTY, 3))
);

-- ------------------------------------------------------------
-- 3. Production output transactions
-- One row represents one partial output transaction.
-- ------------------------------------------------------------

CREATE TABLE PRODUCTION_OUTPUTS (
    PRODUCTION_OUTPUT_ID NUMBER GENERATED ALWAYS AS IDENTITY,
    OUTPUT_NUMBER        VARCHAR2(30) NOT NULL,
    PRODUCTION_ORDER_ID  NUMBER NOT NULL,
    OUTPUT_QTY           NUMBER(18,4) NOT NULL,
    OUTPUT_STATUS        VARCHAR2(20) DEFAULT 'DRAFT' NOT NULL,
    OUTPUT_AT            TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
    CREATED_AT           TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
    CREATED_BY           VARCHAR2(128) DEFAULT USER NOT NULL,
    POSTED_AT            TIMESTAMP,
    POSTED_BY            VARCHAR2(128),

    CONSTRAINT PK_PRODUCTION_OUTPUTS
        PRIMARY KEY (PRODUCTION_OUTPUT_ID),

    CONSTRAINT UQ_PROD_OUTPUT_NUMBER
        UNIQUE (OUTPUT_NUMBER),

    CONSTRAINT FK_PROD_OUTPUT_ORDER
        FOREIGN KEY (PRODUCTION_ORDER_ID)
        REFERENCES PRODUCTION_ORDERS (PRODUCTION_ORDER_ID),

    CONSTRAINT CK_PROD_OUTPUT_QTY
        CHECK (OUTPUT_QTY > 0),

	CONSTRAINT CK_PROD_OUTPUT_PRECISION
		CHECK (OUTPUT_QTY = ROUND(OUTPUT_QTY, 3)),

    CONSTRAINT CK_PROD_OUTPUT_STATUS
        CHECK (OUTPUT_STATUS IN (
            'DRAFT',
            'POSTED',
            'CANCELLED'
        )),

    -- Posting audit fields must be populated only for POSTED outputs.
    CONSTRAINT CK_PO_POST_AUDIT
        CHECK (
            (OUTPUT_STATUS = 'POSTED'
             AND POSTED_AT IS NOT NULL
             AND POSTED_BY IS NOT NULL)
            OR
            (OUTPUT_STATUS <> 'POSTED'
             AND POSTED_AT IS NULL
             AND POSTED_BY IS NULL)
        )
);

-- ------------------------------------------------------------
-- Supporting indexes
-- ------------------------------------------------------------

CREATE INDEX IX_PMI_PROD_ORDER
    ON PRODUCTION_MATERIAL_ISSUES (PRODUCTION_ORDER_ID);

CREATE INDEX IX_PMI_STATUS
    ON PRODUCTION_MATERIAL_ISSUES (ISSUE_STATUS);

CREATE INDEX IX_PMIL_ORDER_MATERIAL
    ON PRODUCTION_MATERIAL_ISSUE_LINES (
        PRODUCTION_ORDER_MATERIAL_ID
    );

CREATE INDEX IX_PMIL_ISSUE
    ON PRODUCTION_MATERIAL_ISSUE_LINES (ISSUE_ID);

CREATE INDEX IX_PROD_OUTPUT_ORDER
    ON PRODUCTION_OUTPUTS (PRODUCTION_ORDER_ID);

CREATE INDEX IX_PROD_OUTPUT_STATUS
    ON PRODUCTION_OUTPUTS (OUTPUT_STATUS);

-- ------------------------------------------------------------
-- Deployment verification
-- ------------------------------------------------------------

PROMPT ================================================
PROMPT VERIFY PRODUCTION EXECUTION TABLES
PROMPT ================================================

COLUMN TABLE_NAME FORMAT A38 HEADING 'TABLE NAME'
COLUMN STATUS FORMAT A10 HEADING 'STATUS'

SELECT
    TABLE_NAME,
    STATUS
FROM USER_TABLES
WHERE TABLE_NAME IN (
    'PRODUCTION_MATERIAL_ISSUES',
    'PRODUCTION_MATERIAL_ISSUE_LINES',
    'PRODUCTION_OUTPUTS'
)
ORDER BY TABLE_NAME;

PROMPT ================================================
PROMPT VERIFY CONSTRAINTS
PROMPT ================================================

COLUMN CONSTRAINT_NAME FORMAT A32 HEADING 'CONSTRAINT NAME'
COLUMN CONSTRAINT_TYPE FORMAT A5 HEADING 'TYPE'
COLUMN STATUS FORMAT A10 HEADING 'STATUS'

SELECT
    TABLE_NAME,
    CONSTRAINT_NAME,
    CONSTRAINT_TYPE,
    STATUS
FROM USER_CONSTRAINTS
WHERE TABLE_NAME IN (
    'PRODUCTION_MATERIAL_ISSUES',
    'PRODUCTION_MATERIAL_ISSUE_LINES',
    'PRODUCTION_OUTPUTS'
)
ORDER BY TABLE_NAME, CONSTRAINT_TYPE, CONSTRAINT_NAME;

PROMPT ================================================
PROMPT M4.4 PRODUCTION EXECUTION TABLE CREATION COMPLETE
PROMPT ================================================

EXIT SUCCESS
