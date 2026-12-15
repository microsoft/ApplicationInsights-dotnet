#Requires -Version 7.2
<#
.SYNOPSIS
    Mechanical pass/fail check of captured Application Insights envelopes.

.DESCRIPTION
    Reads:
      - the envelopes that mock-ingestion captured (a JSON array),
      - the scenario manifest (templates/<scenario>/scenario.yml),
      - the contracts (contracts/common.yml and contracts/<Type>.yml).

    Prints a field-by-field table and exits 0 when every row passes, 1 when any row fails or an input
    is missing or invalid. It uses no model judgment and no network.

    Rules (one per row):
      present   The path exists and is not null, "" , {} or [].
      absent    The path does not exist or is null.
      equals    The scalar at the path equals 'value' (ordinal; numbers and booleans compare as JSON text).
      pattern   The scalar at the path matches the .NET regex 'value'.
      parent    The "parent of" rule. tags/ai.operation.parentId equals data/baseData/id of another captured
                item in the same operation (tags/ai.operation.id). The parent must have a type in 'of', or
                (in a manifest) must be matched by the expectation named in 'expect'.
    Options on a rule:
      optional: true   Skip the rule when the path is absent (the row shows "skip").
      anyOf: [a, b]    For 'present': pass when any of the paths is present.

    Paths are '/'-separated: data/baseData/name, tags/ai.operation.id, data/baseData/exceptions/0/typeName.

.EXAMPLE
    pwsh -File check.ps1 -Envelopes run\envelopes.json -Manifest templates\console\scenario.yml
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Envelopes,
    [Parameter(Mandatory)] [string] $Manifest,
    [string] $ContractsDir = (Join-Path $PSScriptRoot 'contracts'),
    [string] $InstrumentationKey,
    [string] $ReportFile,
    [switch] $Quiet
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib/yaml.ps1')

#region JSON access
function Get-JsonValue([System.Text.Json.JsonElement] $root, [string] $path) {
    $current = $root
    foreach ($segment in $path.Split('/')) {
        $kind = $current.ValueKind
        if ($kind -eq [System.Text.Json.JsonValueKind]::Object) {
            $found = $false
            foreach ($prop in $current.EnumerateObject()) {
                if ($prop.Name -ceq $segment) { $current = $prop.Value; $found = $true; break }
            }
            if (-not $found) { return [pscustomobject]@{ Found = $false; Null = $false; Text = $null; Empty = $true } }
        }
        elseif ($kind -eq [System.Text.Json.JsonValueKind]::Array -and $segment -match '^\d+$') {
            $i = [int]$segment
            if ($i -ge $current.GetArrayLength()) { return [pscustomobject]@{ Found = $false; Null = $false; Text = $null; Empty = $true } }
            $current = $current[$i]
        }
        else {
            return [pscustomobject]@{ Found = $false; Null = $false; Text = $null; Empty = $true }
        }
    }

    switch ($current.ValueKind) {
        'Null' { return [pscustomobject]@{ Found = $true; Null = $true; Text = $null; Empty = $true } }
        'String' { $s = $current.GetString(); return [pscustomobject]@{ Found = $true; Null = $false; Text = $s; Empty = ($s.Length -eq 0) } }
        'True' { return [pscustomobject]@{ Found = $true; Null = $false; Text = 'true'; Empty = $false } }
        'False' { return [pscustomobject]@{ Found = $true; Null = $false; Text = 'false'; Empty = $false } }
        'Number' { return [pscustomobject]@{ Found = $true; Null = $false; Text = $current.GetRawText(); Empty = $false } }
        'Object' {
            $count = @($current.EnumerateObject()).Count
            return [pscustomobject]@{ Found = $true; Null = $false; Text = $current.GetRawText(); Empty = ($count -eq 0) }
        }
        'Array' { return [pscustomobject]@{ Found = $true; Null = $false; Text = $current.GetRawText(); Empty = ($current.GetArrayLength() -eq 0) } }
    }
}

function Format-Actual($value) {
    if (-not $value.Found) { return '<absent>' }
    if ($value.Null) { return '<null>' }
    return $value.Text
}
#endregion

#region Rule evaluation
$script:Rows = [System.Collections.Generic.List[object]]::new()

function Add-Row([string] $expectation, [string] $item, [string] $field, [string] $rule, [string] $expected, [string] $actual, [string] $result, [string] $source) {
    $script:Rows.Add([pscustomobject]@{
            Expectation = $expectation
            Item        = $item
            Field       = $field
            Rule        = $rule
            Expected    = $expected
            Actual      = $actual
            Result      = $result
            Source      = $source
        })
}

function Get-RuleProperty($rule, [string] $name) {
    if ($rule -is [System.Collections.IDictionary] -and $rule.Contains($name)) { return $rule[$name] }
    return $null
}

function Test-Rule($item, $rule, [hashtable] $context) {
    # Returns [pscustomobject]@{ Result = pass|fail|skip; Expected; Actual; Field }.
    $ruleName = Get-RuleProperty $rule 'rule'
    $path = Get-RuleProperty $rule 'path'
    $anyOf = Get-RuleProperty $rule 'anyOf'
    $optional = "$(Get-RuleProperty $rule 'optional')" -eq 'true'
    $expectedValue = Get-RuleProperty $rule 'value'

    if (-not $ruleName) { throw "A rule has no 'rule' key (path '$path')." }
    if (-not $path -and -not $anyOf -and $ruleName -ne 'parent') { throw "Rule '$ruleName' has no 'path'." }

    switch ($ruleName) {
        'present' {
            $paths = if ($anyOf) { @($anyOf) } else { @($path) }
            $actuals = @()
            foreach ($p in $paths) {
                $v = Get-JsonValue $item.Root $p
                if ($v.Found -and -not $v.Null -and -not $v.Empty) {
                    return [pscustomobject]@{ Result = 'pass'; Field = $p; Expected = 'present'; Actual = (Format-Actual $v) }
                }
                $actuals += "${p}=$(Format-Actual $v)"
            }
            if ($optional) { return [pscustomobject]@{ Result = 'skip'; Field = ($paths -join ' | '); Expected = 'present (optional)'; Actual = ($actuals -join '; ') } }
            return [pscustomobject]@{ Result = 'fail'; Field = ($paths -join ' | '); Expected = 'present'; Actual = ($actuals -join '; ') }
        }
        'absent' {
            $v = Get-JsonValue $item.Root $path
            $ok = (-not $v.Found) -or $v.Null
            return [pscustomobject]@{ Result = $(if ($ok) { 'pass' } else { 'fail' }); Field = $path; Expected = 'absent'; Actual = (Format-Actual $v) }
        }
        'equals' {
            if ($null -eq $expectedValue) { throw "Rule 'equals' on '$path' has no 'value'." }
            $v = Get-JsonValue $item.Root $path
            if ((-not $v.Found -or $v.Null) -and $optional) { return [pscustomobject]@{ Result = 'skip'; Field = $path; Expected = "= $expectedValue (optional)"; Actual = (Format-Actual $v) } }
            $ok = $v.Found -and -not $v.Null -and ($v.Text -ceq "$expectedValue")
            return [pscustomobject]@{ Result = $(if ($ok) { 'pass' } else { 'fail' }); Field = $path; Expected = "= $expectedValue"; Actual = (Format-Actual $v) }
        }
        'pattern' {
            if ($null -eq $expectedValue) { throw "Rule 'pattern' on '$path' has no 'value'." }
            $v = Get-JsonValue $item.Root $path
            if ((-not $v.Found -or $v.Null) -and $optional) { return [pscustomobject]@{ Result = 'skip'; Field = $path; Expected = "~ $expectedValue (optional)"; Actual = (Format-Actual $v) } }
            $ok = $v.Found -and -not $v.Null -and [regex]::IsMatch($v.Text, "$expectedValue")
            return [pscustomobject]@{ Result = $(if ($ok) { 'pass' } else { 'fail' }); Field = $path; Expected = "~ $expectedValue"; Actual = (Format-Actual $v) }
        }
        'parent' {
            $field = 'tags/ai.operation.parentId'
            $parentId = Get-JsonValue $item.Root $field
            $operationId = Get-JsonValue $item.Root 'tags/ai.operation.id'
            $of = Get-RuleProperty $rule 'of'
            $expectId = Get-RuleProperty $rule 'expect'
            $expected = if ($expectId) { "child of expectation '$expectId'" } else { "child of $(@($of) -join '|')" }
            if (-not $parentId.Found -or $parentId.Null -or $parentId.Empty) {
                return [pscustomobject]@{ Result = 'fail'; Field = $field; Expected = $expected; Actual = '<absent>' }
            }

            $candidates = if ($expectId) {
                if (-not $context.Matches.Contains($expectId)) { throw "Rule 'parent' names unknown expectation '$expectId'." }
                $context.Matches[$expectId]
            }
            else {
                $context.Items | Where-Object { @($of) -contains $_.Type }
            }

            foreach ($candidate in $candidates) {
                $id = Get-JsonValue $candidate.Root 'data/baseData/id'
                $candidateOperation = Get-JsonValue $candidate.Root 'tags/ai.operation.id'
                if ($id.Found -and $id.Text -ceq $parentId.Text -and $candidateOperation.Text -ceq $operationId.Text) {
                    return [pscustomobject]@{ Result = 'pass'; Field = $field; Expected = $expected; Actual = "$($parentId.Text) -> $($candidate.Label)" }
                }
            }

            $owner = $context.Items | Where-Object { (Get-JsonValue $_.Root 'data/baseData/id').Text -ceq $parentId.Text } | Select-Object -First 1
            $actual = if ($owner) { "$($parentId.Text) -> $($owner.Label) (not allowed)" } else { "$($parentId.Text) -> no captured item" }
            return [pscustomobject]@{ Result = 'fail'; Field = $field; Expected = $expected; Actual = $actual }
        }
        default { throw "Unknown rule '$ruleName' (path '$path'). Valid: present, absent, equals, pattern, parent." }
    }
}
#endregion

#region Load inputs
function Write-Fail([string] $message) {
    Write-Host "check: FAIL: $message" -ForegroundColor Red
    exit 1
}

foreach ($p in @($Envelopes, $Manifest)) { if (-not (Test-Path -LiteralPath $p)) { Write-Fail "file not found: $p" } }
if (-not (Test-Path -LiteralPath $ContractsDir)) { Write-Fail "contracts folder not found: $ContractsDir" }

try {
    $manifestData = Read-YamlFile (Resolve-Path -LiteralPath $Manifest).Path
    $common = Read-YamlFile (Join-Path $ContractsDir 'common.yml')
    $document = [System.Text.Json.JsonDocument]::Parse([System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $Envelopes).Path))
}
catch {
    Write-Fail "cannot read inputs: $($_.Exception.Message)"
}

if ($document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Array) { Write-Fail 'the envelopes file is not a JSON array.' }

$items = [System.Collections.Generic.List[object]]::new()
$index = 0
foreach ($element in $document.RootElement.EnumerateArray()) {
    $index++
    $type = (Get-JsonValue $element 'name').Text
    $ikey = (Get-JsonValue $element 'iKey').Text
    if ($InstrumentationKey -and $ikey -ne $InstrumentationKey) { continue }
    $name = (Get-JsonValue $element 'data/baseData/name').Text
    if (-not $name) { $name = (Get-JsonValue $element 'data/baseData/message').Text }
    if (-not $name) { $name = (Get-JsonValue $element 'data/baseData/exceptions/0/typeName').Text }
    if ($name -and $name.Length -gt 40) { $name = $name.Substring(0, 37) + '...' }
    $items.Add([pscustomobject]@{ Index = $index; Type = $type; Root = $element; Label = "#$index $type '$name'" })
}

$contracts = @{}
function Get-Contract([string] $type) {
    if (-not $contracts.ContainsKey($type)) {
        $file = Join-Path $ContractsDir "$type.yml"
        if (-not (Test-Path -LiteralPath $file)) { throw "no contract for type '$type' ($file)." }
        $contracts[$type] = Read-YamlFile $file
    }
    return $contracts[$type]
}
#endregion

#region Evaluate
$scenario = "$($manifestData['scenario'])"
$expectations = @($manifestData['expect'])
if ($expectations.Count -eq 0) { Write-Fail "the manifest has no 'expect' entries." }

$context = @{ Items = $items; Matches = [ordered]@{} }
$errors = [System.Collections.Generic.List[string]]::new()

try {
    # Pass 1: select the items of each expectation, so that 'parent' rules can refer to any expectation.
    foreach ($exp in $expectations) {
        $id = "$($exp['id'])"
        $type = "$($exp['type'])"
        if (-not $id -or -not $type) { throw "each expectation needs 'id' and 'type'." }
        if ($context.Matches.Contains($id)) { throw "duplicate expectation id '$id'." }
        $null = Get-Contract $type
        $where = @(if ($exp.Contains('where')) { $exp['where'] })
        $selected = foreach ($item in $items) {
            if ($item.Type -ne $type) { continue }
            $ok = $true
            foreach ($w in $where) { if ((Test-Rule $item $w $context).Result -ne 'pass') { $ok = $false; break } }
            if ($ok) { $item }
        }
        $context.Matches[$id] = @($selected)
    }

    # Pass 2: counts, then every rule for every selected item.
    foreach ($exp in $expectations) {
        $id = "$($exp['id'])"
        $type = "$($exp['type'])"
        $selected = @($context.Matches[$id])
        $whereText = (@(if ($exp.Contains('where')) { $exp['where'] }) | ForEach-Object { "$($_['path']) $($_['rule']) $($_['value'])" }) -join '; '

        if ($exp.Contains('count')) {
            $want = [int]$exp['count']
            Add-Row $id '-' "count($type where $whereText)" 'count' "= $want" "$($selected.Count)" $(if ($selected.Count -eq $want) { 'pass' } else { 'fail' }) 'manifest'
        }
        if ($exp.Contains('minCount')) {
            $want = [int]$exp['minCount']
            Add-Row $id '-' "count($type where $whereText)" 'minCount' ">= $want" "$($selected.Count)" $(if ($selected.Count -ge $want) { 'pass' } else { 'fail' }) 'manifest'
        }
        if (-not $exp.Contains('count') -and -not $exp.Contains('minCount')) { throw "expectation '$id' needs 'count' or 'minCount'." }

        $rules = [System.Collections.Generic.List[object]]::new()
        foreach ($r in @($common['fields'])) { $rules.Add(@{ Rule = $r; Source = 'common' }) }
        foreach ($r in @((Get-Contract $type)['fields'])) { $rules.Add(@{ Rule = $r; Source = "contract:$type" }) }
        if ($exp.Contains('fields')) { foreach ($r in @($exp['fields'])) { $rules.Add(@{ Rule = $r; Source = 'manifest' }) } }
        if ($exp.Contains('parent')) { $rules.Add(@{ Rule = [ordered]@{ rule = 'parent'; expect = "$($exp['parent'])" }; Source = 'manifest' }) }

        foreach ($item in $selected) {
            foreach ($entry in $rules) {
                $r = $entry.Rule
                $outcome = Test-Rule $item $r $context
                Add-Row $id $item.Label $outcome.Field "$($r['rule'])" $outcome.Expected $outcome.Actual $outcome.Result $entry.Source
            }
        }
    }

    # Types that must have no item outside the expectations.
    if ($manifestData.Contains('forbidUnmatched')) {
        $matchedIndexes = @{}
        foreach ($list in $context.Matches.Values) { foreach ($m in $list) { $matchedIndexes[$m.Index] = $true } }
        foreach ($type in @($manifestData['forbidUnmatched'])) {
            $extra = @($items | Where-Object { $_.Type -eq $type -and -not $matchedIndexes.ContainsKey($_.Index) })
            Add-Row '-' '-' "unmatched $type items" 'forbidUnmatched' '= 0' ("$($extra.Count)" + $(if ($extra.Count) { ': ' + (($extra | ForEach-Object Label) -join ', ') } else { '' })) $(if ($extra.Count -eq 0) { 'pass' } else { 'fail' }) 'manifest'
        }
    }
}
catch {
    $errors.Add($_.Exception.Message)
}
#endregion

#region Report
function Limit([string] $text, [int] $width) {
    if ($null -eq $text) { return '' }
    $t = $text -replace "`r?`n", ' '
    if ($t.Length -le $width) { return $t }
    return $t.Substring(0, $width - 3) + '...'
}

$failed = @($script:Rows | Where-Object Result -eq 'fail')
$passed = @($script:Rows | Where-Object Result -eq 'pass')
$skipped = @($script:Rows | Where-Object Result -eq 'skip')

$typeSummary = ($items | Group-Object Type | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
Write-Host "check: scenario '$scenario'; $($items.Count) envelopes ($typeSummary)"
if (-not $Quiet) {
    $format = '{0,-4} {1,-18} {2,-32} {3,-40} {4,-8} {5,-34} {6}'
    Write-Host ($format -f 'RES', 'EXPECTATION', 'ITEM', 'FIELD', 'RULE', 'EXPECTED', 'ACTUAL')
    foreach ($row in $script:Rows) {
        $line = $format -f $row.Result.ToUpperInvariant(), (Limit $row.Expectation 18), (Limit $row.Item 32), (Limit $row.Field 40), (Limit $row.Rule 8), (Limit $row.Expected 34), (Limit $row.Actual 70)
        $color = switch ($row.Result) { 'fail' { 'Red' } 'skip' { 'DarkGray' } default { 'Gray' } }
        Write-Host $line -ForegroundColor $color
    }
}

if ($failed.Count -gt 0) {
    Write-Host ''
    Write-Host 'Failed rows:' -ForegroundColor Red
    foreach ($row in $failed) {
        Write-Host ("  [{0}] {1} {2} {3}: expected {4}; actual {5}" -f $row.Expectation, $row.Item, $row.Field, $row.Source, $row.Expected, (Limit $row.Actual 200)) -ForegroundColor Red
    }
}
foreach ($e in $errors) { Write-Host "check: ERROR: $e" -ForegroundColor Red }

$verdict = if ($failed.Count -eq 0 -and $errors.Count -eq 0) { 'PASS' } else { 'FAIL' }
Write-Host ("check: {0}: {1} passed, {2} failed, {3} skipped, {4} errors" -f $verdict, $passed.Count, $failed.Count, $skipped.Count, $errors.Count)

if ($ReportFile) {
    $report = [ordered]@{
        scenario  = $scenario
        verdict   = $verdict
        envelopes = $items.Count
        types     = $typeSummary
        passed    = $passed.Count
        failed    = $failed.Count
        skipped   = $skipped.Count
        errors    = @($errors)
        rows      = @($script:Rows)
    }
    $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportFile -Encoding utf8NoBOM
}

exit $(if ($verdict -eq 'PASS') { 0 } else { 1 })
#endregion
