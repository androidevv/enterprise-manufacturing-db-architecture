-- M4.4: Derived inventory stock balance.
-- Install only in MFG_DEPLOY_TEST / FREEPDB1.

DECLARE
    l_user      VARCHAR2(128) := SYS_CONTEXT('USERENV', 'SESSION_USER');
    l_container VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CON_NAME');
BEGIN
    IF l_user <> 'MFG_DEPLOY_TEST'
       OR l_container <> 'FREEPDB1'
    THEN
        RAISE_APPLICATION_ERROR(
            -20060,
            'Safety stop: install only in MFG_DEPLOY_TEST / FREEPDB1.'
        );
    END IF;
END;
/

CREATE OR REPLACE VIEW V_INVENTORY_STOCK_BALANCE AS
SELECT
    ITEM_ID,
    WAREHOUSE_ID,
    SUM(
        CASE MOVEMENT_TYPE
            WHEN 'RECEIPT'           THEN QUANTITY
            WHEN 'RETURN'            THEN QUANTITY
            WHEN 'PRODUCTION_OUTPUT' THEN QUANTITY
            WHEN 'ISSUE'             THEN -QUANTITY
            WHEN 'PRODUCTION_ISSUE'  THEN -QUANTITY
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