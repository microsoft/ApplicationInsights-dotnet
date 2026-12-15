namespace Microsoft.ApplicationInsights.AspNetCore
{
    using System;
    using System.Diagnostics;
    using Microsoft.AspNetCore.Http;
    using Microsoft.AspNetCore.Http.Metadata;
    using Microsoft.AspNetCore.Routing;
    using OpenTelemetry.Instrumentation.AspNetCore;

    /// <summary>
    /// Resolves the route of an ASP.NET Core request while the request is still running, so that telemetry
    /// emitted inside the request gets the same operation name as the request.
    /// </summary>
    /// <remarks>
    /// The ASP.NET Core instrumentation sets <c>http.route</c> only when the request ends, which is after its
    /// dependencies and logs end. To read the route earlier, the request activity keeps a reference to its
    /// <see cref="HttpContext"/>, which <see cref="Enrich"/> stores through
    /// <see cref="AspNetCoreTraceInstrumentationOptions.EnrichWithHttpRequest"/>.
    /// </remarks>
    internal static class HttpRouteResolver
    {
        private const string HttpContextPropertyName = "Microsoft.ApplicationInsights.AspNetCore.HttpContext";

        /// <summary>
        /// Adds the enrichment to the instrumentation options. The existing enrichment, if any, still runs.
        /// </summary>
        public static void AddEnrichment(AspNetCoreTraceInstrumentationOptions options)
        {
            var previousRequest = options.EnrichWithHttpRequest;
            options.EnrichWithHttpRequest = (activity, request) =>
            {
                Enrich(activity, request);
                previousRequest?.Invoke(activity, request);
            };

            // At the end of the request, http.route is on the activity; release the pooled HttpContext.
            var previousResponse = options.EnrichWithHttpResponse;
            options.EnrichWithHttpResponse = (activity, response) =>
            {
                activity?.SetCustomProperty(HttpContextPropertyName, null);
                previousResponse?.Invoke(activity, response);
            };
        }

        /// <summary>
        /// Stores the <see cref="HttpContext"/> of the request on its activity.
        /// </summary>
        public static void Enrich(Activity activity, HttpRequest request)
        {
            activity?.SetCustomProperty(HttpContextPropertyName, request?.HttpContext);
        }

        /// <summary>
        /// Returns the route of the request of <paramref name="activity"/>, or null when it is not known yet.
        /// </summary>
        public static string Resolve(Activity activity)
        {
            // After the request ends, the HttpContext can be reused for another request.
            if (activity == null || activity.IsStopped
                || activity.GetCustomProperty(HttpContextPropertyName) is not HttpContext context)
            {
                return null;
            }

            try
            {
                return GetHttpRoute(context);
            }
            catch (ObjectDisposedException)
            {
                return null;
            }
        }

        // Adapted from OpenTelemetry.Instrumentation.AspNetCore (HttpContextExtensions.GetHttpRoute), so that the
        // route matches the http.route that the instrumentation sets on the request when it ends.
        private static string GetHttpRoute(HttpContext context)
        {
            var endpoint = context.GetEndpoint();
            if (endpoint == null && context.Items.TryGetValue("__OriginalEndpoint", out var original) && original is Endpoint originalEndpoint)
            {
                endpoint = originalEndpoint;
            }

            var route = endpoint?.Metadata.GetMetadata<IRouteDiagnosticsMetadata>()?.Route;
            if (string.IsNullOrEmpty(route))
            {
                if (context.GetRouteValue("page") is string page && !string.IsNullOrEmpty(page))
                {
                    return page;
                }
            }

            return route == null ? null : (route.Length == 0 ? "/" : route);
        }
    }
}
