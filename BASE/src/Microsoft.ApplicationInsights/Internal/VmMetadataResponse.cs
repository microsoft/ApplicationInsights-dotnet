// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.

namespace Microsoft.ApplicationInsights.Internal
{
    // This class needs to be internal rather than private so that it can be used by the System.Text.Json source generator
    internal class VmMetadataResponse
    {
        public string OsType { get; set; }

        public string SubscriptionId { get; set; }

        public string VmId { get; set; }
    }
}
