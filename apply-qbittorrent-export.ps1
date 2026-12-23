param(
    [Parameter(Mandatory = $true)][string]$ExportJson,
    [Parameter(Mandatory = $true)][string]$PluginsDir,
    [Parameter(Mandatory = $true)][string]$ReservedLanIp,
    [ValidateRange(1, 65535)][int]$WebUiPort = 2207,
    [Parameter(Mandatory = $true)][string]$WebUiUsername,
    [Parameter(Mandatory = $true)][string]$DefaultSavePath,
    [string]$TorrentBackupDir = "",
    [switch]$ImportSearchHistory,
    [string]$TargetAppData = $env:APPDATA,
    [string]$TargetLocalAppData = $env:LOCALAPPDATA
)

$ErrorActionPreference = "Stop"

function Assert-ValidWindowsPath([string]$Value, [string]$ParamName) {
    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "Parameter -$ParamName must not be empty."
    }
    if ($Value.Contains('"') -or $Value -match '[\x00-\x1F\x7F]') {
        throw "Parameter -$ParamName contains invalid quote or control characters: $Value"
    }
    if ($Value -notmatch '^(?:[A-Za-z]:[\\/]|\\\\[^\\]+\\[^\\]+)') {
        throw "Parameter -$ParamName must be an absolute Windows path (e.g. D:\Torrent): $Value"
    }
}

function Format-QtIniValue([string]$Value) {
    return '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"'
}

function Resolve-PsPath([string]$Path) {
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Read-TextLinesSafe([string]$Path) {
    $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
    $lines = New-Object System.Collections.Generic.List[string]
    try {
        $reader = [System.IO.StreamReader]::new($Path, $utf8Strict, $true)
        try {
            while ($null -ne ($line = $reader.ReadLine())) {
                $lines.Add($line)
            }
        } finally {
            $reader.Dispose()
        }
        return $lines.ToArray()
    } catch [System.Text.DecoderFallbackException] {
        $lines.Clear()
        $reader = [System.IO.StreamReader]::new($Path, [System.Text.Encoding]::Default, $true)
        try {
            while ($null -ne ($line = $reader.ReadLine())) {
                $lines.Add($line)
            }
        } finally {
            $reader.Dispose()
        }
        return $lines.ToArray()
    }
}

function Resolve-Template([object]$val) {
    if ($val -is [bool]) { return $val.ToString().ToLowerInvariant() }
    if ($val -is [int] -or $val -is [long] -or $val -is [double]) { return $val.ToString() }
    $s = [string]$val
    $s = $s.Replace('${RESERVED_LAN_IP}', $ReservedLanIp)
    $s = $s.Replace('${WEBUI_PORT}', $WebUiPort.ToString())
    $s = $s.Replace('${WEBUI_USERNAME}', (Format-QtIniValue $WebUiUsername))
    $s = $s.Replace('${DEFAULT_SAVE_PATH}', (Format-QtIniValue $DefaultSavePath))
    $s = $s.Replace('${TORRENT_BACKUP_DIR}', (Format-QtIniValue $TorrentBackupDir))
    return $s
}

function New-FileBackup([string]$Path) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $candidate = "$Path.bak-$stamp"
    $n = 1
    while (Test-Path -LiteralPath $candidate) {
        $candidate = "$Path.bak-$stamp-$n"
        $n++
    }
    Copy-Item -LiteralPath $Path -Destination $candidate -Force
    return $candidate
}

function Write-Utf8LinesAtomic([string]$Path, [string[]]$Lines) {
    $suffix = [System.Guid]::NewGuid().ToString('N').Substring(0, 8)
    $tmpPath = "$Path.tmp.$PID.$suffix"
    try {
        [System.IO.File]::WriteAllLines($tmpPath, $Lines, [System.Text.UTF8Encoding]::new($false))
        if ([System.IO.File]::Exists($Path)) {
            [System.IO.File]::Replace($tmpPath, $Path, [NullString]::Value)
        } else {
            [System.IO.File]::Move($tmpPath, $Path)
        }
    } catch {
        if ([System.IO.File]::Exists($tmpPath)) {
            [System.IO.File]::Delete($tmpPath)
        }
        throw
    }
}

function Get-PluginVersion([string]$FilePath) {
    $head = Get-Content -LiteralPath $FilePath -Encoding UTF8 -TotalCount 20 -ErrorAction SilentlyContinue
    foreach ($line in $head) {
        if ($line -match '^\s*#\s*VERSION:\s*(\d+(?:\.\d+)*)\s*$') {
            $raw = $matches[1]
            if ($raw -notmatch '\.') { $raw = "$raw.0" }
            $ver = $null
            if ([System.Version]::TryParse($raw, [ref]$ver)) {
                return $ver
            }
        }
    }
    return $null
}

# Validate inputs before touching any files
$ExportJson = Resolve-PsPath $ExportJson
$PluginsDir = Resolve-PsPath $PluginsDir

if (-not (Test-Path -LiteralPath $ExportJson -PathType Leaf)) {
    throw "Export JSON file not found: $ExportJson"
}
if (-not (Test-Path -LiteralPath $PluginsDir -PathType Container)) {
    throw "Plugins directory not found: $PluginsDir"
}

$parsedIp = $null
if ($ReservedLanIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or
    -not [System.Net.IPAddress]::TryParse($ReservedLanIp, [ref]$parsedIp) -or
    $parsedIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
    throw "Parameter -ReservedLanIp must be a valid IPv4 address: $ReservedLanIp"
}

if ([string]::IsNullOrWhiteSpace($WebUiUsername) -or $WebUiUsername -match '[\x00-\x1F\x7F]') {
    throw "Parameter -WebUiUsername must not be empty or contain control characters."
}

Assert-ValidWindowsPath -Value $DefaultSavePath -ParamName "DefaultSavePath"
if (-not [string]::IsNullOrWhiteSpace($TorrentBackupDir)) {
    Assert-ValidWindowsPath -Value $TorrentBackupDir -ParamName "TorrentBackupDir"
}
if ([string]::IsNullOrWhiteSpace($TargetAppData) -or [string]::IsNullOrWhiteSpace($TargetLocalAppData)) {
    throw "TargetAppData and TargetLocalAppData must not be empty."
}
$TargetAppData = Resolve-PsPath $TargetAppData
$TargetLocalAppData = Resolve-PsPath $TargetLocalAppData

# Stop if qBittorrent is running and we are targeting the real %APPDATA% or %LOCALAPPDATA%
$isRealTarget = $false
if (-not [string]::IsNullOrWhiteSpace($env:APPDATA)) {
    $resolvedTarget = $TargetAppData.TrimEnd('\')
    $resolvedReal = [System.IO.Path]::GetFullPath($env:APPDATA).TrimEnd('\')
    if ([string]::Equals($resolvedTarget, $resolvedReal, [System.StringComparison]::OrdinalIgnoreCase)) {
        $isRealTarget = $true
    }
}
if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
    $resolvedLocalTarget = $TargetLocalAppData.TrimEnd('\')
    $resolvedLocalReal = [System.IO.Path]::GetFullPath($env:LOCALAPPDATA).TrimEnd('\')
    if ([string]::Equals($resolvedLocalTarget, $resolvedLocalReal, [System.StringComparison]::OrdinalIgnoreCase)) {
        $isRealTarget = $true
    }
}
if ($isRealTarget -and (Get-Process -Name "qbittorrent" -ErrorAction SilentlyContinue)) {
    throw "qBittorrent is currently running. Close it cleanly via File -> Exit (or tray icon -> Exit) and run this script again."
}

$config = Get-Content -LiteralPath $ExportJson -Raw -Encoding UTF8 | ConvertFrom-Json

# Verify all bundled plugin files declared in the export exist in PluginsDir
if ($config.search_plugins -and $config.search_plugins.custom_plugins) {
    foreach ($plugin in $config.search_plugins.custom_plugins) {
        foreach ($relPath in $plugin.bundled_files) {
            $leaf = Split-Path -Leaf $relPath
            $expectedFile = Join-Path $PluginsDir $leaf
            if (-not (Test-Path -LiteralPath $expectedFile -PathType Leaf)) {
                throw "Bundled plugin file missing: $expectedFile (declared as '$relPath' in $ExportJson)"
            }
        }
    }
}

$qbitRoaming = Join-Path $TargetAppData "qBittorrent"
$qbitLocal = Join-Path $TargetLocalAppData "qBittorrent"
$enginesDir = Join-Path $qbitLocal "nova3\engines"
$searchUiDir = Join-Path $qbitLocal "SearchUI"
$logsDir = Join-Path $qbitLocal "logs"

New-Item -ItemType Directory -Force -Path $qbitRoaming, $enginesDir, $searchUiDir, $logsDir | Out-Null

# Build desired INI updates
$desiredUpdates = [ordered]@{}
$desiredUpdates["WebUI"] = [ordered]@{
    "Enabled"  = "true"
    "Address"  = $ReservedLanIp
    "Port"     = $WebUiPort.ToString()
    "Username" = (Format-QtIniValue $WebUiUsername)
    "UseUPnP"  = "false"
}

foreach ($sectionProp in $config.ini_sections.PSObject.Properties) {
    $secName = $sectionProp.Name
    if (-not $desiredUpdates.Contains($secName)) {
        $desiredUpdates[$secName] = [ordered]@{}
    }
    foreach ($kv in $sectionProp.Value.PSObject.Properties) {
        $key = $kv.Name
        if ([string]::IsNullOrWhiteSpace($TorrentBackupDir) -and $key -match 'TorrentBackup') {
            if ($key -match 'Enabled$') { $desiredUpdates[$secName][$key] = "false" }
            continue
        }
        $desiredUpdates[$secName][$key] = Resolve-Template $kv.Value
    }
    if ($secName -eq "Application") {
        $desiredUpdates[$secName]["FileLogger\Path"] = Format-QtIniValue $logsDir
    }
}

# Read and merge existing qBittorrent.ini (preserving other sections, keys, and [Meta])
$iniPath = Join-Path $qbitRoaming "qBittorrent.ini"
$preamble = New-Object System.Collections.Generic.List[string]
$sections = [ordered]@{}

if (Test-Path -LiteralPath $iniPath -PathType Leaf) {
    $existingLines = Read-TextLinesSafe $iniPath
    $currentSection = $null
    foreach ($line in $existingLines) {
        if ($line -match '^\[([^\]]+)\]\s*$') {
            $currentSection = $matches[1]
            if (-not $sections.Contains($currentSection)) {
                $sections[$currentSection] = New-Object System.Collections.Generic.List[string]
            }
        } elseif ($null -eq $currentSection) {
            $preamble.Add($line)
        } else {
            $sections[$currentSection].Add($line)
        }
    }

    if ($sections.Contains("Preferences")) {
        foreach ($prefLine in $sections["Preferences"]) {
            if ($prefLine -match '^\s*WebUI\\[^=]+=') {
                throw "Existing qBittorrent.ini contains pre-5.3 [Preferences] WebUI\... keys. Open qBittorrent 5.3 once, close it, and run this script again."
            }
        }
    }
}

foreach ($secName in $desiredUpdates.Keys) {
    if (-not $sections.Contains($secName)) {
        $sections[$secName] = New-Object System.Collections.Generic.List[string]
    }
    $secLines = $sections[$secName]
    foreach ($key in $desiredUpdates[$secName].Keys) {
        $newLine = "$key=$($desiredUpdates[$secName][$key])"
        $keyPattern = '^' + [regex]::Escape($key) + '\s*='
        $matchIndices = New-Object System.Collections.Generic.List[int]
        for ($i = 0; $i -lt $secLines.Count; $i++) {
            if ($secLines[$i] -cmatch $keyPattern) {
                $matchIndices.Add($i)
            }
        }
        if ($matchIndices.Count -gt 0) {
            $secLines[$matchIndices[0]] = $newLine
            for ($j = $matchIndices.Count - 1; $j -ge 1; $j--) {
                $secLines.RemoveAt($matchIndices[$j])
            }
        } else {
            $insertAt = $secLines.Count
            while ($insertAt -gt 0 -and [string]::IsNullOrWhiteSpace($secLines[$insertAt - 1])) {
                $insertAt--
            }
            $secLines.Insert($insertAt, $newLine)
        }
    }
}

$outLines = New-Object System.Collections.Generic.List[string]
foreach ($pLine in $preamble) {
    $outLines.Add($pLine)
}
$sectionNames = @($sections.Keys)
for ($s = 0; $s -lt $sectionNames.Count; $s++) {
    $secName = $sectionNames[$s]
    $outLines.Add("[$secName]")
    $secLines = $sections[$secName]
    $lastNonBlank = $secLines.Count - 1
    while ($lastNonBlank -ge 0 -and [string]::IsNullOrWhiteSpace($secLines[$lastNonBlank])) {
        $lastNonBlank--
    }
    for ($i = 0; $i -le $lastNonBlank; $i++) {
        $outLines.Add($secLines[$i])
    }
    if ($s -lt ($sectionNames.Count - 1)) {
        $outLines.Add("")
    }
}

if (Test-Path -LiteralPath $iniPath -PathType Leaf) {
    $backupPath = New-FileBackup $iniPath
    Write-Output "Backed up existing qBittorrent.ini to $backupPath"
}

Write-Utf8LinesAtomic -Path $iniPath -Lines $outLines.ToArray()

# Copy bundled custom search plugins (skip if installed version is same or newer; back up before replacing)
$skippedPlugins = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
$pyFiles = Get-ChildItem -LiteralPath $PluginsDir -File -Filter '*.py'
foreach ($file in $pyFiles) {
    $dest = Join-Path $enginesDir $file.Name
    if (Test-Path -LiteralPath $dest -PathType Leaf) {
        $srcVer = Get-PluginVersion $file.FullName
        $dstVer = Get-PluginVersion $dest
        if ($null -ne $srcVer -and $null -ne $dstVer -and $dstVer -ge $srcVer) {
            [void]$skippedPlugins.Add($file.BaseName)
            Write-Output "Skipped $($file.Name): installed version $dstVer is same or newer than bundled $srcVer"
            continue
        }
        $bak = New-FileBackup $dest
        Write-Output "Backed up existing $($file.Name) to $bak"
    }
    Copy-Item -LiteralPath $file.FullName -Destination $dest -Force
}

$icoFiles = Get-ChildItem -LiteralPath $PluginsDir -File -Filter '*.ico'
foreach ($file in $icoFiles) {
    $dest = Join-Path $enginesDir $file.Name
    if (Test-Path -LiteralPath $dest -PathType Leaf) {
        if ($skippedPlugins.Contains($file.BaseName)) {
            continue
        }
        $srcHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        $dstHash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
        if ($srcHash -eq $dstHash) {
            continue
        }
        $bak = New-FileBackup $dest
        Write-Output "Backed up existing $($file.Name) to $bak"
    }
    Copy-Item -LiteralPath $file.FullName -Destination $dest -Force
}

# Optionally merge saved search history (back up existing file and append only missing entries)
if ($ImportSearchHistory -and $config.search_history) {
    $historyPath = Join-Path $searchUiDir "History.txt"
    $mergedHistory = New-Object System.Collections.Generic.List[string]
    $seenHistory = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)

    if (Test-Path -LiteralPath $historyPath -PathType Leaf) {
        $histBackup = New-FileBackup $historyPath
        Write-Output "Backed up existing History.txt to $histBackup"
        foreach ($line in (Read-TextLinesSafe $historyPath)) {
            if (-not [string]::IsNullOrWhiteSpace($line) -and $seenHistory.Add($line)) {
                $mergedHistory.Add($line)
            }
        }
    }

    foreach ($entry in [string[]]$config.search_history) {
        if (-not [string]::IsNullOrWhiteSpace($entry) -and $seenHistory.Add($entry)) {
            $mergedHistory.Add($entry)
        }
    }

    Write-Utf8LinesAtomic -Path $historyPath -Lines $mergedHistory.ToArray()
}

Write-Output "Applied qBittorrent export successfully:"
Write-Output "  INI:     $iniPath"
Write-Output "  Engines: $enginesDir"
if ($ImportSearchHistory) {
    Write-Output "  History: $(Join-Path $searchUiDir 'History.txt')"
}
