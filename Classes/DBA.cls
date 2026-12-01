/* DBA.cls */

@program FILE(name="DBA.cls", module="AppServer").
@openapi.openedge.export FILE(type="REST", executionMode="singleton", useReturnValue="false", writeDataSetBeforeImage="false").
@progress.service.resource FILE(name="DBA", URI="/", schemaName="dsDBA", schemaFile="MDBA_Project/AppServer/dba.i").


BLOCK-LEVEL ON ERROR UNDO, THROW.

USING Progress.Lang.AppError FROM PROPATH.
USING Progress.Lang.Error FROM PROPATH.
USING Progress.Json.ObjectModel.JsonObject FROM PROPATH. 
USING Progress.Json.ObjectModel.ObjectModelParser FROM PROPATH.
USING OpenEdge.BusinessLogic.BusinessEntity FROM PROPATH.

CLASS DBA:
    /* Define Temp Table and DataSet */
    {dba.i}

    @openapi.openedge.export(type="REST", useReturnValue="false", writeDataSetBeforeImage="true").
    @progress.service.resourceMapping(type="REST", operation="read", URI="", alias="", mediaType="application/json"). 
    METHOD PUBLIC VOID GetAllDBA(OUTPUT pcResponse AS LONGCHAR):
        DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDBACode  AS CHARACTER NO-UNDO.

        /* Start clean in case this instance is reused between requests. */
        DATASET dsDBA:EMPTY-DATASET().

        /* Static reference to the bpdba table (schema must be available at compile time). */
        FOR EACH bpdba NO-LOCK 
            BY bpdba.location
            BY bpdba.dba_code:

            ASSIGN
                cLocation = TRIM(STRING(bpdba.location))
                cDBACode  = TRIM(STRING(bpdba.dba_code)).

            IF cLocation NE "":U AND cDBACode NE "":U THEN DO:
                CREATE ttDBA.
                ASSIGN
                    ttDBA.location    = CAPS(cLocation)
                    ttDBA.dbacode     = CAPS(cDBACode)
        	    ttDBA.dbaID       = bpdba.dba_id
        	    ttDBA.name        = bpdba.name
        	    ttDBA.phone       = bpdba.phone
        	    ttDBA.mpName      = bpdba.mp_name
        	    ttDBA.etName      = bpdba.et_name
        	    ttDBA.shortName   = bpdba.short-name
        	    ttDBA.OnCallOrder = bpdba.oncall-order
        	    ttDBA.active      = bpdba.active.
            END.
        END.

        /* Last argument (omit-outer-object = TRUE) emits a bare array: [ {...}, {...} ]
           rather than {"ttDBA":[ ... ]}. FALSE for formatted gives compact JSON. */
        TEMP-TABLE ttDBA:WRITE-JSON("LONGCHAR":U, pcResponse, FALSE, "UTF-8":U, FALSE, TRUE).

        CATCH oError AS Error:
            DEFINE VARIABLE iMessage AS INTEGER NO-UNDO.

            DO iMessage = 1 TO oError:NumMessages:
                LOG-MANAGER:WRITE-MESSAGE(
                    SUBSTITUTE(
                        "GetDBA DataObjectHandler failure: &1":U,
                        oError:GetMessage(iMessage)),
                    "GetDBA":U).
            END.

            UNDO, THROW oError.
        END CATCH.
    END METHOD.

    @openapi.openedge.export(type="REST", useReturnValue="false", writeDataSetBeforeImage="true").
    @progress.service.resourceMapping(type="REST", operation="read", URI="", alias="", mediaType="application/json"). 
    METHOD PUBLIC VOID GetActiveDBA(OUTPUT pcResponse AS LONGCHAR):
        DEFINE VARIABLE cLocation AS CHARACTER NO-UNDO.
        DEFINE VARIABLE cDBACode  AS CHARACTER NO-UNDO.

        /* Start clean in case this instance is reused between requests. */
        DATASET dsDBA:EMPTY-DATASET().

        /* Static reference to the bpdba table (schema must be available at compile time). */
        FOR EACH bpdba NO-LOCK  WHERE bpdba.active
            BY bpdba.location
            BY bpdba.dba_code:

            ASSIGN
                cLocation = TRIM(STRING(bpdba.location))
                cDBACode  = TRIM(STRING(bpdba.dba_code)).

            IF cLocation NE "":U AND cDBACode NE "":U THEN DO:
                CREATE ttDBA.
                ASSIGN
                    ttDBA.location    = CAPS(cLocation)
                    ttDBA.dbacode     = CAPS(cDBACode)
        	    ttDBA.dbaID       = bpdba.dba_id
        	    ttDBA.name        = bpdba.name
        	    ttDBA.phone       = bpdba.phone
        	    ttDBA.mpName      = bpdba.mp_name
        	    ttDBA.etName      = bpdba.et_name
        	    ttDBA.shortName   = bpdba.short-name
        	    ttDBA.OnCallOrder = bpdba.oncall-order
        	    ttDBA.active      = bpdba.active.
            END.
        END.

        /* Last argument (omit-outer-object = TRUE) emits a bare array: [ {...}, {...} ]
           rather than {"ttDBA":[ ... ]}. FALSE for formatted gives compact JSON. */
        TEMP-TABLE ttDBA:WRITE-JSON("LONGCHAR":U, pcResponse, FALSE, "UTF-8":U, FALSE, TRUE).

        CATCH oError AS Error:
            DEFINE VARIABLE iMessage AS INTEGER NO-UNDO.

            DO iMessage = 1 TO oError:NumMessages:
                LOG-MANAGER:WRITE-MESSAGE(
                    SUBSTITUTE(
                        "GetDBA DataObjectHandler failure: &1":U,
                        oError:GetMessage(iMessage)),
                    "GetDBA":U).
            END.

            UNDO, THROW oError.
        END CATCH.
    END METHOD.

END CLASS.
