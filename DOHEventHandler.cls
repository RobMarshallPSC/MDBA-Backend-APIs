/**************************************************************************************************************************
Copyright (c) 2025 by Progress Software Corporation and/or one of its subsidiaries or affiliates. All rights reserved.
***************************************************************************************************************************/
/*------------------------------------------------------------------------
    File        : DOHEventHandler
    Purpose     : Provide event listeners for the OpenEdge DOH class
    Description :
    Author(s)   : Dustin Grau (dgrau)
    Created     : Thu Jul 11 12:02:17 EDT 2024
    Notes       : Create new instance in startup.p
  ----------------------------------------------------------------------*/

block-level on error undo, throw.

using OpenEdge.Core.DateTimeAddIntervalEnum.
using OpenEdge.Core.SemanticVersion.
using OpenEdge.Core.Session.
using OpenEdge.Core.WidgetHandle.
using OpenEdge.Core.Messages.MessageManager.
using OpenEdge.Logging.ILogWriter.
using OpenEdge.Logging.LogFilterBuilderRegistry.
using OpenEdge.Logging.LoggerBuilder.
using OpenEdge.Logging.LoggerFilterRegistry.
using OpenEdge.Net.HTTP.Filter.Payload.MessageWriter.
using OpenEdge.Net.HTTP.Filter.Payload.MessageWriterErrorEventArgs.
using OpenEdge.Net.HTTP.Filter.Writer.BodyWriterRegistry.
using OpenEdge.Net.HTTP.Filter.Writer.EntityWriterRegistry.
using OpenEdge.Net.HTTP.HttpHeader.
using OpenEdge.Net.HTTP.StatusCodeEnum.
using OpenEdge.Net.HTTP.StatusCodeHelper.
using OpenEdge.Web.DataObject.AuthorizeOperationEventArgs.
using OpenEdge.Web.DataObject.DataObjectHandler.
using OpenEdge.Web.DataObject.HandlerErrorEventArgs.
using OpenEdge.Web.DataObject.HandlerLoadEntityEventArgs.
using OpenEdge.Web.DataObject.OperationInvocationEventArgs.
using OpenEdge.Web.DataObject.ServiceDiscoveryEventArgs.
using OpenEdge.Web.DataObject.ServiceRegistry.
using OpenEdge.Web.DataObject.TargetTypeEnum.
using OpenEdge.Web.DataObject.Writer.ArgumentValueWriterRegistry.
using OpenEdge.Web.DataObject.Writer.OperationHandlerRegistry.
using OpenEdge.Web.DataObject.Writer.ResponseElementWriterRegistry.
using Progress.Json.ObjectModel.JsonObject.
using Progress.Json.ObjectModel.ObjectModelParser.

class OpenEdge.Profiler.Handler.DOHEventHandler
    use-widget-pool
    final
:

    /* Circular dependency to cheat death (aka GC). */
    var private OpenEdge.Profiler.Handler.DOHEventHandler oCheat.

    /* Used to track the start of execution for a request. */
    var private datetime dInvokeTime.

    var private SemanticVersion oApiVersion.

    /* Contains the current Client-Principal token for this request. */
    var private OpenEdge.Security.Principal oPrincipal.

    /* Return the $CATALINA_BASE OS environment variable if set */
    define public property CatalinaBase as character init ? no-undo
        get():
            if CatalinaBase eq ? then
            do:
                file-info:filename = os-getenv("CATALINA_BASE":u).
                CatalinaBase = right-trim(replace(file-info:full-pathname, "~\":u, "/":u), "/":u).
                if CatalinaBase eq ? then
                    CatalinaBase = "".
            end.
            return CatalinaBase.
        end get.
        private set.

    /* Access the service-level logging manager. */
    define protected property oLogger as ILogWriter no-undo
        get():
            /* Create single logger instance for this class. */
            if not valid-object(oLogger) then
                assign oLogger = LoggerBuilder:GetLogger(this-object:getClass()).
            return oLogger.
        end get.
        private set.

    constructor public DOHEventHandler():
        assign oCheat = this-object.

        // Define the API version for this application.
        assign oApiVersion = new SemanticVersion(0, 0, 0).

        // We intend to use the name "api" instead of the default "pdo".
        OpenEdge.Web.DataObject.DataObjectHandler:HANDLER_PREFIX = "api":u.

        this-object:DefineEvents(). /* Subscribe to standard DOH events. */

        this-object:InitializeRegistries(). /* Prepare the registries. */

        this-object:GetAppVersion(). /* Get the application version info. */
    end constructor.

    destructor DOHEventHandler():
        DataObjectHandler:LoadEntity:Unsubscribe(this-object:LoadEntityHandler).
        DataObjectHandler:Invoking:Unsubscribe(this-object:InvokingHandler).
        DataObjectHandler:Invoked:Unsubscribe(this-object:InvokedHandler).
        DataObjectHandler:OperationError:Unsubscribe(this-object:OperationErrorHandler).
        DataObjectHandler:DiscoverService:Unsubscribe(this-object:DiscoverServiceHandler).
        DataObjectHandler:UnloadEntity:Unsubscribe(this-object:UnloadEntityHandler).
        DataObjectHandler:AuthorizeOperation:Unsubscribe(this-object:AuthorizeOperationHandler).
    end destructor.


    /***** Helper Methods *****/


    method private void SessionCleanup ( ):
        /* Always end this session for the current user (apply "reset" CP token). */

        // @TODO: Implement an assertion of a "no-access" identity against the connected database.

        delete object oPrincipal no-error. /* Delete the CP token. */
    end method. /* SessionCleanup */


    method private character GetStatusReason ( input piStatusCode as integer ):
        var character cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:Unknown).

        case piStatusCode: /* Provide known reasons for common HTTP status codes. */
            when 200 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:OK).
            when 201 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:Created).
            when 204 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:NoContent).
            when 400 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:BadRequest).
            when 404 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:NotFound).
            when 409 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:Conflict).
            when 418 then cReason = "I'm a teapot":u. /* Legit status, per RFC2324 ;) */
            when 429 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:TooManyRequests).
            when 500 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:InternalServerError).
            when 502 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:BadGateway).
            when 503 then cReason = StatusCodeHelper:GetMessage(StatusCodeEnum:ServiceUnavailable).
        end case.

        return cReason.
    end method. /* GetStatusReason */


    method private void DefineEvents ( ):
        DataObjectHandler:LoadEntity:Subscribe(this-object:LoadEntityHandler).
        DataObjectHandler:Invoking:Subscribe(this-object:InvokingHandler).
        DataObjectHandler:Invoked:Subscribe(this-object:InvokedHandler).
        DataObjectHandler:OperationError:Subscribe(this-object:OperationErrorHandler).
        DataObjectHandler:DiscoverService:Subscribe(this-object:DiscoverServiceHandler).
        DataObjectHandler:UnloadEntity:Subscribe(this-object:UnloadEntityHandler).
        DataObjectHandler:AuthorizeOperation:Subscribe(this-object:AuthorizeOperationHandler).
    end method. /* Define Events */


    method private void InitializeRegistries ( ):
        var character cServiceMapPath = ?.
        var datetime-tz dStart = now. /* Mark start time. */

        /* Start some of the internal registries by accessing the static properties. */
        ArgumentValueWriterRegistry:Registry.
        BodyWriterRegistry:Registry.
        EntityWriterRegistry:Registry.
        LogFilterBuilderRegistry:Registry.
        LoggerFilterRegistry:Registry.
        OperationHandlerRegistry:Registry.
        ResponseElementWriterRegistry:Registry.
        ServiceRegistry:Registry.

        /* Initialize the registry of "Profiler" application messages (defaul locale: en-US). */
        MessageManager:Instance:AddGroup("Profiler").

        /* Discover any file-based DOH services if catalog.map file exists on disk. */
        if file-info:full-pathname ne ? then /* When file is present, obtain the base path of the file. */
            assign cServiceMapPath = replace(substring(file-info:full-pathname, 1, length(file-info:full-pathname) - length(file-info:file-name)), "~\", "/").

        if (cServiceMapPath gt "") eq true then do:
            /* Use the base path of the catalog.map file to know where to look for other available .MAP files. */
            oLogger:Debug(substitute("Loading all Service Registry data from '&1'":u, cServiceMapPath)).
            OpenEdge.Web.DataObject.ServiceRegistry:RegisterAllFromFolder(cServiceMapPath).
        end. /* cServiceMapPath */

        /* Log the end of the initialization process with an elapsed time. */
        oLogger:Info(substitute("Finished Loading Resource Metadata in &1ms":u, interval(now, dStart, string(DateTimeAddIntervalEnum:Milliseconds)))).
    end method. /* InitializeRegistries */


    method private void GetAppVersion ( ):
        var ObjectModelParser oParser = new ObjectModelParser().
        var character cFilePath, cVersion.
        var JsonObject oVersion.

        oLogger:Debug(substitute("Checking for '&1/version.json'":u, this-object:CatalinaBase)).

        /* Extract the version info from the JSON file and parse into a SemanticVersion object. */
        file-info:file-name = substitute("&1/version.json":u, this-object:CatalinaBase).
        assign cFilePath = file-info:full-pathname.
        if cFilePath ne ? then do:
            assign oVersion = cast(oParser:ParseFile(cFilePath), JsonObject).

            if valid-object(oVersion) and oVersion:Has("version") then
                assign cVersion = oVersion:GetCharacter("version").

            if (cVersion gt "") eq true then
                assign oApiVersion = SemanticVersion:Parse(cVersion).
        end.

        catch err as Progress.Lang.Error:
            oLogger:Error(substitute("Error obtaining version info: &1ms":u, err:GetMessage(1))).
        end catch.
        finally:
            delete object oParser no-error.
            delete object oVersion no-error.
        end finally.
    end method. /* GetAppVersion */


    /***** Event Methods *****/


    /* Event published to perform a security check before running an entity.
     * @param Progress.Lang.Object The handler publishing the event
     * @param ServiceDiscoveryEventArgs Event args for this event
     */
    method private void AuthorizeOperationHandler ( input poSender    as Progress.Lang.Object,
                                                    input poEventArgs as AuthorizeOperationEventArgs):
        /* Operation is an object of type "MappedOperation" representing the current operation. */
        if extent(poEventArgs:Operation:AccessControl) ne ? then do:
            oLogger:Debug(substitute("Operation target '&1:&2' has ACL roles [&3]":u,
                                     poEventArgs:Operation:TargetName,
                                     poEventArgs:Operation:TargetFunction,
                                     OpenEdge.Core.String:Join(poEventArgs:Operation:AccessControl, ",":u))).

            /* User should be an object of type "Principal" obtained via the session:current-request-info. */
            if valid-object(poEventArgs:User) and valid-handle(poEventArgs:User:Token) then
                oLogger:Debug(substitute("Found user information for '&1@&2' with roles '&3'":u,
                                         poEventArgs:User:Token:user-id,
                                         poEventArgs:User:Token:domain-name,
                                         poEventArgs:User:Token:roles)).
        end. /* Has AccessControl */
    end method. /* AuthorizeOperationHandler */


    /* Event published to discover information about an available service.
     * eg. Determine the API version based on URL or header information.
     * @param Progress.Lang.Object The handler publishing the event
     * @param ServiceDiscoveryEventArgs Event args for this event
     */
    method private void DiscoverServiceHandler ( input poSender    as Progress.Lang.Object,
                                                 input poEventArgs as ServiceDiscoveryEventArgs):
        /* Existing pattern uses the URL path to determine the name and URI of the current service being requested,
         * essentially the part after the /web/<prefix>/ segment of our request. Once the name and URI of the service
         * has been isolated, use either poEventArgs:Registry or ServiceRegistry object instance is consulted via
         * HasService() and GetService() by poEventArgs:Name and poEventArgs:Version and assigned to poEventArgs:Service.
         * The default pattern is /pdo[[/{version}]/{service}] but could be adjusted to meet your needs.
         */
        var datetime-tz dStart = now. /* Record start of discovery process. */

        /* If we have a service, or something already went wrong, return. */
        if valid-object(poEventArgs:Service) or poEventArgs:Cancel or valid-object(poEventArgs:Error) then return.

        /* Output the parsed service-related values as seen by the registry. */
        oLogger:Debug(substitute("DISCOVER - WebApp: &1 | Service: &2 v&3 | URI: &4 [&5 &6]":u,
                                 poEventArgs:Request:WebAppPath,
                                 poEventArgs:Name, SemanticVersion:Parse(poEventArgs:version):ToString(),
                                 poEventArgs:ServiceURI, poEventArgs:Request:Method, poEventArgs:Request:URI:ToString())).
    end method. /* DiscoverServiceHandler */


    /* Event published to invoke/load a piece of business logic (aka Business Entity).
     * If none exists, we try a simple DYNAMIC-NEW.
     * @param Progress.Lang.Object The handler publishing the event
     * @param HandlerLoadEntityEventArgs Event args for this event
     */
    method private void LoadEntityHandler ( input poSender    as Progress.Lang.Object,
                                            input poEventArgs as HandlerLoadEntityEventArgs ):
        /* Determine the target type of the entity, which for this implementation should be Class or Procedure. */
        var TargetTypeEnum oTargetType = TargetTypeEnum:GetEnum(poEventArgs:Operation:TargetType).

        /* Leave a log message that the DOH event handler is being loaded. */
        oLogger:Debug(substitute("DOH-LOAD - Requested Entity '&1' as &2":u, poEventArgs?:Operation?:TargetName, poEventArgs?:Operation?:TargetType)).

        /* Attempt to load the requested service for this business entity. */
        case oTargetType:
            when TargetTypeEnum:Class then do:
                define variable oServiceClass as Progress.Lang.Class no-undo.
                assign oServiceClass = Progress.Lang.Class:GetClass(poEventArgs?:Operation?:TargetName) no-error.
                if valid-object(oServiceClass) then do:
                    /* Leave a log message that the DOH event handler has been loaded. */
                    oLogger:Debug(substitute("DOH-LOAD - Located Class Entity '&1'":u, oServiceClass:TypeName)).
                end. /* valid-object */
            end. /* class */

            when TargetTypeEnum:Procedure then do:
                define variable hProcedure as handle no-undo.

                /* Start the procedure as a persistent handle and store in an OE.Core.WidgetHandle class. */
                run value(poEventArgs:Operation:TargetName) persistent set hProcedure.
                assign poEventArgs:BusinessEntity = new WidgetHandle(hProcedure, true). /* true = auto-destroy */

                /* Leave a log message that the DOH event handler has been loaded. */
                oLogger:Debug(substitute("DOH-LOAD - Located Procedure Entity '&1'":u, poEventArgs?:Operation?:TargetName)).
            end. /* procedure */

            otherwise
                assign poEventArgs:BusinessEntity = ?.
        end case. /* oTargetType */

        /**
         * If we do not have an available entity by now, the default event logic will be run within the DOH class.
         */
    end method. /* LoadEntityHandler */


    /* Event published before the business logic function is called by the handler.
     * @param Progress.Lang.Object The handler publishing the event
     * @param OperationInvocationEventArgs Event args for this event
     */
    method private void InvokingHandler ( input poSender    as Progress.Lang.Object,
                                          input poEventArgs as OperationInvocationEventArgs ):
        var character cLocale = "". // Store the user's locale, when available.
        assign dInvokeTime = now. // Remember when we start execution.

        /* Determine the target type of the entity. */
        define variable oTargetType as TargetTypeEnum no-undo.
        assign oTargetType = TargetTypeEnum:GetEnum(poEventArgs?:Operation?:TargetType).

        if poEventArgs:Operation:ServiceURI eq "/" then
            oLogger:Debug(substitute("INVOKING - &1 '&2' [&3]":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:TargetName)).

        if oTargetType eq TargetTypeEnum:Procedure then
            oLogger:Debug(substitute("INVOKING - &1 /&2 &3 -> '&4' in &5":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:ServiceURI,
                                     poEventArgs:Operation:TargetFunction,
                                     poEventArgs:Operation:TargetName)).
        else
            oLogger:Debug(substitute("INVOKING - &1 /&2/&3 -> &4:&5":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:ServiceURI,
                                     poEventArgs:Operation:TargetName,
                                     poEventArgs:Operation:TargetFunction)).

        /**
         * Assert the current user's identity for this session request.
         *
         * Note: For working with anonymous security, ensure the following are set:
         *  OEClientPrincipalFilter.anonymous=true
         *  OEClientPrincipalFilter.sealAnonymous=true
         *  OEClientPrincipalFilter.passthru=true
         *
         * No principal token will be available without the above settings present.
         */
        assign oPrincipal = OpenEdge.Security.Principal:Import(session:current-request-info).
        if valid-object(oPrincipal) then do:
            oLogger:Debug(substitute("Asserting user information for '&1@&2' with roles '&3'":u,
                          oPrincipal:Token:user-id,
                          oPrincipal:Token:domain-name,
                          oPrincipal:Token:roles)).

            // @TODO: Implement some form of assertion of this identity against the connected database.
        end.

        /* Extract the user's locale from an Accept-Language header, if present. */
        if poEventArgs:Request:HasHeader("Accept-Language") then
            assign cLocale = poEventArgs:request:GetHeader("Accept-Language"):Value.

        /* Further process any extracted language, or fall back to a default. */
        if (cLocale gt "") eq true and entry(1, cLocale) matches "*-*" then do:
            assign cLocale = entry(1, cLocale). // First entry should be a language tag: "<lang>-<COUNTRY>"
            oLogger:Debug(substitute("Detected user's locale as '&1' from Accept-Language header":u, cLocale)).
        end.
        else
            assign cLocale = MessageManager:Instance:GetDefaultLocale().

        /* Set the locale for messages within this request. */
        MessageManager:Instance:SetLocale(cLocale).
        oLogger:Debug(substitute("Current locale for application messages: '&1'":u, MessageManager:Instance:GetCurrentLocale())).

        catch err as Progress.Lang.Error:
            assign poEventArgs:Error = err.
            oLogger:Error(substitute("INVOKING - &1: &2":u, poEventArgs?:Operation?:TargetName, err:GetMessage(1))).
        end catch.
    end method. /* InvokingHandler */


    /* Event published after the business logic function was called by the handler.
     * @param Progress.Lang.Object The handler publishing the event
     * @param OperationInvocationEventArgs Event args for this event
     */
    method private void InvokedHandler ( input poSender    as Progress.Lang.Object,
                                         input poEventArgs as OperationInvocationEventArgs ):
        var int64 iElapsed = 0.

        if valid-object(poEventArgs?:Response) then do on error undo, leave:
            define variable oHeader as HttpHeader no-undo.

            // Provide server timing information as defined by https://w3c.github.io/server-timing/
            if dInvokeTime ne ? then do:
                assign iElapsed = interval(now, dInvokeTime, string(OpenEdge.Core.DateTimeAddIntervalEnum:Milliseconds)).
                assign oHeader = new HttpHeader("Server-Timing":u, substitute('app;desc="ABL";dur=&1':u, trim(string(iElapsed, ">>>,>>>,>>9")))).
                poEventArgs:Response:SetHeader(oHeader).
            end.

            // Add an application-specific header to describe the API version in use. */
            assign oHeader = new HttpHeader("OEMP-API-Version":u, oApiVersion:ToString()).
            poEventArgs:Response:SetHeader(oHeader).
        end. /* has Response */

        /* Determine the target type of the entity. */
        define variable oTargetType as TargetTypeEnum no-undo.
        assign oTargetType = TargetTypeEnum:GetEnum(poEventArgs?:Operation?:TargetType).

        if poEventArgs:Operation:ServiceURI eq "/" then
            oLogger:Debug(substitute("INVOKED_ - &1 '&2' [&3] (&4ms)":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:TargetName,
                                     iElapsed)).

        if valid-object(oTargetType) and oTargetType eq TargetTypeEnum:Procedure then
            oLogger:Debug(substitute("INVOKED_ - &1 /&2 &3 -> '&4' in &5":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:ServiceURI,
                                     poEventArgs:Operation:TargetFunction,
                                     poEventArgs:Operation:TargetName)).
        else
            oLogger:Debug(substitute("INVOKED_ - &1 /&2/&3 -> &4:&5 (&6ms)":u,
                                     string(poEventArgs:Operation:Method),
                                     poEventArgs:Service:Name,
                                     poEventArgs:Operation:ServiceURI,
                                     poEventArgs:Operation:TargetName,
                                     poEventArgs:Operation:TargetFunction,
                                     iElapsed)).

        catch err as Progress.Lang.Error:
            assign poEventArgs:Error = err.
            oLogger:Error(substitute("INVOKED_ - &1: &2":u, poEventArgs?:Operation?:TargetName, err:GetMessage(1))).
        end catch.
        finally:
            this-object:SessionCleanup(). /* Perform any necessary cleanup. */
        end finally.
    end method. /* InvokedHandler */


    /* Event published when an error is encountered by the DataObjectHandler, as raised by the BusinessEntity.
     * @param Progress.Lang.Object The handler publishing the event
     * @param HandlerErrorEventArgs Event args for this event
     */
    method private void OperationErrorHandler ( input poSender    as Progress.Lang.Object,
                                                input poEventArgs as HandlerErrorEventArgs ):
        var logical lErrorHandled = false.
        var int64 iElapsed = 0.

        if valid-object(poEventArgs?:Response) and dInvokeTime ne ? then do on error undo, leave:
            define variable oHeader as HttpHeader no-undo.

            /* Add the elapsed time for this request as a custom header value. */
            assign iElapsed = interval(now, dInvokeTime, string(OpenEdge.Core.DateTimeAddIntervalEnum:Milliseconds)).
            assign oHeader = new HttpHeader("X-Elapsed", trim(string(iElapsed, ">>>,>>>,>>9")) + "ms").
            poEventArgs:Response:SetHeader(oHeader).
        end. /* iStart gt 0 */

        // This should be the still-loaded BusinessEntity instance. If it's an IStandardService we can use it to transform errors for the response body.
        if valid-object(poEventArgs?:BusinessEntity) and poEventArgs?:BusinessEntity:GetClass():IsA("OpenEdge.Profiler.Interface.IStandardService") then do:
            oLogger:Trace(substitute("Originating BusinessEntity: &1":u, poEventArgs?:BusinessEntity:GetClass():TypeName)).

            // Should be a OpenEdge.Web.WebResponse object which is an HttpMessage and thus has an Entity.
            if valid-object(poEventArgs?:Response) and poEventArgs?:Response:GetClass():IsA("OpenEdge.Web.WebResponse") then do:
                // Should be some variation of the Progress.Lang.Error class.
                if valid-object(poEventArgs?:OperationError) then do:
                    // Refer to the PrepareMessages method in an IStandardService to transform the entity as necessary (expected as JSON).
                    cast(poEventArgs:Response, OpenEdge.Web.WebResponse):Entity = cast(poEventArgs:BusinessEntity,
                                                                                       OpenEdge.Profiler.Interface.IStandardService):PrepareMessages(poEventArgs:OperationError).

                    // When a valid object exists for the Entity we can expect that it was a valid response and we can set additional properties.
                    if valid-object(poEventArgs:Response) and valid-object(poEventArgs:Response:Entity) then do:
                        oLogger:Trace(substitute("Response Entity: &1":u, cast(poEventArgs:Response, OpenEdge.Web.WebResponse):Entity:GetClass():TypeName)).

                        poEventArgs:Cancel = true. // Cancel the default behavior in the calling program as we handled this error already.
                        assign lErrorHandled = true.

                        cast(poEventArgs:Response, OpenEdge.Web.WebResponse):StatusCode = StatusCodeEnum:InternalServerError:GetValue().
                        oLogger:Trace(substitute("Response StatusCode: &1":u, cast(poEventArgs?:Response, OpenEdge.Web.WebResponse):StatusCode)).
                    end.
                end. // Valid OperationError
            end. // Valid Response
        end. // Valid BusinessEntity

        if not lErrorHandled then
            oLogger:Error(substitute("OP-ERROR - &1: &2":u, poEventArgs?:Operation?:TargetName,
                          if valid-object(poEventArgs?:OperationError) then poEventArgs?:OperationError:GetMessage(1)
                                                                   else "-no valid error object-")).

        catch err as Progress.Lang.Error:
            /* Just provide a message, but don't throw this as an error (we want to focus on what the entity threw). */
            oLogger:Error(substitute("An error occurred while handling an Operation Error: &1":u, err:GetMessage(1))).
        end catch.
        finally:
            this-object:SessionCleanup(). /* Perform any necessary cleanup. */
        end finally.
    end method. /* OperationErrorHandler */


    /* Event published to unload a piece of business logic (aka Business Entity).
     * @param Progress.Lang.Object The handler publishing the event
     * @param HandlerLoadEntityEventArgs Event args for this event
     */
    method private void UnloadEntityHandler ( input poSender    as Progress.Lang.Object,
                                              input poEventArgs as HandlerLoadEntityEventArgs ):
        /* Determine the target type of the entity. */
        var TargetTypeEnum oTargetType = TargetTypeEnum:GetEnum(poEventArgs?:Operation?:TargetType).

        if valid-object(oTargetType) and oTargetType eq TargetTypeEnum:Procedure then do:
            /* Directly destroy the WidgetHandle class around any procedures (auto-destroys procedure handle). */
            delete object poEventArgs:BusinessEntity no-error.
            assign poEventArgs:BusinessEntity = ?.
        end. /* procedure */

        /* Leave a log message that the DOH event handler has been loaded. */
        oLogger:Debug(substitute("DOH-UNLD - Unloading Entity '&1'":u, poEventArgs?:Operation?:TargetName)).

        /* Restore the default locale for user messages. */
        MessageManager:Instance:SetLocale(MessageManager:Instance:GetDefaultLocale()).
        oLogger:Debug(substitute("DOH-UNLD - Restored Default Locale '&1'":u, MessageManager:Instance:GetCurrentLocale())).
    end method. /* UnloadEntityHandler */

end class.