
    /* Static temp-table and ProDataSet describing the response shape. */
    DEFINE PRIVATE TEMP-TABLE ttMonthMessage NO-UNDO
        FIELD rpDate      AS DATE
        FIELD rpMessage   AS CHARACTER
        INDEX idxMain IS PRIMARY rpDate DESCENDING.

    DEFINE PRIVATE DATASET dsMonthMessage FOR ttMonthMessage.