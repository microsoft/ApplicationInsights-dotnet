// validate-telemetry scenario: aspnetcore.
// The AI changes only the lines between "VARIATION BEGIN <name>" and "VARIATION END <name>".
// run.ps1 rejects the run (exit 2) when any other line differs from this template.
namespace ValidateAspNetCore
{
    using System;
    using System.Collections.Generic;
    using System.Diagnostics;
    using System.Net.Http;
    using System.Threading.Tasks;
    using Microsoft.ApplicationInsights;
    using Microsoft.AspNetCore.Builder;
    using Microsoft.AspNetCore.Http;
    using Microsoft.Extensions.DependencyInjection;
    using Microsoft.Extensions.Hosting;
    using Microsoft.Extensions.Logging;

    public static class Program
    {
        public static int Main(string[] args)
        {
            // run.ps1 sets APPLICATIONINSIGHTS_CONNECTION_STRING (the mock ingestion endpoint),
            // ASPNETCORE_URLS, and VALIDATE_ECHO_URL.
            string echoUrl = Environment.GetEnvironmentVariable("VALIDATE_ECHO_URL")
                ?? throw new InvalidOperationException("VALIDATE_ECHO_URL is not set. Use run.ps1.");

            WebApplicationBuilder builder = WebApplication.CreateBuilder(args);
            builder.Services.AddApplicationInsightsTelemetry(options =>
            {
                options.SamplingRatio = 1.0f;
                options.EnableQuickPulseMetricStream = false;
            });
            builder.Services.AddHttpClient();

            // VARIATION BEGIN services
            // VARIATION END services

            WebApplication app = builder.Build();

            app.MapGet("/api/orders/{id}", async (string id, IHttpClientFactory httpClientFactory, TelemetryClient telemetryClient, ILogger<OrdersEndpoint> logger) =>
            {
                Activity.Current?.SetTag("validate.scenario", "aspnetcore");
                logger.LogWarning("validate-telemetry trace from aspnetcore {OrderId}", id);

                HttpClient http = httpClientFactory.CreateClient();
                using (HttpResponseMessage response = await http.GetAsync(echoUrl + "?order=" + id))
                {
                    response.EnsureSuccessStatusCode();
                }

                telemetryClient.TrackEvent("OrderViewed", new Dictionary<string, string> { ["validate.scenario"] = "aspnetcore" });

                // VARIATION BEGIN inside-request
                // VARIATION END inside-request

                return Results.Ok(new { id });
            });

            app.MapGet("/api/fail", (HttpContext context) =>
            {
                throw new InvalidOperationException("validate-telemetry unhandled exception");
            });

            app.MapPost("/shutdown", (IHostApplicationLifetime lifetime) =>
            {
                lifetime.StopApplication();
                return Results.Accepted();
            });

            // VARIATION BEGIN endpoints
            // VARIATION END endpoints

            app.Run();
            return 0;
        }

        private sealed class OrdersEndpoint
        {
        }
    }
}
