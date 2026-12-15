namespace Microsoft.ApplicationInsights.Processors
{
    using System;
    using System.Diagnostics;
    using Microsoft.ApplicationInsights.Internal;

    /// <summary>
    /// Resolves the operation name (<c>ai.operation.name</c>) for telemetry that is emitted inside an operation,
    /// so that dependencies, traces, events, and exceptions carry the name of their request, as in 2.x.
    /// </summary>
    /// <remarks>
    /// The Azure Monitor exporter computes the operation name only for request telemetry. For dependencies and
    /// log records, it uses only the <c>microsoft.operation_name</c> attribute. The naming rules below mirror the
    /// exporter's request naming (<c>TraceHelper.GetOperationNameV2</c>), so that a child item gets the same
    /// name as its request.
    /// </remarks>
    internal static class OperationNameResolver
    {
        private const string HttpRequestMethodTag = "http.request.method";
        private const string HttpRouteTag = "http.route";
        private const string UrlPathTag = "url.path";

        /// <summary>
        /// Returns the operation name of the nearest enclosing operation, starting at <paramref name="activity"/>
        /// and walking up its in-process parents. An explicit <c>microsoft.operation_name</c> tag on an ancestor wins.
        /// Otherwise the nearest request activity (<see cref="ActivityKind.Server"/> or <see cref="ActivityKind.Consumer"/>)
        /// names the operation. Returns null when there is no such ancestor.
        /// </summary>
        /// <param name="activity">The first activity to inspect.</param>
        /// <param name="httpRouteResolver">Optional host-specific resolver for the route of an HTTP request that is still running.</param>
        internal static string Resolve(Activity activity, Func<Activity, string> httpRouteResolver)
        {
            for (var current = activity; current != null; current = current.Parent)
            {
                if (current.GetTagItem(SemanticConventions.AttributeMicrosoftOperationName) is string explicitName
                    && explicitName.Length > 0)
                {
                    return explicitName;
                }

                if (IsRequest(current))
                {
                    return GetRequestOperationName(current, httpRouteResolver);
                }
            }

            return null;
        }

        /// <summary>
        /// Returns true when the exporter maps the activity to request telemetry.
        /// </summary>
        internal static bool IsRequest(Activity activity)
        {
            return activity.Kind == ActivityKind.Server || activity.Kind == ActivityKind.Consumer;
        }

        private static string GetRequestOperationName(Activity request, Func<Activity, string> httpRouteResolver)
        {
            if (request.GetTagItem(HttpRequestMethodTag) is string method && !string.IsNullOrWhiteSpace(method))
            {
                // Instrumentation sets http.route when the request ends; while it runs, the host can resolve it.
                var route = request.GetTagItem(HttpRouteTag) as string;
                if (string.IsNullOrWhiteSpace(route) && httpRouteResolver != null)
                {
                    route = httpRouteResolver(request);
                }

                // Same rule as the exporter: a conventional MVC route template would give every action the same name.
                if (!string.IsNullOrWhiteSpace(route) && route.IndexOf("{controller}", StringComparison.Ordinal) < 0)
                {
                    return method + " " + route;
                }

                if (request.GetTagItem(UrlPathTag) is string path && !string.IsNullOrWhiteSpace(path))
                {
                    return method + " " + path;
                }
            }

            return request.DisplayName;
        }
    }
}
