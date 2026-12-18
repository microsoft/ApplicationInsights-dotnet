namespace Microsoft.ApplicationInsights.AspNetCore
{
    using System;
    using System.Collections.Generic;
    using System.Diagnostics;
    using Microsoft.AspNetCore.Http;
    using Microsoft.AspNetCore.Http.Metadata;
    using Microsoft.AspNetCore.Routing;

    /// <summary>
    /// Captures the route of an ASP.NET Core request when routing matches its endpoint, so that telemetry emitted
    /// inside the request gets the same operation name as the request.
    /// </summary>
    /// <remarks>
    /// The ASP.NET Core instrumentation sets <c>http.route</c> only when the request ends, which is after its
    /// dependencies and logs end. Routing writes the <c>Microsoft.AspNetCore.Routing.EndpointMatched</c> diagnostic
    /// event on the request thread. This class stores the route as an immutable string on the request activity at
    /// that moment, so that no <see cref="HttpContext"/> is kept or read from another thread.
    /// </remarks>
    internal sealed class HttpRouteCapture : IObserver<DiagnosticListener>, IDisposable
    {
        internal const string AspNetCoreDiagnosticListenerName = "Microsoft.AspNetCore";
        internal const string EndpointMatchedEventName = "Microsoft.AspNetCore.Routing.EndpointMatched";
        private const string RoutePropertyName = "Microsoft.ApplicationInsights.AspNetCore.HttpRoute";

        private readonly object sync = new object();
        private readonly List<IDisposable> listenerSubscriptions = new List<IDisposable>();
        private readonly IDisposable allListenersSubscription;
        private bool disposed;

        public HttpRouteCapture()
        {
            this.allListenersSubscription = DiagnosticListener.AllListeners.Subscribe(this);
        }

        /// <summary>
        /// Returns the route that was captured for the request <paramref name="activity"/>, or null.
        /// </summary>
        public static string Resolve(Activity activity)
        {
            return activity?.GetCustomProperty(RoutePropertyName) as string;
        }

        public void OnNext(DiagnosticListener listener)
        {
            if (listener.Name != AspNetCoreDiagnosticListenerName)
            {
                return;
            }

            lock (this.sync)
            {
                if (!this.disposed)
                {
                    this.listenerSubscriptions.Add(listener.Subscribe(new EventObserver(), name => name == EndpointMatchedEventName));
                }
            }
        }

        public void OnCompleted()
        {
        }

        public void OnError(Exception error)
        {
        }

        public void Dispose()
        {
            // OnNext runs under the global DiagnosticListener lock and then takes this.sync. Unsubscribing takes the
            // global lock, so do it outside this.sync to keep the lock order and avoid a deadlock.
            IDisposable[] subscriptions;
            lock (this.sync)
            {
                if (this.disposed)
                {
                    return;
                }

                this.disposed = true;
                subscriptions = this.listenerSubscriptions.ToArray();
                this.listenerSubscriptions.Clear();
            }

            this.allListenersSubscription.Dispose();
            foreach (var subscription in subscriptions)
            {
                subscription.Dispose();
            }
        }

        /// <summary>
        /// Stores the route of the matched endpoint on the nearest request activity.
        /// </summary>
        private static void OnEndpointMatched(HttpContext context)
        {
            var request = Activity.Current;
            while (request != null && request.Kind != ActivityKind.Server)
            {
                request = request.Parent;
            }

            if (request == null || context == null)
            {
                return;
            }

            request.SetCustomProperty(RoutePropertyName, GetHttpRoute(context));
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

        private sealed class EventObserver : IObserver<KeyValuePair<string, object>>
        {
            public void OnNext(KeyValuePair<string, object> value)
            {
                if (value.Key == EndpointMatchedEventName && value.Value is HttpContext context)
                {
                    try
                    {
                        OnEndpointMatched(context);
                    }
                    catch (Exception)
                    {
                        // Never fail a request because of telemetry enrichment.
                    }
                }
            }

            public void OnCompleted()
            {
            }

            public void OnError(Exception error)
            {
            }
        }
    }
}
