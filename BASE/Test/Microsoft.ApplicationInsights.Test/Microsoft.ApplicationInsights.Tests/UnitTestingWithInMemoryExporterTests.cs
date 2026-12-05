namespace Microsoft.ApplicationInsights
{
    using System;
    using System.Collections.Generic;
    using System.Diagnostics;
    using System.Linq;
    using Microsoft.ApplicationInsights.Extensibility;
    using OpenTelemetry;
    using OpenTelemetry.Logs;
    using OpenTelemetry.Metrics;
    using OpenTelemetry.Trace;
    using Xunit;

    /// <summary>
    /// Runs the sample in MigrationGuidance.md#unit-testing-with-3x. The test body and the doc code block must stay the same.
    /// </summary>
    [Collection(nameof(StartOperationExportTests))]
    public class UnitTestingWithInMemoryExporterTests : IDisposable
    {
        private const string ConnectionStringVariable = "APPLICATIONINSIGHTS_CONNECTION_STRING";
        private const string SdkDisabledVariable = "OTEL_SDK_DISABLED";

        private readonly string previousConnectionString;
        private readonly string previousSdkDisabled;

        // The sample reads the connection string from the environment, and building the configuration
        // sets OTEL_SDK_DISABLED. Both are restored in Dispose. This collection runs alone, so the
        // process-wide changes cannot affect tests that run in parallel.
        public UnitTestingWithInMemoryExporterTests()
        {
            this.previousConnectionString = Environment.GetEnvironmentVariable(ConnectionStringVariable);
            this.previousSdkDisabled = Environment.GetEnvironmentVariable(SdkDisabledVariable);
            Environment.SetEnvironmentVariable(ConnectionStringVariable, "InstrumentationKey=" + Guid.Empty);
        }

        public void Dispose()
        {
            Environment.SetEnvironmentVariable(ConnectionStringVariable, this.previousConnectionString);
            Environment.SetEnvironmentVariable(SdkDisabledVariable, this.previousSdkDisabled);
        }

        [Fact]
        public void InMemoryExportersCaptureTelemetryClientTelemetry()
        {
            var logs = new List<LogRecord>();
            var activities = new List<Activity>();
            var metrics = new List<MetricSnapshot>();

            using var configuration = new TelemetryConfiguration
            {
                ConnectionString = Environment.GetEnvironmentVariable("APPLICATIONINSIGHTS_CONNECTION_STRING"),
                SamplingRatio = 1.0f,
                DisableOfflineStorage = true,
                EnableLiveMetrics = false,
            };
            configuration.ConfigureOpenTelemetryBuilder(builder => builder
                .WithLogging(logging => logging.AddInMemoryExporter(logs))
                .WithTracing(tracing => tracing.AddInMemoryExporter(activities))
                .WithMetrics(metering => metering.AddInMemoryExporter(metrics)));

            var client = new TelemetryClient(configuration);

            client.TrackTrace("Order received");
            client.TrackEvent("OrderPlaced");
            client.TrackException(new InvalidOperationException("Out of stock"));
            client.TrackRequest("GET /orders", DateTimeOffset.UtcNow, TimeSpan.FromMilliseconds(5), "200", true);
            client.TrackDependency("HTTP", "api.contoso.com", "GET /stock", "https://api.contoso.com/stock", DateTimeOffset.UtcNow, TimeSpan.FromMilliseconds(5), "200", true);
            client.TrackMetric("QueueLength", 42);
            client.Flush();

            Assert.Contains(logs, l => l.FormattedMessage?.Contains("Order received") == true);
            Assert.Contains(logs, l => l.Attributes?.Any(a => a.Key == "microsoft.custom_event.name" && Equals(a.Value, "OrderPlaced")) == true);
            Assert.Contains(logs, l => l.Exception?.Message == "Out of stock");
            Assert.Contains(activities, a => a.DisplayName == "GET /orders" && a.Kind == ActivityKind.Server);
            Assert.Contains(activities, a => a.DisplayName == "GET /stock" && a.Kind == ActivityKind.Client);
            Assert.Contains(metrics, m => m.Name == "QueueLength");
        }
    }
}
