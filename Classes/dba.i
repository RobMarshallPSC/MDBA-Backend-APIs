    /* Static temp-table and ProDataSet describing the response shape. */
    DEFINE PRIVATE TEMP-TABLE ttDBA NO-UNDO
        FIELD dbaID       AS INT64
        FIELD dbacode     AS CHARACTER
        FIELD name        AS CHARACTER
        FIELD phone       AS CHARACTER
        FIELD mpName      AS CHARACTER
        FIELD etName      AS CHARACTER
        FIELD location    AS CHARACTER
        FIELD shortName   AS CHARACTER
        FIELD OnCallOrder AS INTEGER
        FIELD active      AS LOGICAL
        INDEX idxMain IS PRIMARY dbacode.

    DEFINE PRIVATE DATASET dsDBA FOR ttDBA.
