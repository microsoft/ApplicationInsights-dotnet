namespace Microsoft.ApplicationInsights.DataContracts
{
    using System;
    using System.Reflection;
    using Xunit;

    public class RequestTelemetryTest
    {
#if NET6_0_OR_GREATER
        [Fact]
        public void UrlIsNullableForReadingAndWriting()
        {
            var property = typeof(RequestTelemetry).GetProperty(nameof(RequestTelemetry.Url));
            var nullability = new NullabilityInfoContext().Create(property);

            Assert.Equal(NullabilityState.Nullable, nullability.ReadState);
            Assert.Equal(NullabilityState.Nullable, nullability.WriteState);
        }
#endif

        [Fact]
        public void UrlDefaultsToNull()
        {
            Assert.Null(new RequestTelemetry().Url);
        }

        [Fact]
        public void UrlCanBeSetAndCleared()
        {
            var telemetry = new RequestTelemetry();
            var url = new Uri("https://example.com/");

            telemetry.Url = url;
            Assert.Same(url, telemetry.Url);

            telemetry.Url = null;
            Assert.Null(telemetry.Url);
        }
    }
}
