---
applyTo: "**/*.cs"
---

# .NET conventions

These rules come from the evidence in this repository. They replace the generic rules of the
framework, which do not apply here.

- **Analyzers fail the build.** The Release build sets `TreatWarningsAsErrors=true` and runs
  StyleCop, the .NET analyzers, and `PublicApiAnalyzers` (`.props/_AnalyzerSettings.props`,
  `.props/Product.props`). Build in Release before you give control back.
- **Use the existing style of the file.** `using` directives go inside the `namespace` block in the
  product code (for example `BASE/src/Microsoft.ApplicationInsights/TelemetryClient.cs`). Do not
  reformat lines that the task does not change.
- **Access modifiers.** Use the least-privilege access modifier possible. `internal` is normal in
  this repository. Use it for types that are not public API.
- **Public API.** For each new or changed public type or member, update
  `.publicApi/<Assembly>.dll/**/PublicAPI.Unshipped.txt`. Never edit `PublicAPI.Shipped.txt`
  (guardrail 13). A breaking change needs the approval of an approver (the Compat verifier checks this).
- **SDK self-diagnostics.** The product code logs its own diagnostics through `EventSource` classes,
  for example `CoreEventSource.Log` in `BASE/src/Microsoft.ApplicationInsights/Extensibility/Implementation/Tracing/`.
  Use the existing event source of the component. Do not add `ILogger` logging to the product's
  internal diagnostics.
- **Telemetry pipeline.** 3.x is built on OpenTelemetry and the Azure Monitor exporter. Map
  telemetry to OpenTelemetry concepts (activities, logs, metrics) as `docs/concepts.md` describes.
  Do not add a second export path.
- **Vendored code.** Never edit files under `NETCORE/src/Shared/Vendoring/` by hand (guardrail 5).
  They are synced from upstream (see the `README.md` in each vendored folder).
- **Packages.** Package versions are in `Directory.Packages.props` (central package management).
  Never add or change a version without the approval of the human.
- **Target frameworks.** Product code must build for each target of its project. Use `#if` blocks
  only where an API does not exist on a target (for example `net462` or `netstandard2.0`).
- **Tests.** Use xUnit, like the existing test projects. Put each test in the test project of the
  component. Never delete, skip, or weaken a test to make a gate pass (guardrail 16). The only
  exception is a test on the *Quarantined tests* list of `.github/skills/build-test-full/SKILL.md`.
- **Changelog.** Each change that a user can see adds one line to the `## Unreleased` section of
  `CHANGELOG.md`, with a link to the issue or PR. Mark breaking changes with **Breaking change:**.
