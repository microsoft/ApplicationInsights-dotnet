param (
    [string]$TestResultsDirectory = $(throw "Path to TestResults directory containing *.trx files is required."),
    [string]$WorkingDirectory = $(throw "Path to write retry test runs is required."),
    [string]$Solution = $(throw "Path to the solution filter (.slnf) that the Test step ran is required."),
    [string]$Framework = $(throw "Target framework that the Test step ran is required."),
    [ValidateSet('success', 'failure')]
    [string]$TestStepOutcome = $(throw "Outcome of the Test step (success or failure) is required.")
)

# SUMMARY
# Checks the results of a `dotnet test` run (*.trx files) and retries each failed test once.
# The script fails when:
# - a test still fails after its retry, or the retry runs zero tests;
# - a failed theory row shares its testId with other rows in the first run or the retry (non-serializable data), so a retry can't be verified;
# - a test run was aborted, for example because the test host crashed;
# - the Test step failed, but no .trx file has a failed test result;
# - there are fewer .trx files than test projects that target the framework.
# A test that passes on retry is reported as a warning annotation and in the step summary.

$ErrorActionPreference = 'Stop'

$okOutcomes = @('Completed', 'Passed')
$failedOutcomes = @('Failed', 'Error', 'Timeout', 'Aborted')
# A run with one of these outcomes did not finish, so a retry can't make it pass, whatever its RunInfo text says.
$incompleteRunOutcomes = @('Aborted', 'Error', 'Timeout')
# VSTest writes this RunInfo error when the test host crashes or the run is aborted.
$abortPattern = 'test run was aborted|Test host process crashed'
$sharedTestIdReason = "the theory rows share one testId (non-serializable data), so a retry can't be verified; no retry credit"
$retryDirectory = Join-Path -Path $WorkingDirectory -ChildPath "RetryResults"
$runLabel = if ($env:RUNNER_OS) { "$Framework, $($env:RUNNER_OS)" } else { $Framework }

$problems = [System.Collections.Generic.List[string]]::new()
$warnings = [System.Collections.Generic.List[string]]::new()
$passedOnRetry = [System.Collections.Generic.List[object]]::new()
$failedAfterRetry = [System.Collections.Generic.List[object]]::new()

Write-Host "inputs:"
Write-Host "-TestResultsDirectory: $TestResultsDirectory"
Write-Host "-WorkingDirectory: $WorkingDirectory"
Write-Host "-Solution: $Solution"
Write-Host "-Framework: $Framework"
Write-Host "-TestStepOutcome: $TestStepOutcome"
Write-Host ""

function Get-Nodes($Value) {
    $Value | Where-Object { $null -ne $_ }
}

function ConvertTo-AnnotationData([string]$Text) {
    $Text -replace '%', '%25' -replace "`r", '%0D' -replace "`n", '%0A'
}

function ConvertTo-AnnotationProperty([string]$Text) {
    (ConvertTo-AnnotationData $Text) -replace ':', '%3A' -replace ',', '%2C'
}

function Write-Annotation([string]$Level, [string]$Title, [string]$Message) {
    Write-Host "::$Level title=$(ConvertTo-AnnotationProperty $Title)::$(ConvertTo-AnnotationData $Message)"
}

function ConvertTo-SingleLine([string]$Text) {
    $Text -replace '\r\n|\r|\n', ' '
}

function ConvertTo-MarkdownText([string]$Text) {
    [System.Net.WebUtility]::HtmlEncode((ConvertTo-SingleLine $Text)) -replace '\|', '&#124;'
}

function Get-AbortMessages($TestRun) {
    Get-Nodes $TestRun.ResultSummary.RunInfos.RunInfo |
        Where-Object { $_.outcome -eq 'Error' -and $_.Text -match $abortPattern } |
        ForEach-Object { ($_.Text -split "`r?`n")[0].Trim() }
}

# Returns the test projects in the solution filter, with the frameworks that each one targets.
function Get-TestProjects {
    $solutionFilter = Get-Content -Path $Solution -Raw | ConvertFrom-Json
    $solutionFilterDirectory = Split-Path -Parent (Resolve-Path -Path $Solution).Path
    $solutionDirectory = Split-Path -Parent (Join-Path $solutionFilterDirectory $solutionFilter.solution.path)
    $separator = [string][System.IO.Path]::DirectorySeparatorChar

    foreach ($relativePath in $solutionFilter.solution.projects) {
        $projectPath = Join-Path $solutionDirectory ($relativePath -replace '[\\/]', $separator)
        $json = dotnet msbuild $projectPath -getProperty:IsTestProject -getProperty:TargetFramework -getProperty:TargetFrameworks -getProperty:AssemblyName -getItem:PackageReference -p:Configuration=Release
        if ($LASTEXITCODE -ne 0) {
            throw "Could not evaluate project '$projectPath': $($json -join ' ')"
        }

        $evaluation = ($json -join "`n") | ConvertFrom-Json
        $properties = $evaluation.Properties
        # IsTestProject comes from the Microsoft.NET.Test.Sdk package, which is not imported in the outer build of a multi-targeted project.
        $hasTestSdk = @(Get-Nodes $evaluation.Items.PackageReference | Where-Object { $_.Identity -eq 'Microsoft.NET.Test.Sdk' }).Count -gt 0
        $isTestProject = ($properties.IsTestProject -eq 'true') -or ($hasTestSdk -and $properties.IsTestProject -ne 'false')
        if (-not $isTestProject) {
            continue
        }

        $frameworks = if ($properties.TargetFrameworks) { $properties.TargetFrameworks } else { $properties.TargetFramework }
        [pscustomobject]@{
            AssemblyName = $properties.AssemblyName
            Frameworks = @($frameworks -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        }
    }
}


# READ THE TEST RUN RESULTS
$trxFiles = @()
if (Test-Path -Path $TestResultsDirectory) {
    $trxFiles = @(Get-ChildItem -Path $TestResultsDirectory -Filter *.trx -Recurse -File)
}
else {
    Write-Host "Test Results Directory does not exist."
}

$retries = [ordered]@{}
$assembliesWithResults = @()
$trxFilesWithoutTests = 0
$totalFailed = 0

foreach ($trx in $trxFiles) {
    try {
        [xml]$testRunXml = Get-Content -Path $trx.FullName -Raw
    }
    catch {
        $problems.Add("Could not read '$($trx.Name)': $($_.Exception.Message)")
        continue
    }

    $testRun = $testRunXml.TestRun
    $outcome = $testRun.ResultSummary.outcome
    $definitions = @{}
    foreach ($unitTest in @(Get-Nodes $testRun.TestDefinitions.UnitTest)) {
        $definitions[$unitTest.id] = $unitTest
    }

    $assemblies = @($definitions.Values | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.storage) } | Sort-Object -Unique)
    $assembliesWithResults += $assemblies
    if ($assemblies.Count -eq 0) {
        $trxFilesWithoutTests++
    }

    $testIdCounts = @{}
    foreach ($result in @(Get-Nodes $testRun.Results.UnitTestResult)) {
        $testIdCounts[$result.testId]++
    }

    $failedResults = @(Get-Nodes $testRun.Results.UnitTestResult | Where-Object { $failedOutcomes -contains $_.outcome })
    $totalFailed += $failedResults.Count
    $abortMessages = @(Get-AbortMessages $testRun)
    $runName = "'$($trx.Name)' ($(if ($assemblies.Count -gt 0) { $assemblies -join ', ' } else { 'no tests' }))"

    Write-Host "TestRun $runName Outcome: '$outcome' Executed: '$($testRun.ResultSummary.Counters.executed)' Failed: '$($failedResults.Count)'"

    if ($abortMessages.Count -gt 0) {
        $problems.Add("The test run $runName was aborted: $($abortMessages -join ' ')")
    }
    elseif ($incompleteRunOutcomes -contains $outcome) {
        $problems.Add("The test run $runName has outcome '$outcome', so it did not finish. A retry can't replace an incomplete run.")
    }
    elseif ($okOutcomes -notcontains $outcome -and $failedResults.Count -eq 0) {
        $problems.Add("The test run $runName has outcome '$outcome' but no failed test result. The test host may have crashed.")
    }

    foreach ($result in $failedResults) {
        $definition = $definitions[$result.testId]
        if ($null -eq $definition) {
            $problems.Add("No test definition found for the failed test '$($result.testName)' in '$($trx.Name)'.")
            continue
        }

        $method = $definition.TestMethod
        # Remove theory arguments, if the adapter wrote the display name.
        $methodName = ($method.name -split '\(', 2)[0].Trim()
        $fullyQualifiedName = if ($methodName.StartsWith("$($method.className).")) { $methodName } else { "$($method.className).$methodName" }

        # One retry per test method. A retry of a theory runs all of its data rows.
        $key = "$($method.codeBase)|$fullyQualifiedName"
        if (-not $retries.Contains($key)) {
            $retries[$key] = [pscustomobject]@{
                CodeBase = $method.codeBase
                FullyQualifiedName = $fullyQualifiedName
                FailedResults = [System.Collections.Generic.List[object]]::new()
            }
        }

        $retries[$key].FailedResults.Add([pscustomobject]@{ TestId = $result.testId; TestName = $result.testName; SharedTestId = $testIdCounts[$result.testId] -gt 1 })
    }
}


# CHECK THAT EACH TEST PROJECT WROTE A .TRX FILE
$expectedProjects = @()
try {
    $testProjects = @(Get-TestProjects)
    if ($testProjects.Count -eq 0) {
        $problems.Add("No test projects found in '$Solution'.")
    }

    $expectedProjects = @($testProjects | Where-Object { $_.Frameworks -contains $Framework })
}
catch {
    $problems.Add("Could not find the test projects in '$Solution': $($_.Exception.Message)")
}

Write-Host ""
Write-Host "Test projects that target ${Framework}: $(if ($expectedProjects.Count -gt 0) { $expectedProjects.AssemblyName -join ', ' } else { 'none' })"
Write-Host "TRX files found: $($trxFiles.Count)"

# A .trx file that has no tests (for example, after a crash) does not show which project wrote it, so compare the counts.
$projectsWithoutResults = @($expectedProjects | Where-Object { $assembliesWithResults -notcontains $_.AssemblyName } | ForEach-Object { $_.AssemblyName })
if ($trxFiles.Count -lt $expectedProjects.Count) {
    $problems.Add("Found $($trxFiles.Count) .trx file(s), but $($expectedProjects.Count) test project(s) target $Framework. Test projects with no test results: $($projectsWithoutResults -join ', ').")
}
elseif ($projectsWithoutResults.Count -gt 0) {
    $warnings.Add("These test projects ran no tests on ${Framework}: $($projectsWithoutResults -join ', '). Found $trxFilesWithoutTests .trx file(s) with no tests.")
}

if ($TestStepOutcome -eq 'failure' -and $totalFailed -eq 0 -and $problems.Count -eq 0) {
    $problems.Add("The Test step failed, but no .trx file has a failed test result. Read the Test step log for a crash or a build problem.")
}


# RETRY EACH FAILED TEST ONCE
if ($retries.Count -gt 0) {
    New-Item -Path $retryDirectory -ItemType Directory -Force | Out-Null
}

$index = 0
foreach ($retry in $retries.Values) {
    $index++
    # xUnit gives all rows of a theory with non-serializable data one shared testId, so a retry can't show that the failed row passed.
    # A testId is shared if more than one result has it in the first run (no retry) or in the retry (no retry credit).
    if ($retry.FailedResults.SharedTestId -contains $true) {
        $reason = $sharedTestIdReason
        $retry | Add-Member -NotePropertyName Reason -NotePropertyValue $reason
        Write-Host ""
        Write-Host "No retry: $($retry.FullyQualifiedName): $reason"
        $failedAfterRetry.Add($retry)
        Write-Annotation 'error' 'Test failed after retry' "$($retry.FullyQualifiedName) ($runLabel): $reason."
        continue
    }

    $safeName = $retry.FullyQualifiedName -replace '[^\w.+-]', '_'
    if ($safeName.Length -gt 120) {
        $safeName = $safeName.Substring(0, 120)
    }

    $logFileName = '{0:D3}_{1}.trx' -f $index, $safeName
    $logPath = Join-Path $retryDirectory $logFileName
    $filter = 'FullyQualifiedName=' + ($retry.FullyQualifiedName -replace '([\\()&|=!~])', '\$1')

    Write-Host ""
    Write-Host "::group::Retry $($retry.FullyQualifiedName)"
    dotnet test $retry.CodeBase --filter $filter --logger "trx;LogFileName=$logFileName" --results-directory $retryDirectory --blame-crash --blame-crash-dump-type mini | Out-Host
    $exitCode = $LASTEXITCODE
    Write-Host "::endgroup::"

    $reason = $null
    if (-not (Test-Path -Path $logPath)) {
        $reason = "the retry wrote no .trx file"
    }
    else {
        [xml]$retryXml = Get-Content -Path $logPath -Raw
        $retrySummary = $retryXml.TestRun.ResultSummary
        $executed = [int]$retrySummary.Counters.executed
        $failed = [int]$retrySummary.Counters.failed
        $retryResults = @(Get-Nodes $retryXml.TestRun.Results.UnitTestResult)
        # Each failed case of the first run must run again and pass. A theory row can be missing on retry, for example when its data changes.
        # Match by testId, because display names are not unique (xUnit truncates long arguments) and can change between runs.
        $retryTestIds = @($retryResults | ForEach-Object { $_.testId })
        $failedTestIds = @($retry.FailedResults | ForEach-Object { $_.TestId })
        $missingCases = @($retry.FailedResults | Where-Object { $retryTestIds -notcontains $_.TestId } | ForEach-Object { $_.TestName } | Select-Object -Unique)
        $notPassedResults = @($retryResults | Where-Object { $failedTestIds -contains $_.testId -and $_.outcome -ne 'Passed' })
        $retryTestIdCounts = @{}
        foreach ($result in $retryResults) {
            $retryTestIdCounts[$result.testId]++
        }

        $retrySharedTestIds = @($failedTestIds | Where-Object { $retryTestIdCounts[$_] -gt 1 })

        if (@(Get-AbortMessages $retryXml.TestRun).Count -gt 0) {
            $reason = "the retry run was aborted"
        }
        elseif ($executed -eq 0) {
            $reason = "the retry ran zero tests"
        }
        elseif ($failed -gt 0 -or $okOutcomes -notcontains $retrySummary.outcome -or $exitCode -ne 0) {
            $reason = "the test failed again ($failed of $executed failed, outcome '$($retrySummary.outcome)', exit code $exitCode)"
        }
        elseif ($notPassedResults.Count -gt 0) {
            $reason = "the test failed again (the case '$(ConvertTo-SingleLine $notPassedResults[0].testName)' has outcome '$($notPassedResults[0].outcome)')"
        }
        elseif ($retrySharedTestIds.Count -gt 0) {
            $reason = $sharedTestIdReason
        }
        elseif ($missingCases.Count -gt 0) {
            $reason = "the failed case '$(($missingCases | ForEach-Object { ConvertTo-SingleLine $_ }) -join "', '")' did not run on retry"
        }
    }

    $retry | Add-Member -NotePropertyName Reason -NotePropertyValue $reason
    if ($null -eq $reason) {
        Write-Host "Retry passed: $($retry.FullyQualifiedName)"
        $passedOnRetry.Add($retry)
        Write-Annotation 'warning' 'Test passed on retry' "$($retry.FullyQualifiedName) ($runLabel) failed, then passed on retry. It may be flaky."
    }
    else {
        Write-Host "Retry failed: $($retry.FullyQualifiedName): $reason"
        $failedAfterRetry.Add($retry)
        Write-Annotation 'error' 'Test failed after retry' "$($retry.FullyQualifiedName) ($runLabel): $reason."
    }
}

foreach ($problem in $problems) {
    Write-Annotation 'error' 'Test results check failed' "$problem ($runLabel)"
}

foreach ($warning in $warnings) {
    Write-Annotation 'warning' 'Test results check' "$warning ($runLabel)"
}


# WRITE THE STEP SUMMARY
$summary = [System.Collections.Generic.List[string]]::new()
$summary.Add("### Test results: $runLabel")
$summary.Add("")
$summary.Add("Test projects: $($expectedProjects.Count). TRX files: $($trxFiles.Count). Failed results in the first run: $totalFailed. Retried tests: $($retries.Count), passed on retry: $($passedOnRetry.Count), failed after retry: $($failedAfterRetry.Count).")

if ($expectedProjects.Count -eq 0 -and $trxFiles.Count -eq 0) {
    $summary.Add("")
    $summary.Add("No test project targets $Framework, so no tests ran.")
}

if ($passedOnRetry.Count -gt 0) {
    $summary.Add("")
    $summary.Add("#### :warning: Tests that failed, then passed on retry")
    $summary.Add("")
    $summary.Add("| Test | Framework | Failed results in the first run |")
    $summary.Add("|---|---|---|")
    foreach ($retry in $passedOnRetry) {
        $summary.Add("| $(ConvertTo-MarkdownText $retry.FullyQualifiedName) | $(ConvertTo-MarkdownText $runLabel) | $(($retry.FailedResults | ForEach-Object { ConvertTo-MarkdownText $_.TestName }) -join '<br>') |")
    }
}

if ($failedAfterRetry.Count -gt 0) {
    $summary.Add("")
    $summary.Add("#### :x: Tests that failed after retry")
    $summary.Add("")
    $summary.Add("| Test | Framework | Reason |")
    $summary.Add("|---|---|---|")
    foreach ($retry in $failedAfterRetry) {
        $summary.Add("| $(ConvertTo-MarkdownText $retry.FullyQualifiedName) | $(ConvertTo-MarkdownText $runLabel) | $(ConvertTo-MarkdownText $retry.Reason) |")
    }
}

if ($problems.Count -gt 0) {
    $summary.Add("")
    $summary.Add("#### :x: Test run problems")
    $summary.Add("")
    foreach ($problem in $problems) {
        $summary.Add("- $(ConvertTo-MarkdownText $problem)")
    }
}

if ($warnings.Count -gt 0) {
    $summary.Add("")
    $summary.Add("#### :warning: Warnings")
    $summary.Add("")
    foreach ($warning in $warnings) {
        $summary.Add("- $(ConvertTo-MarkdownText $warning)")
    }
}

Write-Host ""
Write-Host "========== ========== ========== =========="
$summary | ForEach-Object { Write-Host $_ }
Write-Host "========== ========== ========== =========="

if ($env:GITHUB_STEP_SUMMARY) {
    Add-Content -Path $env:GITHUB_STEP_SUMMARY -Value $summary -Encoding utf8
}

if ($problems.Count -gt 0 -or $failedAfterRetry.Count -gt 0) {
    Write-Host "Test results check failed."
    exit 1
}

Write-Host "Test results check passed."
exit 0
