param ([string]$TestResultsDirectory = $(throw "Path to TestResults directory containing *.trx files is required."), [string]$WorkingDirectory = $(throw "Path to write retry test runs is required."))

# SUMMARY
# The `dotnet test cli` will not automaticalyl retry failed tests.
# This script will inspect a dotnet test result file (*.trx).
# Any failed tests will be retried upto a max value.
# A retry succeeds only when the runner exits successfully and all selected tests pass.

Write-Host "inputs:"
Write-Host "-TestResultsDirectory: $TestResultsDirectory"
Write-Host "-WorkingDirectory: $WorkingDirectory"
Write-Host ""

if (-not (Test-Path $TestResultsDirectory)) {
    Write-Error -Message "Test Results Directory does not exist." -ErrorAction Stop
}


[int]$maxRetries = 5;
[int]$secondsBetweenRetries = 5;

$logDirectoryRetries = Join-Path -Path $WorkingDirectory -ChildPath "RetryResults";

Write-Debug "vars:"
Write-Debug "-max retries: $maxRetries"
Write-Debug "-seconds between Retries: $secondsBetweenRetries"
Write-Debug "-retry results directory: $logDirectoryRetries"
Write-Debug ""

$trxFiles = @(Get-ChildItem -Path $TestResultsDirectory\*.trx -Recurse -Force -ErrorAction Stop)
if ($trxFiles.Count -eq 0) {
    Write-Error -Message "No TRX files found; the failed test run cannot be verified." -ErrorAction Stop
}
Write-Host "TRX files found: "
foreach($trx in $trxFiles)
{
    Write-Host "- $trx"
}
Write-Host ""


[bool]$scriptResult = $true;
$RetrySummary = @();
$FailedAfterRetrySummary = @();

foreach($trx in $trxFiles)
{
    # INSPECT TEST RUN RESULTS
    [xml]$testRunXml = Get-Content -Path $trx -ErrorAction Stop
    Write-Host ""
    Write-Host "Parsing TestRun '$trx' Outcome: '$($testRunXml.TestRun.ResultSummary.outcome)' Failed Count: '$($testRunXml.TestRun.ResultSummary.Counters.failed)'";

    $summary = $testRunXml.TestRun.ResultSummary;
    if ($summary.outcome -notin @("Completed", "Failed") -or
        $null -eq $summary.Counters -or
        [int]$summary.Counters.executed -eq 0 -or
        [int]$summary.Counters.error -gt 0 -or
        [int]$summary.Counters.timeout -gt 0 -or
        [int]$summary.Counters.aborted -gt 0 -or
        [int]$summary.Counters.notRunnable -gt 0)
    {
        Write-Error -Message "Test run '$trx' did not complete normally; retries cannot clear runner errors." -ErrorAction Stop
    }

    # IF TEST RUN RESULTS FAILED, START RETRY
    if ($summary.outcome -eq "Failed" -or [int]$summary.Counters.failed -gt 0)
    {
        Write-Debug "Detected TestRun failed, will retry tests $maxRetries times.";

        # CREATE DIRECTORY FOR RETRY OUTPUTS
        if (-not (Test-Path $logDirectoryRetries)) {
            New-Item -Path $logDirectoryRetries -ItemType directory -ErrorAction Stop | Out-Null
        }

        $results = $testRunXml.TestRun.Results.UnitTestResult
        $testDefinitions = $testRunXml.TestRun.TestDefinitions.UnitTest;
        $failedResults = @($results | Where-Object { $_.outcome -eq "Failed" });
        if ($failedResults.Count -eq 0 -or $failedResults.Count -ne [int]$summary.Counters.failed) {
            Write-Error -Message "Test run '$trx' has no complete list of failed tests to retry." -ErrorAction Stop
        }
        Write-Debug "TestResults: $($results.Count)";
        Write-Debug "TestDefinitions: $($testDefinitions.Count)";


        # FOREACH TEST RUN RESULTS
        foreach ($result in $results)
        {
            if ($result.outcome -eq "Failed")
            {
                $definition = $testDefinitions | Where-Object { $_.id -eq $result.testId}
                if ($null -eq $definition)
                {
                    Write-Error -Message "TEST DEFINITION NOT FOUND" -ErrorAction Stop
                }

                $RetrySummary += "$($definition.TestMethod.className).$($definition.TestMethod.name)"

                Write-Host ""
                Write-Host "$($definition.TestMethod.codeBase) $($definition.TestMethod.className).$($definition.TestMethod.name) $($result.outcome)"

                # FOREACH TEST, MAX RETRIES
                [bool]$retryResult = $false;
                for($i=0; $i -lt $maxRetries -and $retryResult -eq $false ; $i++)
                {
                    # This will breifly wait before consecutive retries.
                    Start-Sleep -Seconds ([int]$secondsBetweenRetries * $i)

                    $logPath = Join-Path $logDirectoryRetries "$([Guid]::NewGuid()).trx";
                    dotnet test $($definition.TestMethod.codeBase) --logger "trx;LogFileName=$logPath" --filter "FullyQualifiedName=$($definition.TestMethod.className).$($definition.TestMethod.name)"
                    $retryExitCode = $LASTEXITCODE;

                    [xml]$retryXml = Get-Content -Path $logPath -ErrorAction Stop
                    $retryOutcome = $retryXml.TestRun.ResultSummary.outcome;
                    $counters = $retryXml.TestRun.ResultSummary.Counters;
                    $retryResult = ($retryExitCode -eq 0 -and
                        $retryOutcome -eq "Completed" -and
                        [int]$counters.passed -gt 0 -and
                        [int]$counters.total -eq [int]$counters.passed -and
                        [int]$counters.executed -eq [int]$counters.passed -and
                        [int]$counters.failed -eq 0);
                    Write-Host "Retry #$i Outcome: '$retryOutcome' Exit code: $retryExitCode Executed: '$($counters.executed)' Passed: $retryResult"
                }

                if ($retryResult -eq $false)
                {
                    $FailedAfterRetrySummary += "$($definition.TestMethod.className).$($definition.TestMethod.name)"
                }

                $scriptResult = $scriptResult -band $retryResult;
                Write-Debug "script result: $scriptResult"
            }
        }
    }
}


Write-Host ""
Write-Host ""
Write-Host "========== ========== ========== =========="
Write-Host ""
Write-Host ""

Write-Host "The following tests were retried:"
foreach($line in $RetrySummary)
{
    Write-Host "-$line"
}



Write-Host ""
Write-Host ""
Write-Host "========== ========== ========== =========="
Write-Host ""
Write-Host ""

if ($scriptResult -and $RetrySummary.Count -gt 0)
{
    Write-Host "Retry complete. All tests pass."
}
else {
    Write-Host "The following tests failed after retry:"

    foreach($line in $FailedAfterRetrySummary)
    {
        Write-Host "- $line";
    }

    Write-Host ""
    Write-Error -Message "Retry failed." -ErrorAction Stop
}