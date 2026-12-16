// validate-telemetry scenario: console.
// The AI changes only the lines between "VARIATION BEGIN <name>" and "VARIATION END <name>".
// run.ps1 rejects the run (exit 2) when any other line differs from this template.
namespace ValidateConsole
{
    using System;
    using System.Net.Http;
    using Microsoft.ApplicationInsights;
    using Microsoft.ApplicationInsights.DataContracts;
    using Microsoft.ApplicationInsights.Extensibility;
    using OpenTelemetry;
    using OpenTelemetry.Trace;

    internal static class Program
    {
        private static int Main()
        {
            // run.ps1 sets both variables. The connection string points to the mock ingestion endpoint.
            string echoUrl = Require("VALIDATE_ECHO_URL");
            Require("APPLICATIONINSIGHTS_CONNECTION_STRING");

            TelemetryConfiguration configuration = TelemetryConfiguration.CreateDefault();
            configuration.SamplingRatio = 1.0f;
            configuration.EnableLiveMetrics = false;
            configuration.DisableOfflineStorage = true;
            configuration.ConfigureOpenTelemetryBuilder(builder => builder.WithTracing(tracing => tracing.AddHttpClientInstrumentation()));

            // VARIATION BEGIN configure
            // VARIATION END configure

            var client = new TelemetryClient(configuration);

            using (var operation = client.StartOperation<RequestTelemetry>("ProcessOrder"))
            {
                operation.Telemetry.Url = new Uri("http://validate.local/orders/42");
                operation.Telemetry.ResponseCode = "200";
                operation.Telemetry.Success = true;
                operation.Telemetry.Properties["validate.scenario"] = "console";

                var dependency = new DependencyTelemetry(
                    "SQL",
                    "validate-db",
                    "GetOrders",
                    "SELECT * FROM Orders WHERE Id = 42",
                    DateTimeOffset.UtcNow.AddMilliseconds(-25),
                    TimeSpan.FromMilliseconds(25),
                    "0",
                    true);
                dependency.Properties["validate.scenario"] = "console";
                client.TrackDependency(dependency);

                var evt = new EventTelemetry("OrderProcessed");
                evt.Properties["validate.scenario"] = "console";
                client.TrackEvent(evt);

                var trace = new TraceTelemetry("validate-telemetry trace from console", SeverityLevel.Warning);
                trace.Properties["validate.scenario"] = "console";
                client.TrackTrace(trace);

                try
                {
                    throw new InvalidOperationException("validate-telemetry handled exception");
                }
                catch (InvalidOperationException ex)
                {
                    var exception = new ExceptionTelemetry(ex)
                    {
                        SeverityLevel = SeverityLevel.Error,
                        ProblemId = "validate-telemetry-problem",
                    };
                    exception.Properties["validate.scenario"] = "console";
                    client.TrackException(exception);
                }

                using (var http = new HttpClient())
                using (HttpResponseMessage response = http.GetAsync(echoUrl + "?order=42").GetAwaiter().GetResult())
                {
                    Console.WriteLine($"echo: {(int)response.StatusCode}");
                }

                // VARIATION BEGIN inside-operation
                // VARIATION END inside-operation
            }

            var manualRequest = new RequestTelemetry(
                "ManualRequest",
                DateTimeOffset.UtcNow.AddMilliseconds(-40),
                TimeSpan.FromMilliseconds(40),
                "201",
                true)
            {
                Url = new Uri("http://validate.local/manual"),
            };
            manualRequest.Properties["validate.scenario"] = "console";
            client.TrackRequest(manualRequest);

            // VARIATION BEGIN after-operation
            // VARIATION END after-operation

            client.Flush();
            configuration.Dispose();
            Console.WriteLine("console scenario: done");
            return 0;
        }

        private static string Require(string name)
        {
            string value = Environment.GetEnvironmentVariable(name);
            if (string.IsNullOrEmpty(value))
            {
                throw new InvalidOperationException($"Environment variable {name} is not set. Use run.ps1.");
            }

            return value;
        }
    }
}
