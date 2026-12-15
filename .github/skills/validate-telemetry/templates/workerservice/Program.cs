// validate-telemetry scenario: workerservice.
// The AI changes only the lines between "VARIATION BEGIN <name>" and "VARIATION END <name>".
// run.ps1 rejects the run (exit 2) when any other line differs from this template.
namespace ValidateWorker
{
    using System;
    using System.Net.Http;
    using System.Threading;
    using System.Threading.Tasks;
    using Microsoft.ApplicationInsights;
    using Microsoft.ApplicationInsights.DataContracts;
    using Microsoft.Extensions.DependencyInjection;
    using Microsoft.Extensions.Hosting;
    using Microsoft.Extensions.Logging;

    public static class Program
    {
        public static int Main(string[] args)
        {
            // run.ps1 sets APPLICATIONINSIGHTS_CONNECTION_STRING (the mock ingestion endpoint) and VALIDATE_ECHO_URL.
            HostApplicationBuilder builder = Host.CreateApplicationBuilder(args);
            builder.Services.AddApplicationInsightsTelemetryWorkerService(options =>
            {
                options.SamplingRatio = 1.0f;
                options.EnableQuickPulseMetricStream = false;
            });
            builder.Services.AddHttpClient();
            builder.Services.AddHostedService<Worker>();

            // VARIATION BEGIN services
            // VARIATION END services

            using (IHost host = builder.Build())
            {
                host.Run();
            }

            return 0;
        }
    }

    public sealed class Worker : BackgroundService
    {
        public const int Iterations = 3;

        private readonly TelemetryClient telemetryClient;
        private readonly IHttpClientFactory httpClientFactory;
        private readonly ILogger<Worker> logger;
        private readonly IHostApplicationLifetime lifetime;
        private readonly string echoUrl;

        public Worker(TelemetryClient telemetryClient, IHttpClientFactory httpClientFactory, ILogger<Worker> logger, IHostApplicationLifetime lifetime)
        {
            this.telemetryClient = telemetryClient;
            this.httpClientFactory = httpClientFactory;
            this.logger = logger;
            this.lifetime = lifetime;
            this.echoUrl = Environment.GetEnvironmentVariable("VALIDATE_ECHO_URL")
                ?? throw new InvalidOperationException("VALIDATE_ECHO_URL is not set. Use run.ps1.");
        }

        protected override async Task ExecuteAsync(CancellationToken stoppingToken)
        {
            try
            {
                for (int iteration = 1; iteration <= Iterations; iteration++)
                {
                    using (var operation = this.telemetryClient.StartOperation<RequestTelemetry>("ProcessBatch"))
                    {
                        operation.Telemetry.Properties["validate.scenario"] = "workerservice";
                        this.logger.LogWarning("validate-telemetry trace from worker {Iteration}", iteration);

                        HttpClient http = this.httpClientFactory.CreateClient();
                        using (HttpResponseMessage response = await http.GetAsync(this.echoUrl + "?iteration=" + iteration, stoppingToken))
                        {
                            response.EnsureSuccessStatusCode();
                        }

                        if (iteration == Iterations)
                        {
                            try
                            {
                                throw new InvalidOperationException("validate-telemetry worker exception");
                            }
                            catch (InvalidOperationException ex)
                            {
                                this.logger.LogError(ex, "validate-telemetry worker failure {Iteration}", iteration);
                            }
                        }

                        // VARIATION BEGIN inside-operation
                        // VARIATION END inside-operation
                    }
                }
            }
            finally
            {
                this.lifetime.StopApplication();
            }
        }
    }
}
