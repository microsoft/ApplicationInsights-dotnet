# YAML subset loader shared by check.ps1 and run.ps1. Dot-source this file.
# It needs no module, so that any machine with PowerShell 7 can run the skill.

#region YAML subset
# Supported: block mappings, block sequences, flow sequences [a, b], flow mappings {a: b},
# plain/single-quoted/double-quoted scalars, and '#' comments. Anything else is an error, so that a
# manifest never means something other than what it says. All scalars load as strings.

function ConvertFrom-YamlScalar([string] $text, [string] $where) {
    $t = $text.Trim()
    if ($t.Length -ge 2 -and $t[0] -eq "'" -and $t[-1] -eq "'") { return $t.Substring(1, $t.Length - 2).Replace("''", "'") }
    if ($t.Length -ge 2 -and $t[0] -eq '"' -and $t[-1] -eq '"') {
        return [regex]::Unescape($t.Substring(1, $t.Length - 2))
    }
    if ($t -match '^[|>]') { throw "YAML ${where}: block scalars ('|' or '>') are not supported." }
    if ($t -eq '~' -or $t -eq 'null') { return $null }
    return $t
}

function Split-YamlFlow([string] $inner, [string] $where) {
    $parts = [System.Collections.Generic.List[string]]::new()
    $sb = [System.Text.StringBuilder]::new()
    $quote = [char]0
    foreach ($ch in $inner.ToCharArray()) {
        if ($quote -ne [char]0) { if ($ch -eq $quote) { $quote = [char]0 }; [void]$sb.Append($ch); continue }
        if ($ch -eq "'" -or $ch -eq '"') { $quote = $ch; [void]$sb.Append($ch); continue }
        if ($ch -eq '[' -or $ch -eq '{') { throw "YAML ${where}: nested flow collections are not supported." }
        if ($ch -eq ',') { $parts.Add($sb.ToString()); [void]$sb.Clear(); continue }
        [void]$sb.Append($ch)
    }
    if ($sb.ToString().Trim().Length -gt 0) { $parts.Add($sb.ToString()) }
    return , $parts
}

function Split-YamlKey([string] $text) {
    # Returns @(key, rest) for "key: rest" or "key:"; $null when the text is not a mapping entry.
    $m = [regex]::Match($text, '^(?<k>[A-Za-z0-9_.\-]+):(\s+(?<v>.*)|\s*)$')
    if (-not $m.Success) { return $null }
    return @($m.Groups['k'].Value, $m.Groups['v'].Value)
}

function ConvertFrom-YamlValue([string] $text, [string] $where) {
    $t = $text.Trim()
    if ($t.StartsWith('[')) {
        if (-not $t.EndsWith(']')) { throw "YAML ${where}: unterminated flow sequence." }
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($p in (Split-YamlFlow $t.Substring(1, $t.Length - 2) $where)) { $list.Add((ConvertFrom-YamlScalar $p $where)) }
        return , $list
    }
    if ($t.StartsWith('{')) {
        if (-not $t.EndsWith('}')) { throw "YAML ${where}: unterminated flow mapping." }
        $map = [ordered]@{}
        foreach ($p in (Split-YamlFlow $t.Substring(1, $t.Length - 2) $where)) {
            $kv = Split-YamlKey $p.Trim()
            if ($null -eq $kv) { throw "YAML ${where}: '$p' is not 'key: value'." }
            $map[$kv[0]] = ConvertFrom-YamlScalar $kv[1] $where
        }
        return $map
    }
    return ConvertFrom-YamlScalar $t $where
}

function Remove-YamlComment([string] $line) {
    $quote = [char]0
    for ($i = 0; $i -lt $line.Length; $i++) {
        $ch = $line[$i]
        if ($quote -ne [char]0) { if ($ch -eq $quote) { $quote = [char]0 }; continue }
        if ($ch -eq "'" -or $ch -eq '"') { $quote = $ch; continue }
        if ($ch -eq '#' -and ($i -eq 0 -or [char]::IsWhiteSpace($line[$i - 1]))) { return $line.Substring(0, $i) }
    }
    return $line
}

function Read-YamlFile([string] $path) {
    $lines = [System.Collections.Generic.List[object]]::new()
    $n = 0
    foreach ($raw in [System.IO.File]::ReadAllLines($path)) {
        $n++
        if ($raw.Contains("`t")) { throw "YAML ${path}:${n}: tabs are not allowed." }
        $text = (Remove-YamlComment $raw).TrimEnd()
        if ($text.Trim().Length -eq 0 -or $text.Trim() -eq '---') { continue }
        $indent = $text.Length - $text.TrimStart().Length
        $lines.Add([pscustomobject]@{ Indent = $indent; Text = $text.TrimStart(); Where = "${path}:${n}" })
    }
    $state = @{ Lines = $lines; Index = 0 }
    if ($lines.Count -eq 0) { return [ordered]@{} }
    $result = Read-YamlBlock $state $lines[0].Indent
    if ($state.Index -lt $lines.Count) { throw "YAML $($lines[$state.Index].Where): unexpected indentation." }
    return $result
}

function Read-YamlBlock($state, [int] $indent) {
    $lines = $state.Lines
    $first = $lines[$state.Index]
    if ($first.Text -eq '-' -or $first.Text.StartsWith('- ')) {
        $list = [System.Collections.Generic.List[object]]::new()
        while ($state.Index -lt $lines.Count -and $lines[$state.Index].Indent -eq $indent -and ($lines[$state.Index].Text -eq '-' -or $lines[$state.Index].Text.StartsWith('- '))) {
            $line = $lines[$state.Index]
            $rest = if ($line.Text -eq '-') { '' } else { $line.Text.Substring(2).TrimStart() }
            if ($rest.Length -eq 0) {
                $state.Index++
                if ($state.Index -ge $lines.Count -or $lines[$state.Index].Indent -le $indent) { $list.Add($null); continue }
                $list.Add((Read-YamlBlock $state $lines[$state.Index].Indent))
                continue
            }
            if ($null -ne (Split-YamlKey $rest) -and -not $rest.StartsWith('{')) {
                # "- key: value" starts a mapping; continue it at the column of "key".
                $childIndent = $line.Indent + ($line.Text.Length - $rest.Length)
                $lines[$state.Index] = [pscustomobject]@{ Indent = $childIndent; Text = $rest; Where = $line.Where }
                $list.Add((Read-YamlBlock $state $childIndent))
                continue
            }
            $list.Add((ConvertFrom-YamlValue $rest $line.Where))
            $state.Index++
        }
        return , $list
    }

    $map = [ordered]@{}
    while ($state.Index -lt $lines.Count -and $lines[$state.Index].Indent -eq $indent) {
        $line = $lines[$state.Index]
        $kv = Split-YamlKey $line.Text
        if ($null -eq $kv) { throw "YAML $($line.Where): expected 'key: value', found '$($line.Text)'." }
        if ($map.Contains($kv[0])) { throw "YAML $($line.Where): duplicate key '$($kv[0])'." }
        $state.Index++
        if ($kv[1].Trim().Length -gt 0) {
            $map[$kv[0]] = ConvertFrom-YamlValue $kv[1] $line.Where
            continue
        }
        if ($state.Index -lt $lines.Count -and ($lines[$state.Index].Indent -gt $indent -or
                ($lines[$state.Index].Indent -eq $indent -and $lines[$state.Index].Text.StartsWith('- ')))) {
            $map[$kv[0]] = Read-YamlBlock $state $lines[$state.Index].Indent
        }
        else {
            $map[$kv[0]] = $null
        }
    }
    if ($state.Index -lt $lines.Count -and $lines[$state.Index].Indent -gt $indent) {
        throw "YAML $($lines[$state.Index].Where): unexpected indentation."
    }
    return $map
}
#endregion
