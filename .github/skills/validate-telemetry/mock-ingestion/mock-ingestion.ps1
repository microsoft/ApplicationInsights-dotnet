#Requires -Version 7.2
<#
.SYNOPSIS
    Local mock of the Application Insights ingestion endpoint for the validate-telemetry skill.

.DESCRIPTION
    Listens on http://localhost:<Port>/ with System.Net.HttpListener (part of .NET; no packages).

    Routes:
      POST */v2/track, */v2.1/track   Decompresses (gzip or deflate) the exporter batch, splits it into
                                      envelopes (newline-delimited JSON or a JSON array), and rewrites
                                      -OutFile as one JSON array of all envelopes received so far.
                                      Answers 200 with a TrackResponse body.
      *    */QuickPulseService.svc/*  Answers 200 with "x-ms-qps-subscribed: false" (Live Metrics off).
      *    /echo[/status/<code>]      Answers <code> (default 200). Target for outgoing HttpClient calls.
      POST /shutdown                  Writes the files and exits.

    Every request is logged to <OutFile>.requests.jsonl. The listener exits by itself after
    -TimeoutSeconds, so that a lost run never leaves a process behind.

.EXAMPLE
    pwsh -File mock-ingestion.ps1 -Port 0 -OutFile C:\tmp\envelopes.json -ReadyFile C:\tmp\ready.txt
#>
[CmdletBinding()]
param(
    [int] $Port = 0,
    [Parameter(Mandatory)] [string] $OutFile,
    [string] $ReadyFile,
    [int] $TimeoutSeconds = 900
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-FreeTcpPort {
    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $probe.Start()
    try { return ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port } finally { $probe.Stop() }
}

function Read-RequestBody([System.Net.HttpListenerRequest] $request) {
    $buffer = [System.IO.MemoryStream]::new()
    $request.InputStream.CopyTo($buffer)
    $bytes = $buffer.ToArray()
    $encoding = "$($request.Headers['Content-Encoding'])".ToLowerInvariant()

    $isGzip = $bytes.Length -ge 2 -and $bytes[0] -eq 0x1f -and $bytes[1] -eq 0x8b
    if ($encoding -eq 'gzip' -or $isGzip) {
        $in = [System.IO.Compression.GZipStream]::new([System.IO.MemoryStream]::new($bytes), [System.IO.Compression.CompressionMode]::Decompress)
    }
    elseif ($encoding -eq 'deflate') {
        $in = [System.IO.Compression.DeflateStream]::new([System.IO.MemoryStream]::new($bytes), [System.IO.Compression.CompressionMode]::Decompress)
    }
    else {
        return [System.Text.Encoding]::UTF8.GetString($bytes)
    }

    $out = [System.IO.MemoryStream]::new()
    try { $in.CopyTo($out) } finally { $in.Dispose() }
    return [System.Text.Encoding]::UTF8.GetString($out.ToArray())
}

function Split-Envelopes([string] $body) {
    # Keep the raw JSON text of each envelope, so that the file has the exact exporter output.
    $result = [System.Collections.Generic.List[string]]::new()
    $trimmed = $body.Trim()
    if ($trimmed.StartsWith('[')) {
        $doc = [System.Text.Json.JsonDocument]::Parse($trimmed)
        foreach ($element in $doc.RootElement.EnumerateArray()) { $result.Add($element.GetRawText()) }
        return , $result
    }

    foreach ($line in ($trimmed -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $doc = [System.Text.Json.JsonDocument]::Parse($line)
        $result.Add($doc.RootElement.GetRawText())
    }
    return , $result
}

function Write-Envelopes([System.Collections.Generic.List[string]] $envelopes, [string] $path) {
    $tmp = "$path.tmp"
    $text = if ($envelopes.Count -eq 0) { '[]' } else { "[`n" + ($envelopes -join ",`n") + "`n]" }
    [System.IO.File]::WriteAllText($tmp, $text, [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Send-Response([System.Net.HttpListenerContext] $context, [int] $status, [string] $body, [hashtable] $headers) {
    $response = $context.Response
    $response.StatusCode = $status
    if ($headers) { foreach ($key in $headers.Keys) { $response.Headers[$key] = $headers[$key] } }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $response.ContentType = 'application/json'
    $response.ContentLength64 = $bytes.Length
    $response.OutputStream.Write($bytes, 0, $bytes.Length)
    $response.OutputStream.Close()
}

if ($Port -eq 0) { $Port = Get-FreeTcpPort }
$OutFile = [System.IO.Path]::GetFullPath($OutFile)
$requestLog = "$OutFile.requests.jsonl"
$envelopes = [System.Collections.Generic.List[string]]::new()
Write-Envelopes $envelopes $OutFile
[System.IO.File]::WriteAllText($requestLog, '')

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
Write-Host "mock-ingestion: listening on http://localhost:$Port/ ; writing $OutFile"
if ($ReadyFile) { [System.IO.File]::WriteAllText($ReadyFile, "$Port") }

$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
$stop = $false
try {
    while (-not $stop -and [DateTime]::UtcNow -lt $deadline) {
        $pending = $listener.GetContextAsync()
        while (-not $pending.Wait(500)) {
            if ([DateTime]::UtcNow -ge $deadline) { break }
        }
        if (-not $pending.IsCompleted) { break }

        $context = $pending.Result
        $request = $context.Request
        $path = $request.Url.AbsolutePath
        $status = 200
        $count = 0
        $note = ''
        try {
            if ($request.HttpMethod -eq 'POST' -and $path -match '/v2(\.1)?/track$') {
                $items = Split-Envelopes (Read-RequestBody $request)
                $count = $items.Count
                $envelopes.AddRange($items)
                Write-Envelopes $envelopes $OutFile
                Send-Response $context 200 ("{""itemsReceived"":$count,""itemsAccepted"":$count,""appId"":null,""errors"":[]}") $null
            }
            elseif ($path -match '/QuickPulseService\.svc/') {
                $null = Read-RequestBody $request
                Send-Response $context 200 '{}' @{ 'x-ms-qps-subscribed' = 'false' }
            }
            elseif ($path -match '^/echo(/status/(?<code>\d{3}))?') {
                $null = Read-RequestBody $request
                if ($Matches['code']) { $status = [int]$Matches['code'] }
                Send-Response $context $status '{"echo":true}' $null
            }
            elseif ($request.HttpMethod -eq 'POST' -and $path -eq '/shutdown') {
                Send-Response $context 200 '{"shutdown":true}' $null
                $stop = $true
            }
            else {
                $status = 404
                Send-Response $context 404 '{}' $null
            }
        }
        catch {
            $status = 500
            $note = $_.Exception.Message
            try { Send-Response $context 500 '{}' $null } catch { }
        }

        $entry = [ordered]@{
            time   = [DateTime]::UtcNow.ToString('o')
            method = $request.HttpMethod
            path   = $path
            status = $status
            items  = $count
            note   = $note
        }
        [System.IO.File]::AppendAllText($requestLog, ($entry | ConvertTo-Json -Compress) + "`n")
    }
}
finally {
    Write-Envelopes $envelopes $OutFile
    $listener.Stop()
    $listener.Close()
    Write-Host "mock-ingestion: stopped; $($envelopes.Count) envelopes in $OutFile"
}
