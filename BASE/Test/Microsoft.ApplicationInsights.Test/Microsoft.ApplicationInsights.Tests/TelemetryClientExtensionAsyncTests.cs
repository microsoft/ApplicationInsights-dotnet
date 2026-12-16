using System.Diagnostics;

namespace Microsoft.ApplicationInsights
{

    using Extensibility.Implementation;
    using Microsoft.ApplicationInsights.Channel;
    using Microsoft.ApplicationInsights.DataContracts;
    using Microsoft.ApplicationInsights.Extensibility;
    using Microsoft.ApplicationInsights.Tests;
    using Xunit;
    using OpenTelemetry;
    using OpenTelemetry.Logs;
    using OpenTelemetry.Trace;
    using System;
    using System.Collections.Generic;
    using System.Runtime.CompilerServices;
    using System.Threading;
    using System.Threading.Tasks;


    /// <summary>
    /// Tests corresponding to TelemetryClientExtension methods.
    /// </summary>
    [Collection("TelemetryClientTests")]
    public class TelemetryClientExtensionAsyncTests : IDisposable
    {
        private TelemetryClient telemetryClient;
        private List<ITelemetry> sendItems;
        private List<Activity> traceItems;
        private List<LogRecord> logItems;
        private object sendItemsLock;

        public TelemetryClientExtensionAsyncTests()
        {
            var configuration = new TelemetryConfiguration();
            configuration.SamplingRatio = 1.0f;
            this.sendItems = new List<ITelemetry>();
            this.traceItems = new List<Activity>();
            this.logItems = new List<LogRecord>();
            this.sendItemsLock = new object();
            var instrumentationKey = Guid.NewGuid().ToString();
            configuration.ConnectionString = "InstrumentationKey=" + instrumentationKey;
            configuration.ConfigureOpenTelemetryBuilder(b => b.WithTracing(t => t.AddInMemoryExporter(traceItems)).WithLogging(l => l.AddInMemoryExporter(logItems)));
            this.telemetryClient = new TelemetryClient(configuration);
        }

        public void Dispose()
        {
            this.telemetryClient?.TelemetryConfiguration?.Dispose();
        }

        /// <summary>
        /// Ensure that context being propagated via async/await.
        /// </summary>
        [Fact]
        public async Task ContextPropagatesThroughAsyncAwait()
        {
            await RunFromDedicatedThread(this.TestAsync);
        }

        /// <summary>
        /// Actual async test method.
        /// </summary>
        /// <returns>Task to await.</returns>
        public async Task TestAsync()
        {
            Activity activity;
            using (var op = this.telemetryClient.StartOperation<RequestTelemetry>("request"))
            {
                activity = Activity.Current;

                var id1 = Thread.CurrentThread.ManagedThreadId;
                this.telemetryClient.TrackTrace("trace1");

                //HttpClient client = new HttpClient();
                await Task.Delay(TimeSpan.FromMilliseconds(100));//client.GetStringAsync("http://bing.com");

                // A plain await can resume on the same thread (xUnit's sync context or the thread pool
                // may reuse it), so force the continuation onto a new thread to guarantee a thread switch.
                await new ResumeOnNewThreadAwaitable();

                var id2 = Thread.CurrentThread.ManagedThreadId;
                this.telemetryClient.TrackTrace("trace2");

                Assert.NotEqual(id1, id2);
            }

            Assert.Equal(1, traceItems.Count);
            Assert.Equal(2, logItems.Count);

            var requestTelemetry = traceItems[0].ToRequestTelemetry();
            var requestId = requestTelemetry.Id;
            var requestOperationId = requestTelemetry.Context.Operation.Id;
            Assert.False(string.IsNullOrEmpty(requestTelemetry.Id));
            Assert.False(string.IsNullOrEmpty(requestOperationId));

            foreach (var item in this.logItems)
            {
                var tracetelemetry = item.ToTraceTelemetry();
                Assert.Equal(requestId, tracetelemetry.Context.Operation.ParentId);
                Assert.Equal(requestOperationId, tracetelemetry.Context.Operation.Id);
            }
        }

        /// <summary>
        /// Ensure that context being propagated via Begin/End.
        /// </summary>
        [Fact(Timeout = 2000)]
        public async Task ContextPropagatesThroughBeginEnd()
        {
            await RunFromDedicatedThread(this.BeginEndAsync);
        }

        /// <summary>
        /// Starts <paramref name="body"/> on a dedicated thread that stays alive until the body completes.
        /// Continuations then resume on thread-pool threads, so they never run on the starting thread.
        /// </summary>
        private static Task RunFromDedicatedThread(Func<Task> body)
        {
            var completion = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
            var thread = new Thread(() =>
            {
                try
                {
                    body().GetAwaiter().GetResult();
                    completion.SetResult(true);
                }
                catch (Exception ex)
                {
                    completion.SetException(ex);
                }
            });
            thread.IsBackground = true;
            thread.Start();
            return completion.Task;
        }

        private async Task BeginEndAsync()
        {

            int id1 = Thread.CurrentThread.ManagedThreadId;
            int id2 = 0;

            // Start the request operation
            using (var op = this.telemetryClient.StartOperation<RequestTelemetry>("request"))
            {
                var activity = Activity.Current;

                this.telemetryClient.TrackTrace("trace1");

                // Simulate async continuation (Begin/End pattern).
                // LongRunning runs the callback on a dedicated new thread, so it cannot reuse the test thread.
                var task = Task.Delay(50).ContinueWith(
                    t =>
                    {
                        id2 = Thread.CurrentThread.ManagedThreadId;
                        this.telemetryClient.TrackTrace("trace2");

                        // Explicitly stop the operation (like End)
                        this.telemetryClient.StopOperation(op);
                    },
                    CancellationToken.None,
                    TaskContinuationOptions.LongRunning,
                    TaskScheduler.Default);

                // Wait for completion
                await task;

                // Assert propagation
                Assert.NotEqual(id1, id2);

                // Expect one request Activity and two log records
                Assert.Equal(1, traceItems.Count);
                Assert.Equal(2, logItems.Count);

                // Convert captured activity to RequestTelemetry for easier correlation check
                var requestTelemetry = traceItems[0].ToRequestTelemetry();
                var requestId = requestTelemetry.Id;
                var requestOperationId = requestTelemetry.Context.Operation.Id;

                Assert.False(string.IsNullOrEmpty(requestTelemetry.Id));
                Assert.False(string.IsNullOrEmpty(requestOperationId));

                // Verify log correlation
                foreach (var record in logItems)
                {
                    var traceTelemetry = record.ToTraceTelemetry();
                    Assert.Equal(requestId, traceTelemetry.Context.Operation.ParentId);
                    Assert.Equal(requestOperationId, traceTelemetry.Context.Operation.Id);
                }

                // Verify Activity correlation correctness
                Assert.Equal(activity.TraceId.ToHexString(), requestOperationId);
                Assert.Equal(activity.SpanId.ToHexString(), requestId);
            }
        }

        /// <summary>
        /// Awaitable that always resumes the awaiting method on a newly started thread.
        /// The async method builder still flows the ExecutionContext (and so Activity.Current) to it.
        /// </summary>
        private readonly struct ResumeOnNewThreadAwaitable : INotifyCompletion
        {
            public bool IsCompleted => false;

            public ResumeOnNewThreadAwaitable GetAwaiter() => this;

            public void OnCompleted(Action continuation)
            {
                new Thread(() => continuation()) { IsBackground = true }.Start();
            }

            public void GetResult()
            {
            }
        }
    }
}
