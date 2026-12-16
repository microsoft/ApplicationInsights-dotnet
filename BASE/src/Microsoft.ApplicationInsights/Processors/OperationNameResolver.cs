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
    /// exporter's request naming (<c>TelemetryItem</c>, <c>TraceHelper.GetOperationName</c> and
    /// <c>TraceHelper.GetOperationNameV2</c>), so that a child item gets the same name as its request.
    /// </remarks>
    internal static class OperationNameResolver
    {
        private const string HttpRequestMethodTag = "http.request.method";
        private const string HttpMethodTag = "http.method";
        private const string HttpRouteTag = "http.route";
        private const string UrlPathTag = "url.path";
        private const string HttpUrlTag = "http.url";
        private const string DbSystemNameTag = "db.system.name";
        private const string DbSystemTag = "db.system";
        private const string MessagingSystemTag = "messaging.system";

        private enum NamingSchema
        {
            None,
            Http,
            HttpV2,
        }

        /// <summary>
        /// Returns the operation name of the nearest enclosing operation, starting at <paramref name="activity"/>
        /// and walking up its in-process parents. An explicit <c>microsoft.operation_name</c> tag on an ancestor wins.
        /// Otherwise the nearest request activity (<see cref="ActivityKind.Server"/> or <see cref="ActivityKind.Consumer"/>)
        /// names the operation. Returns null when there is no such ancestor, or when the name of the request is not
        /// known yet.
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
                    // A request that was sampled out is not exported, so there is no request name to match. Its
                    // instrumentation also skips the tags that the name comes from.
                    return current.Recorded ? GetRequestOperationName(current, httpRouteResolver) : null;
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
            var schema = GetNamingSchema(request);
            if (schema == NamingSchema.None)
            {
                return request.DisplayName;
            }

            var method = GetTagString(request, schema == NamingSchema.HttpV2 ? HttpRequestMethodTag : HttpMethodTag);
            if (string.IsNullOrWhiteSpace(method))
            {
                return request.DisplayName;
            }

            // Instrumentation sets http.route when the request ends; while it runs, the host can resolve it.
            var route = GetTagString(request, HttpRouteTag);
            if (string.IsNullOrWhiteSpace(route) && !request.IsStopped && httpRouteResolver != null)
            {
                route = httpRouteResolver(request);
            }

            if (string.IsNullOrWhiteSpace(route))
            {
                // While the request runs, the route can still be set (for example before routing matches an endpoint).
                // A path-based name would differ from the request name and has a high cardinality, so give no name.
                if (!request.IsStopped)
                {
                    return null;
                }
            }
            else if (route.IndexOf("{controller}", StringComparison.Ordinal) < 0)
            {
                return method + " " + route;
            }

            // Same rule as the exporter: a conventional MVC route template would give every action the same name,
            // so the path is used instead.
            if (schema == NamingSchema.HttpV2)
            {
                var path = GetTagString(request, UrlPathTag);
                if (!string.IsNullOrWhiteSpace(path))
                {
                    return method + " " + path;
                }
            }
            else
            {
                var url = GetTagString(request, HttpUrlTag);
                if (!string.IsNullOrWhiteSpace(url) && Uri.TryCreate(url, UriKind.RelativeOrAbsolute, out var uri) && uri.IsAbsoluteUri)
                {
                    return method + " " + uri.AbsolutePath;
                }
            }

            return request.DisplayName;
        }

        /// <summary>
        /// Selects the naming rules in the same way as the exporter: the last of the tags that classify the activity wins.
        /// </summary>
        private static NamingSchema GetNamingSchema(Activity request)
        {
            var schema = NamingSchema.None;
            foreach (var tag in request.EnumerateTagObjects())
            {
                if (tag.Key == null || tag.Value == null)
                {
                    continue;
                }

                switch (tag.Key)
                {
                    case HttpMethodTag:
                        schema = NamingSchema.Http;
                        break;
                    case HttpRequestMethodTag:
                    case DbSystemNameTag:
                        schema = NamingSchema.HttpV2;
                        break;
                    case DbSystemTag:
                    case MessagingSystemTag:
                        schema = NamingSchema.None;
                        break;
                }
            }

            return schema;
        }

        private static string GetTagString(Activity activity, string key)
        {
            return activity.GetTagItem(key)?.ToString();
        }
    }
}
