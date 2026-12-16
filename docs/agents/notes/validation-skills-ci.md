# Running the validate-telemetry skill in CI

This note explains how an automated job would run the
[validate-telemetry skill](../../../.github/skills/validate-telemetry/SKILL.md) and use its exit code
as a gate. It also describes a future mode that validates against a real Application Insights
resource. It is a design note only. No pipeline or workflow file exists for it yet, and adding one
needs an approver, because `.github/workflows/**` and `.pipelines/**` are outside the agent path
scope.

## What the gate checks

`run.ps1` runs one scenario on one framework and returns:

| Exit code | Meaning | Gate result |
|---|---|---|
| 0 | `check.ps1` passed every rule. | Pass |
| 1 | At least one rule failed. The table in `check.txt` names each failed field. | Fail |
| 2 | No verdict: restore or build failure, app crash or timeout, mock failure, or a template change outside a variation block. | Fail (infrastructure) |

The verdict comes only from `check.ps1`. A model can start the job, read the failure, and write a
summary, but it never decides pass or fail.

The matrix today:

| Scenario | Frameworks |
|---|---|
| console | net8.0, net10.0, net11.0, net462 (Windows only) |
| aspnetcore | net8.0, net10.0, net11.0 |
| workerservice | net8.0, net10.0, net11.0 |

Run the frameworks of one scenario one at a time, because the `repo` SDK source builds the SDK
projects into the shared output folders of the repository. Different scenarios can run in parallel on
different agents.

## Known failures and the gate

On the day this skill was written, every scenario fails on real product gaps (see the work record
`work/0000-telemetry-validation-skills.md`). A gate that is always red is not useful, and the rules
say that contracts must not be loosened. Two options keep the gate useful:

1. **Gate on new failures (recommended first).** Keep a baseline file of the failed rows per
   scenario and framework (`report.json` has them). The job fails when a row fails that is not in
   the baseline, or when `run.ps1` exits 2. The job reports rows that start to pass, so that a human
   can remove them from the baseline after a fix.
2. **Gate on exit 0.** Use this after the product bugs are fixed.

The baseline file and its comparison script are not part of the skill yet. Both are small: compare
the `Expectation`, `Field`, and `Rule` of each failed row in `report.json`.

## Option A: nightly GitHub agentic workflow

A scheduled workflow (for example 02:00 UTC) on a Windows runner:

1. Check out the default branch.
2. Install the .NET 11 SDK and the 8 and 10 runtimes (`actions/setup-dotnet`), and PowerShell 7
   (preinstalled on hosted runners).
3. For each matrix cell, run:

   ```powershell
   pwsh -File .github/skills/validate-telemetry/run.ps1 -Scenario $env:SCENARIO -Framework $env:TFM -RunRoot $env:RUNNER_TEMP/vt
   ```

   The hosted runner can reach nuget.org, so `-NuGetSource` is not necessary.
4. Upload the run folders as artifacts on failure (`envelopes.json`, `check.txt`, `report.json`,
   `build.log`, `app.*.log`).
5. Gate: the job status is the exit code of `run.ps1` (or of the baseline comparison).

An agentic step (Copilot coding agent or Copilot CLI in the workflow) is optional and runs **after**
the gate. It reads `check.txt` and the logs, classifies each failed row with the table in the
*Read a failure* section of the skill, and writes a summary. In shadow mode it writes the summary to
the job log only. It does not open issues or comment, the same as the triage agent rules
(guardrail 17 in `.github/copilot-instructions.md`).

Permissions: `contents: read` only. The mock mode needs no secret.

## Option B: Azure DevOps step that runs Copilot CLI

In the internal pipeline, add a stage after the build:

1. `UseDotNet@2` for the SDK and runtimes. Use the internal feed as `-NuGetSource`.
2. A `pwsh` task runs the skill directly, exactly as in option A, and sets the stage result from the
   exit code. This step is the gate.
3. Optional: a second `pwsh` task runs Copilot CLI in non-interactive mode with a prompt like
   "Use the validate-telemetry skill. Read the run folders in $(Agent.TempDirectory)/vt and summarize
   each failed row with its probable cause." The task publishes the summary as a pipeline artifact.
   It has `continueOnError: true`, so that it can never change the verdict.

The Copilot CLI token comes from a secret variable that a library variable group scopes to this
stage. The CLI step has no write access to the repository.

## Future: real-resource mode

The mock proves what the SDK sends. It does not prove what ingestion stores or what a customer sees
in the portal (for example the problem id that ingestion computes, or the effect of the
`ai.operation.name` tag on the Performance view). A real-resource mode adds that layer. It needs an
approver decision before anyone builds it.

Design:

- **Dedicated subscription.** A test subscription only for this job, with a budget alert. One
  resource group per run, named `vt-<run id>`.
- **Identity.** No secret in the repository and no connection string in a variable.
  - GitHub: OIDC federated credential (`azure/login` with `id-token: write`) to an app registration
    that has Contributor on the test subscription only.
  - Azure DevOps: a workload identity federation service connection, or a managed identity of a
    self-hosted agent.
  - The app uses Entra ID authentication to ingest (`TelemetryConfiguration.SetAzureTokenCredential`
    or `ApplicationInsightsServiceOptions.Credential`), with local authentication off on the
    resource.
- **Create.** The job creates a Log Analytics workspace and a workspace-based Application Insights
  resource with tags `purpose=validate-telemetry`, `run=<id>`, and `expires=<UTC time + 1 day>`.
- **Exercise.** `run.ps1` gets a new option that sets the real connection string instead of the
  mock one. The templates do not change.
- **Collect.** After the app exits, the job polls with KQL until the expected count arrives or a
  timeout (ingestion latency is usually 1 to 5 minutes). Example:

  ```kusto
  union requests, dependencies, traces, exceptions, customEvents
  | where timestamp > ago(30m) and cloud_RoleInstance == "<instance of this run>"
  | project itemType, timestamp, name, id, operation_Id, operation_ParentId, operation_Name,
            cloud_RoleName, cloud_RoleInstance, sdkVersion, customDimensions, resultCode, success,
            duration, target, type, data, url, message, severityLevel, problemId, outerType, outerMessage
  ```

- **Validate.** A second contract set maps the rules to the KQL columns (for example
  `tags/ai.operation.name` becomes `operation_Name`). `check.ps1` reads the query result as JSON
  through an adapter that converts each row to the envelope shape. The pass/fail logic stays the same.
- **Clean up.** The job deletes the resource group in an `always()` step. A separate daily job
  deletes each resource group that has a `purpose=validate-telemetry` tag and an `expires` tag in the
  past, so that a failed cleanup does not leave cost behind.

Risks: ingestion latency makes the job slower and can cause flaky counts, so the KQL poll needs a
timeout that gives exit 2 (no verdict), not exit 1. Sampling in ingestion must be off on the test
resource.
