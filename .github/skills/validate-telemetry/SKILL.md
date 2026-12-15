---
name: validate-telemetry
description: "Validates the telemetry of the Application Insights SDK end to end, with a mechanical pass/fail. Builds a pinned sample app (console, aspnetcore, or workerservice) against the SDK of this branch, runs it against a local mock ingestion endpoint, and checks each captured envelope field against contracts. Use to verify a telemetry change, to reproduce a telemetry bug, or as a nightly gate."
---

# validate-telemetry

This skill validates the telemetry that the SDK sends, from the public API to the ingestion envelope.
The AI builds and explores. **Only `check.ps1` decides pass or fail.**

## When to use it

- Before or after a change to telemetry behavior (`BASE/`, `NETCORE/`, `WEB/`, exporter or
  OpenTelemetry version updates).
- To reproduce a report about a missing or wrong telemetry field, before a fix and after it.
- As a nightly or pre-release gate (see `docs/agents/notes/validation-skills-ci.md`).

Do not use it to measure performance, and do not use it as a replacement for unit tests.

## Requirements

- Windows or Linux with PowerShell 7.2 or later (`pwsh`) and the .NET 11 SDK. `net462` needs Windows.
- The runtimes for the frameworks that you run (8, 10, 11).
- A NuGet source. If the machine cannot reach nuget.org, set `-NuGetSource <feed>` or the
  `VALIDATE_TELEMETRY_NUGET_SOURCE` environment variable. On the agent machines of this repository,
  use the internal mirror in `docs/design.md`, section *Package source*.
- No Azure resource and no network access outside `localhost`. The connection string points to the
  mock. Live Metrics and Statsbeat are off.

## Contents

| Path | Purpose |
|---|---|
| `run.ps1` | Runs one scenario on one framework: all the steps below. Exit 0 pass, 1 fail, 2 no verdict. |
| `check.ps1` | The only judge. Reads the envelopes, the manifest, and the contracts. Prints a field-by-field table. Exit 0 pass, 1 fail. |
| `mock-ingestion/mock-ingestion.ps1` | Local ingestion endpoint. Decompresses the exporter batches and writes all envelopes to one JSON file. |
| `contracts/common.yml` | Rules for every item: context tags (operation id, parent id, operation name, cloud role and instance, sdkVersion). |
| `contracts/<Type>.yml` | Rules per envelope type: `Request`, `RemoteDependency` (2.x dependency), `Message` (2.x trace), `Exception`, `Event`. |
| `templates/<scenario>/` | A pinned sample app and its manifest `scenario.yml`. |
| `lib/yaml.ps1` | The YAML subset loader that `run.ps1` and `check.ps1` use. No module is necessary. |

Scenarios:

| Scenario | Package | Frameworks |
|---|---|---|
| `console` | `Microsoft.ApplicationInsights` with `TelemetryConfiguration.CreateDefault()` | net8.0, net10.0, net11.0, net462 |
| `aspnetcore` | `Microsoft.ApplicationInsights.AspNetCore` | net8.0, net10.0, net11.0 |
| `workerservice` | `Microsoft.ApplicationInsights.WorkerService` | net8.0, net10.0, net11.0 |

## Steps

Run one framework at a time. The builds share the output folders of the repository.

```powershell
pwsh -File .github/skills/validate-telemetry/run.ps1 -Scenario console -Framework net8.0
```

`run.ps1` does these steps:

1. **Create.** Copies `templates/<scenario>` to a run folder in the temp folder
   (`validate-telemetry/<scenario>-<framework>-<time>`). The run folder is outside the repository, so
   the repository `Directory.Build.props` and `Directory.Packages.props` do not apply.
2. **Exercise.**
   - Checks that the copy differs from the template only inside `VARIATION` blocks. If not: exit 2.
   - Restores and builds the app for `-Framework`. With `-SdkSource repo` (the default) the app has
     a `ProjectReference` to the SDK source of this branch. With `-SdkSource package -SdkVersion <v>`
     it uses the released package of exactly that version.
   - Starts `mock-ingestion`, then starts the app with a new instrumentation key and a connection
     string that points to the mock.
   - For `mode: http`, sends the `exercise` requests of `scenario.yml`, then posts to `shutdownPath`.
3. **Collect.** Waits for the app to exit (the app flushes on exit), then stops the mock. The
   envelopes are in `<run>/envelopes.json`. The HTTP log of the mock is in
   `<run>/envelopes.json.requests.jsonl`.
4. **Validate.** Runs `check.ps1` with the `scenario.yml` of the skill, not the copy in the run
   folder. Only the envelopes with the instrumentation key of this run count.
5. **Report.** Writes `<run>/check.txt` (the table) and `<run>/report.json` (all rows).
6. **Clean up.** Deletes the run folder after a pass. Keeps it after a fail or with `-Keep`.

Useful options: `-Keep`, `-SdkSource package -SdkVersion 3.2.0`, `-NuGetSource <feed>`,
`-RunRoot <folder>`.

> ❗ **Important**
> Exit 2 means "no verdict" (a build failure, an app crash, a timeout, or a template change outside a
> VARIATION block). It is not a pass. Fix the cause and run again. Do not report exit 2 as a product
> bug before you read `build.log`, `app.out.log`, and `app.err.log` in the run folder.

## Variation points

The templates have marked blocks:

```csharp
// VARIATION BEGIN inside-operation
// VARIATION END inside-operation
```

The AI can add code only between these markers, for example to add telemetry that explores a bug, or
to plant a deliberate mismatch. To fill in a variation point:

```powershell
pwsh -File run.ps1 -Scenario console -Framework net8.0 -Stage create   # prints the run folder
# Edit only the VARIATION blocks in <run>/app.
pwsh -File run.ps1 -RunDir <run> -Stage exercise
```

Items that a variation adds do not change the expectations. They can fail a `forbidUnmatched` check.

## Rules for the AI

1. The AI builds, runs, and explores. Only the exit code of `check.ps1` (or `run.ps1`) is the verdict.
   Do not decide pass or fail from the table, from the app output, or from your own reading of the
   envelopes.
2. Change templates only inside VARIATION blocks. `run.ps1` enforces this.
3. Never loosen a contract or a manifest to make a run pass. When a rule fails because of a product
   bug, leave it failing. Record the evidence and the related issue in the work record.
4. Change a contract only when the expected behavior changes, and give the reason in the commit.
5. Do not point the connection string at a real Application Insights resource. The real-resource
   mode is in `docs/agents/notes/validation-skills-ci.md`, and it needs an approver.

## Read a failure

The table has one row per rule per item:

```
RES  EXPECTATION        ITEM                             FIELD                    RULE     EXPECTED   ACTUAL
FAIL sql-dependency     #2 RemoteDependency 'GetOrders'  tags/ai.operation.name   present  present    tags/ai.operation.name=<absent>
```

- `EXPECTATION` is the `id` in `scenario.yml`. `-` is a scenario-level row (`forbidUnmatched`).
- `ITEM` is the position of the envelope in `envelopes.json`, its type, and its name.
- A `count` or `minCount` row with a wrong number means that an item is missing or extra. Look for the
  item in `envelopes.json` with a looser filter, then look at `app.out.log`.
- `Source` (in `report.json` and in the "Failed rows" list) tells which file has the rule: `common`,
  `contract:<Type>`, or `manifest`.

Then classify the failure:

| Cause | Action |
|---|---|
| Product bug | Leave the rule failing. Record the envelope evidence, the framework, and a suspected issue. |
| Wrong expectation (the template or the documented behavior changed) | Change the manifest or contract with the reason. Get an approver review. |
| Environment (restore, port, runtime missing) | Exit is 2, not 1. Fix the environment. |

## Add a scenario

1. Create `templates/<name>/` with a project, a `Program.cs`, and a `scenario.yml`.
   - Pin every package version with `[x.y.z]`. Support `AiSdkSource` `repo` and `package` as in the
     other templates.
   - Read `APPLICATIONINSIGHTS_CONNECTION_STRING` and `VALIDATE_ECHO_URL` from the environment. Send
     outgoing HTTP calls to `VALIDATE_ECHO_URL` (the mock answers them), never to the internet.
   - Turn off Live Metrics and set the sampling ratio to 1.0.
   - Exit by itself (`mode: exit`), or stop on a POST to `shutdownPath` (`mode: http`).
   - Put `VARIATION BEGIN <name>` and `VARIATION END <name>` blocks where exploration is useful.
2. In `scenario.yml`, list each expected item with `id`, `type`, `count` or `minCount`, `where`
   (rules that select the items), `fields` (extra rules), and `parent` (the expectation id of the
   parent item). Add the types that must have no other items to `forbidUnmatched`.
3. If the scenario sends a new envelope type, add `contracts/<Type>.yml`.
4. Run each framework of the scenario. Then plant one mismatch in a VARIATION block and show that the
   run exits 1.

Rule syntax (`contracts/*.yml`, `fields`, and `where`):

| Rule | Meaning |
|---|---|
| `present` | The path exists and is not null or empty. `anyOf: [a, b]` passes when one path is present. |
| `absent` | The path does not exist or is null. |
| `equals` | The scalar is equal to `value` (ordinal). Numbers and booleans compare as JSON text. |
| `pattern` | The scalar matches the .NET regular expression `value`. |
| `parent` | The "parent of" rule. `tags/ai.operation.parentId` is the `data/baseData/id` of another item in the same operation. In a contract, `of: [Types]`. In a manifest, `parent: <expectation id>`. |

`optional: true` skips a rule when the path is absent. Paths use `/`, for example
`tags/ai.operation.id` or `data/baseData/exceptions/0/typeName`. The YAML loader supports block maps
and lists, one-line `[a, b]` and `{k: v}`, quoted scalars, and `#` comments. It stops with an error on
anything else.

## Known gaps

- Metric telemetry is not checked yet. 3.x keeps `MetricTelemetry`, `TrackMetric`, and `GetMetric`,
  but no scenario calls them and there is no `contracts/Metric.yml`. This is the next gap to close.
- Custom measurements on an item are not checked. In 3.x, `RequestTelemetry`, `DependencyTelemetry`,
  `EventTelemetry`, and `ExceptionTelemetry` have no `Metrics` dictionary, and `TrackEvent` and
  `TrackException` have no `metrics` parameter (`BreakingChanges.md`). Numeric values go through
  metric telemetry instead.
- Availability and page view envelopes have no contract yet.
- Classic ASP.NET (`WEB/`) and NLog have no scenario yet.
