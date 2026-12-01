/* MonthMessage.cls */

@program FILE(name="MonthMessage.cls", module="AppServer").
@openapi.openedge.export FILE(type="REST", executionMode="singleton", useReturnValue="false", writeDataSetBeforeImage="false").
@progress.service.resource FILE(name="MonthMessage", URI="/").

BLOCK-LEVEL ON ERROR UNDO, THROW.

USING Progress.Lang.AppError FROM PROPATH.
USING Progress.Lang.Error FROM PROPATH.
USING Progress.Json.ObjectModel.JsonObject FROM PROPATH. 
USING Progress.Json.ObjectModel.ObjectModelParser FROM PROPATH.
USING OpenEdge.BusinessLogic.BusinessEntity FROM PROPATH.

CLASS MonthMessage:
    /* Temp Table and DataSet Definition */
    {MonthMessage.i}

    @openapi.openedge.export(type="REST", useReturnValue="false", writeDataSetBeforeImage="true").
    @progress.service.resourceMapping(type="REST", operation="update", URI="", alias="", mediaType="application/json").
    METHOD PUBLIC VOID GetMonthMessage(OUTPUT pcResponse AS LONGCHAR):

        /* Start clean in case this instance is reused between requests. */
        DATASET dsMonthMessage:EMPTY-DATASET().

        FOR EACH MonthMessage NO-LOCK 
            BY MonthMessage.rpDate DESCENDING:

            CREATE ttMonthMessage.
            ASSIGN
                ttMonthMessage.rpDate    = MonthMessage.rpDate     
                ttMonthMessage.rpMessage = MonthMessage.rpMessage. 
        END.

        TEMP-TABLE ttMonthMessage:WRITE-JSON("LONGCHAR":U, pcResponse, FALSE, "UTF-8":U, FALSE, TRUE).

        CATCH oError AS Error:
            DEFINE VARIABLE iMessage AS INTEGER NO-UNDO.

            DO iMessage = 1 TO oError:NumMessages:
                LOG-MANAGER:WRITE-MESSAGE(
                    SUBSTITUTE(
                        "GetDBA DataObjectHandler failure: &1":U,
                        oError:GetMessage(iMessage)),
                    "GetMonthMessage":U).
            END.

            UNDO, THROW oError.
        END CATCH.
    END METHOD.

    @openapi.openedge.export(type="REST", useReturnValue="false", writeDataSetBeforeImage="true").
    @progress.service.resourceMapping(type="REST", operation="create", URI="", alias="", mediaType="application/json").
    METHOD PUBLIC VOID CreateMonthlyMessage (
        INPUT  poRequest  AS JsonObject,
        OUTPUT poResponse AS JsonObject
    ):

        DEFINE VARIABLE cDateString AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMessage    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dReportDate AS DATE      NO-UNDO.

        poResponse = NEW JsonObject().

        /* Validate request */
        IF poRequest = ? THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "Request body is required.").

            RETURN.
        END.

        IF NOT poRequest:Has("rpDate") THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpDate is required.").

            RETURN.
        END.

        IF NOT poRequest:Has("rpMessage") THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpMessage is required.").

            RETURN.
        END.

        cDateString = poRequest:GetCharacter("rpDate").
        cMessage    = poRequest:GetCharacter("rpMessage").

        IF TRIM(cDateString) = "" THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpDate cannot be empty.").

            RETURN.
        END.

        IF TRIM(cMessage) = "" THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpMessage cannot be empty.").

            RETURN.
        END.

        /* ------------------------------------------------------------
           HTML date input sends YYYY-MM-DD.

           DATETIME() handles ISO-style dates more reliably than
           relying on the session DATE-FORMAT setting.
           ------------------------------------------------------------ */

        dReportDate = DATE(DATETIME(cDateString + "T00:00:00")) NO-ERROR.

        IF ERROR-STATUS:ERROR OR dReportDate = ? THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "Date must be a valid YYYY-MM-DD date.").

            RETURN.
        END.

        /* Do not allow duplicate reporting months. */

        FIND FIRST MonthMessage
            WHERE MonthMessage.rpDate = dReportDate
            NO-LOCK NO-ERROR.

        IF AVAILABLE MonthMessage THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "A monthly message already exists for this date.").

            RETURN.
        END.

        /* Create record */

        CREATE MonthMessage.

        ASSIGN
            MonthMessage.rpDate    = dReportDate
            MonthMessage.rpMessage = cMessage.

        /* Response */
        poResponse:Add("success", TRUE).
        poResponse:Add("message", "Monthly message created successfully.").

        poResponse:Add("rpDate", STRING(YEAR(dReportDate),"9999")
            + "-" + STRING(MONTH(dReportDate),"99")
            + "-" + STRING(DAY(dReportDate),"99")).

    END METHOD.

    @openapi.openedge.export(type="REST", useReturnValue="false", writeDataSetBeforeImage="true").
    @progress.service.resourceMapping(type="REST", operation="update", URI="", alias="", mediaType="application/json").
    METHOD PUBLIC VOID UpdateMonthlyMessage (
        INPUT  poRequest  AS JsonObject,
        OUTPUT poResponse AS JsonObject
    ):

        DEFINE VARIABLE cDateString AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cMessage    AS CHARACTER NO-UNDO.
        DEFINE VARIABLE dReportDate AS DATE      NO-UNDO.

        poResponse = NEW JsonObject().

        /* Validate request */

        IF poRequest = ? THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "Request body is required.").

            RETURN.
        END.

        IF NOT poRequest:Has("rpDate") THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpDate is required.").

            RETURN.
        END.

        IF NOT poRequest:Has("rpMessage") THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpMessage is required.").

            RETURN.
        END.

        ASSIGN
            cDateString = poRequest:GetCharacter("rpDate")
            cMessage    = poRequest:GetCharacter("rpMessage").

        IF TRIM(cMessage) = "" THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "rpMessage cannot be empty.").

            RETURN.
        END.

        dReportDate = DATE(DATETIME(cDateString + "T00:00:00")) NO-ERROR.

        IF ERROR-STATUS:ERROR OR dReportDate = ? THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add(
                "message",
                "rpDate must be a valid YYYY-MM-DD date."
            ).

            RETURN.
        END.

        /* Find existing message. */

        FIND FIRST MonthMessage
            WHERE MonthMessage.rpDate = dReportDate
            EXCLUSIVE-LOCK NO-WAIT NO-ERROR.

        IF LOCKED MonthMessage THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "The monthly message is currently being updated by another user.").

            RETURN.
        END.

        IF NOT AVAILABLE MonthMessage THEN 
        DO:
            poResponse:Add("success", FALSE).
            poResponse:Add("message", "No monthly message exists for the selected date.").

            RETURN.
        END.


        /* Update record */
            MonthMessage.rpMessage = cMessage.

        /* Response */
        poResponse:Add("success", TRUE).
        poResponse:Add("message", "Monthly message updated successfully.").

        poResponse:Add("rpDate", cDateString).

    END METHOD.

END CLASS.
