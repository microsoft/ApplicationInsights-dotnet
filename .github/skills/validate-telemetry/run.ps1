#Requires -Version 7.2
<#
.SYNOPSIS
    Runs one validate-telemetry scenario on one framework: create, exercise, collect, validate, report, clean up.

.DESCRIPTION
    1. create    Copies templates/<scenario> to a run folder outside the repository.
    2. exercise  Checks that the copy differs from the template only inside VARIATION blocks, builds it
                 for -Framework, starts mock-ingestion, runs the app against it, and sends the HTTP
                 requests that scenario.yml lists (mode: http).
    3. collect   Stops the app and the mock. The envelopes are in <run>/envelopes.json.
    4. validate  Runs check.ps1 with the scenario.yml of the skill (never the copy in the run folder).
    5. report    Writes <run>/check.txt and <run>/report.json.
    6. clean up  Deletes the run folder after a pass, unless -Keep. Keeps it after a failure.

    Exit codes: 0 = check passed. 1 = check failed. 2 = no verdict (bad input, template changed outside
    a VARIATION block, build failure, app crash or timeout, mock failure).

.EXAMPLE
    pwsh -File run.ps1 -Scenario console -Framework net8.0

.EXAMPLE
    # Fill in a variation point first:
    pwsh -File run.ps1 -Scenario console -Framework net8.0 -Stage create      # prints the run folder
    # ... edit only VARIATION blocks in <run>/app ...
    pwsh -File run.ps1 -RunDir <run> -Stage exercise
#>
[CmdletBinding()]
param(
    [string] $Scenario,
    [string] $Framework,
    [ValidateSet('all', 'create', 'exercise')] [string] $Stage = 'all',
    [string] $RunDir,
    [ValidateSet('repo', 'package')] [string] $SdkSource = 'repo',
    [string] $SdkVersion,
    [string] $NuGetSource = $env:VALIDATE_TELEMETRY_NUGET_SOURCE,
    [string] $RunRoot = (Join-Path ([System.IO.Path]::GetTempPath()) 'validate-telemetry'),
    [string] $Configuration = 'Release',
    [switch] $Keep
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib/yaml.ps1')

$SkillDir = $PSScriptRoot
$RepoRoot = [System.IO.Path]::GetFullPath((Join-Path $SkillDir '../../..'))
$VariationBegin = '^\s*//\s*VARIATION BEGIN\s+(?<name>\S+)'
$VariationEnd = '^\s*//\s*VARIATION END\s+(?<name>\S+)'

function Write-Step([string] $text) { Write-Host "run: $text" -ForegroundColor Cyan }
function Stop-NoVerdict([string] $text) {
    Write-Host "run: NO VERDICT: $text" -ForegroundColor Yellow
    exit 2
}

function Get-FreeTcpPort {
    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $probe.Start()
    try { return ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port } finally { $probe.Stop() }
}

function Get-TemplateFiles([string] $dir) {
    Get-ChildItem -LiteralPath $dir -Recurse -File |
        Where-Object { $_.FullName.Substring($dir.Length) -notmatch '[\\/](bin|obj)[\\/]' } |
        ForEach-Object { $_.FullName.Substring($dir.Length).TrimStart('\', '/').Replace('\', '/') } |
        Sort-Object
}

function Get-FixedLines([string] $path) {
    # The lines outside VARIATION blocks. The BEGIN and END markers themselves are fixed lines.
    $result = [System.Collections.Generic.List[string]]::new()
    $open = $null
    foreach ($line in [System.IO.File]::ReadAllLines($path)) {
        if ($null -eq $open) {
            $result.Add($line.TrimEnd())
            $m = [regex]::Match($line, $VariationBegin)
            if ($m.Success) { $open = $m.Groups['name'].Value }
        }
        else {
            $m = [regex]::Match($line, $VariationEnd)
            if ($m.Success) {
                if ($m.Groups['name'].Value -ne $open) { throw "${path}: VARIATION END $($m.Groups['name'].Value) closes VARIATION BEGIN $open." }
                $result.Add($line.TrimEnd())
                $open = $null
            }
        }
    }
    if ($null -ne $open) { throw "${path}: VARIATION BEGIN $open has no END." }
    return , $result
}

function Test-TemplateIntegrity([string] $templateDir, [string] $appDir) {
    $problems = [System.Collections.Generic.List[string]]::new()
    $templateFiles = @(Get-TemplateFiles $templateDir)
    $appFiles = @(Get-TemplateFiles $appDir)
    foreach ($f in $appFiles) { if ($templateFiles -notcontains $f) { $problems.Add("added file: $f") } }
    foreach ($f in $templateFiles) {
        if ($appFiles -notcontains $f) { $problems.Add("missing file: $f"); continue }
        $a = Get-FixedLines (Join-Path $templateDir $f)
        $b = Get-FixedLines (Join-Path $appDir $f)
        if (($a -join "`n") -cne ($b -join "`n")) { $problems.Add("changed outside a VARIATION block: $f") }
    }
    return , $problems
}

function Invoke-Logged([string] $logFile, [string[]] $arguments) {
    Write-Host "run: dotnet $($arguments -join ' ')" -ForegroundColor DarkGray
    & dotnet @arguments *>&1 | Tee-Object -FilePath $logFile -Append | Out-Null
    return $LASTEXITCODE
}

function Wait-TcpPort([int] $port, [int] $timeoutSeconds, [System.Diagnostics.Process] $process) {
    $deadline = [DateTime]::UtcNow.AddSeconds($timeoutSeconds)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($process.HasExited) { return $false }
        $client = [System.Net.Sockets.TcpClient]::new()
        try { $client.Connect('localhost', $port); return $true } catch { Start-Sleep -Milliseconds 250 } finally { $client.Dispose() }
    }
    return $false
}

function Format-Arg([string] $value) {
    # Start-Process joins arguments with spaces; quote the ones that contain spaces.
    if ($value -match '\s') { return '"' + $value + '"' }
    return $value
}

function Stop-Tree([System.Diagnostics.Process] $process) {
    if ($process -and -not $process.HasExited) {
        try { $process.Kill($true) } catch { }
    }
}

#region create
if ($Stage -eq 'exercise') {
    if (-not $RunDir -or -not (Test-Path -LiteralPath (Join-Path $RunDir 'run.json'))) { Stop-NoVerdict '-Stage exercise needs -RunDir of a folder that -Stage create made.' }
    $RunDir = (Resolve-Path -LiteralPath $RunDir).Path
    $meta = Get-Content -LiteralPath (Join-Path $RunDir 'run.json') -Raw | ConvertFrom-Json
    $Scenario = $meta.scenario
    $Framework = $meta.framework
    $SdkSource = $meta.sdkSource
    $SdkVersion = $meta.sdkVersion
}

if (-not $Scenario -or -not $Framework) { Stop-NoVerdict '-Scenario and -Framework are required.' }
$TemplateDir = Join-Path $SkillDir "templates/$Scenario"
$ManifestPath = Join-Path $TemplateDir 'scenario.yml'
if (-not (Test-Path -LiteralPath $ManifestPath)) { Stop-NoVerdict "unknown scenario '$Scenario' (no $ManifestPath)." }
$manifest = Read-YamlFile $ManifestPath
if (@($manifest['frameworks']) -notcontains $Framework) { Stop-NoVerdict "scenario '$Scenario' does not list framework '$Framework' (frameworks: $(@($manifest['frameworks']) -join ', '))." }
if ($SdkSource -eq 'package' -and -not $SdkVersion) { Stop-NoVerdict '-SdkSource package needs -SdkVersion.' }

if ($Stage -ne 'exercise') {
    $stamp = [DateTime]::Now.ToString('yyyyMMdd-HHmmss')
    $RunDir = Join-Path $RunRoot "$Scenario-$Framework-$stamp"
    New-Item -ItemType Directory -Path (Join-Path $RunDir 'app') -Force | Out-Null
    Copy-Item -Path (Join-Path $TemplateDir '*') -Destination (Join-Path $RunDir 'app') -Recurse
    [ordered]@{
        scenario   = $Scenario
        framework  = $Framework
        sdkSource  = $SdkSource
        sdkVersion = $SdkVersion
        repoRoot   = $RepoRoot
        commit     = (git -C $RepoRoot rev-parse --short HEAD 2>$null)
        created    = [DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $RunDir 'run.json') -Encoding utf8NoBOM
    Write-Step "created $RunDir"
    if ($Stage -eq 'create') {
        Write-Host "run: edit only VARIATION blocks in $RunDir\app, then: pwsh -File $PSCommandPath -RunDir $RunDir -Stage exercise"
        exit 0
    }
}
#endregion

$AppDir = Join-Path $RunDir 'app'
$problems = Test-TemplateIntegrity $TemplateDir $AppDir
if ($problems.Count -gt 0) { Stop-NoVerdict ("the app differs from the template outside VARIATION blocks:`n  " + ($problems -join "`n  ")) }

#region exercise: build
$project = "$($manifest['project'])"
$projectPath = Join-Path $AppDir $project
$buildLog = Join-Path $RunDir 'build.log'
$msbuildProps = @("-p:AiSdkSource=$SdkSource", "-p:AiRepoRoot=$RepoRoot$([System.IO.Path]::DirectorySeparatorChar)", '-p:NuGetAudit=false')
if ($SdkVersion) { $msbuildProps += "-p:AiSdkVersion=$SdkVersion" }

Write-Step "build $Scenario for $Framework (SDK source: $SdkSource$(if ($SdkVersion) { " $SdkVersion" }))"
$restoreArgs = @('restore', $projectPath) + $msbuildProps
if ($NuGetSource) { $restoreArgs += @('--source', $NuGetSource) }
if ((Invoke-Logged $buildLog $restoreArgs) -ne 0) { Stop-NoVerdict "restore failed; see $buildLog" }
if ((Invoke-Logged $buildLog (@('build', $projectPath, '-c', $Configuration, '-f', $Framework, '--no-restore', '-nologo') + $msbuildProps)) -ne 0) { Stop-NoVerdict "build failed; see $buildLog" }

$assemblyName = [System.IO.Path]::GetFileNameWithoutExtension($project)
$outDir = Join-Path $AppDir "bin/$Configuration/$Framework"
if ($Framework -like 'net4*') {
    $exe = Join-Path $outDir "$assemblyName.exe"
    $appArgs = @()
}
else {
    $exe = 'dotnet'
    $appArgs = @(Format-Arg (Join-Path $outDir "$assemblyName.dll"))
}
#endregion

#region exercise: run against the mock
$envelopesPath = Join-Path $RunDir 'envelopes.json'
$readyFile = Join-Path $RunDir 'mock.ready'
$runSettings = $manifest['run']
$timeout = [int]$runSettings['timeoutSeconds']
$mode = "$($runSettings['mode'])"
$mock = $null
$mockPort = 0
$app = $null
$exerciseError = $null

try {
    Write-Step 'start mock-ingestion'
    $mock = Start-Process -FilePath (Get-Process -Id $PID).Path -PassThru -NoNewWindow `
        -ArgumentList @('-NoProfile', '-File', (Format-Arg (Join-Path $SkillDir 'mock-ingestion/mock-ingestion.ps1')), '-OutFile', (Format-Arg $envelopesPath), '-ReadyFile', (Format-Arg $readyFile), '-TimeoutSeconds', "$($timeout + 300)") `
        -RedirectStandardOutput (Join-Path $RunDir 'mock.out.log') -RedirectStandardError (Join-Path $RunDir 'mock.err.log')
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    while (-not (Test-Path -LiteralPath $readyFile) -and [DateTime]::UtcNow -lt $deadline -and -not $mock.HasExited) { Start-Sleep -Milliseconds 200 }
    if (-not (Test-Path -LiteralPath $readyFile)) { throw 'mock-ingestion did not start; see mock.err.log' }
    $mockPort = [int](Get-Content -LiteralPath $readyFile -Raw)
    $mockUrl = "http://localhost:$mockPort"

    # A new instrumentation key per run isolates this run from offline storage of earlier runs.
    $ikey = [guid]::NewGuid().ToString()
    $env:APPLICATIONINSIGHTS_CONNECTION_STRING = "InstrumentationKey=$ikey;IngestionEndpoint=$mockUrl/;LiveEndpoint=$mockUrl/"
    $env:APPLICATIONINSIGHTS_STATSBEAT_DISABLED = 'true'
    $env:VALIDATE_ECHO_URL = "$mockUrl/echo/$Scenario"
    $env:DOTNET_ENVIRONMENT = 'Production'
    $env:ASPNETCORE_ENVIRONMENT = 'Production'
    $appUrl = $null
    if ($mode -eq 'http') {
        $appPort = Get-FreeTcpPort
        $appUrl = "http://localhost:$appPort"
        $env:ASPNETCORE_URLS = $appUrl
        $env:VALIDATE_APP_URL = $appUrl
    }

    Write-Step "start app ($mode mode): $exe $($appArgs -join ' ')"
    $startArgs = @{
        FilePath               = $exe
        PassThru               = $true
        NoNewWindow            = $true
        WorkingDirectory       = $outDir
        RedirectStandardOutput = (Join-Path $RunDir 'app.out.log')
        RedirectStandardError  = (Join-Path $RunDir 'app.err.log')
    }
    if ($appArgs.Count -gt 0) { $startArgs['ArgumentList'] = $appArgs }
    $app = Start-Process @startArgs
    $null = $app.Handle  # keeps ExitCode readable after the process exits

    if ($mode -eq 'http') {
        if (-not (Wait-TcpPort $appPort 60 $app)) { throw "the app did not listen on $appUrl; see app.out.log and app.err.log" }
        foreach ($call in @($manifest['exercise'])) {
            $method = if ($call.Contains('method')) { "$($call['method'])" } else { 'GET' }
            $response = Invoke-WebRequest -Method $method -Uri "$appUrl$($call['path'])" -SkipHttpErrorCheck -TimeoutSec 30
            Write-Host "run: $method $($call['path']) -> $($response.StatusCode)" -ForegroundColor DarkGray
            if ($call.Contains('status') -and [int]$call['status'] -ne [int]$response.StatusCode) {
                throw "exercise $method $($call['path']) returned $($response.StatusCode), expected $($call['status'])"
            }
        }
        $shutdown = "$($runSettings['shutdownPath'])"
        $null = Invoke-WebRequest -Method Post -Uri "$appUrl$shutdown" -SkipHttpErrorCheck -TimeoutSec 30
    }

    if (-not $app.WaitForExit($timeout * 1000)) { throw "the app did not exit within $timeout s" }
    $app.WaitForExit()
    Write-Step "app exited with code $($app.ExitCode)"
    if ($app.ExitCode -ne 0) { throw "the app exit code is $($app.ExitCode); see app.out.log and app.err.log" }
}
catch {
    $exerciseError = $_.Exception.Message
}
finally {
    Stop-Tree $app
    if ($mock -and -not $mock.HasExited) {
        try { $null = Invoke-WebRequest -Method Post -Uri "http://localhost:$mockPort/shutdown" -TimeoutSec 10 } catch { }
        if (-not $mock.WaitForExit(15000)) { Stop-Tree $mock }
    }
    foreach ($name in 'APPLICATIONINSIGHTS_CONNECTION_STRING', 'APPLICATIONINSIGHTS_STATSBEAT_DISABLED', 'VALIDATE_ECHO_URL', 'VALIDATE_APP_URL', 'ASPNETCORE_URLS') {
        Remove-Item "env:$name" -ErrorAction SilentlyContinue
    }
}
if ($exerciseError) { Stop-NoVerdict "$exerciseError (run folder kept: $RunDir)" }
#endregion

#region validate and report
Write-Step 'check'
& (Get-Process -Id $PID).Path -NoProfile -File (Join-Path $SkillDir 'check.ps1') `
    -Envelopes $envelopesPath -Manifest $ManifestPath -InstrumentationKey $ikey -ReportFile (Join-Path $RunDir 'report.json') *>&1 |
    Tee-Object -FilePath (Join-Path $RunDir 'check.txt')
$verdict = $LASTEXITCODE
#endregion

#region clean up
if ($verdict -eq 0 -and -not $Keep) {
    Remove-Item -LiteralPath $RunDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Step "PASS: $Scenario $Framework (run folder deleted)"
}
else {
    Write-Step "$(if ($verdict -eq 0) { 'PASS' } else { 'FAIL' }): $Scenario $Framework (run folder kept: $RunDir)"
}
exit $verdict
#endregion
