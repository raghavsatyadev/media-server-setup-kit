param(
    [Parameter(Mandatory = $true)][string]$ExportJson,
    [Parameter(Mandatory = $true)][string]$PluginsDir,
    [Parameter(Mandatory = $true)][string]$ReservedLanIp,
    [int]$WebUiPort = 2207,
    [Parameter(Mandatory = $true)][string]$WebUiUsername,
    [Parameter(Mandatory = $true)][string]$DefaultSavePath,
    [string]$TorrentBackupDir = "",
    [switch]$ImportSearchHistory,
    [string]$TargetAppData = $env:APPDATA,
    [string]$TargetLocalAppData = $env:LOCALAPPDATA
)

$ErrorActionPreference = "Stop"

$config = Get-Content -Path $ExportJson -Raw | ConvertFrom-Json

$qbitRoaming = Join-Path $TargetAppData "qBittorrent"
$qbitLocal = Join-Path $TargetLocalAppData "qBittorrent"
$enginesDir = Join-Path $qbitLocal "nova3\engines"
$searchUiDir = Join-Path $qbitLocal "SearchUI"
$logsDir = Join-Path $qbitLocal "logs"

New-Item -ItemType Directory -Force -Path $qbitRoaming, $enginesDir, $searchUiDir, $logsDir | Out-Null

function Escape-QtPath([string]$p) {
    return ($p -replace '\\', '\\')
}

function Resolve-Template([object]$val) {
    if ($val -is [bool]) { return $val.ToString().ToLowerInvariant() }
    if ($val -is [int] -or $val -is [long] -or $val -is [double]) { return $val.ToString() }
    $s = [string]$val
    $s = $s.Replace('${RESERVED_LAN_IP}', $ReservedLanIp)
    $s = $s.Replace('${WEBUI_PORT}', $WebUiPort.ToString())
    $s = $s.Replace('${WEBUI_USERNAME}', $WebUiUsername)
    $s = $s.Replace('${DEFAULT_SAVE_PATH}', (Escape-QtPath $DefaultSavePath))
    $s = $s.Replace('${TORRENT_BACKUP_DIR}', (Escape-QtPath $TorrentBackupDir))
    return $s
}

$iniPath = Join-Path $qbitRoaming "qBittorrent.ini"
$lines = New-Object System.Collections.Generic.List[string]

# Write [WebUI] section enforcing local Wi-Fi only policy (qBittorrent 5.x schema)
$lines.Add("[WebUI]")
$lines.Add("Enabled=true")
$lines.Add("Address=$ReservedLanIp")
$lines.Add("Port=$WebUiPort")
$lines.Add("Username=$WebUiUsername")
$lines.Add("UseUPnP=false")
$lines.Add("")

foreach ($sectionProp in $config.ini_sections.PSObject.Properties) {
    $secName = $sectionProp.Name
    $lines.Add("[$secName]")
    foreach ($kv in $sectionProp.Value.PSObject.Properties) {
        $key = $kv.Name
        if ([string]::IsNullOrWhiteSpace($TorrentBackupDir) -and $key -match 'TorrentBackup') {
            if ($key -match 'Enabled$') { $lines.Add("$key=false") }
            continue
        }
        $resolved = Resolve-Template $kv.Value
        $lines.Add("$key=$resolved")
    }
    if ($secName -eq "Application") {
        $lines.Add("FileLogger\Path=$(Escape-QtPath $logsDir)")
    }
    $lines.Add("")
}

if (Test-Path $iniPath) {
    $backupPath = "$iniPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item -Path $iniPath -Destination $backupPath -Force
    Write-Output "Backed up existing qBittorrent.ini to $backupPath"
}

[System.IO.File]::WriteAllLines($iniPath, $lines, [System.Text.UTF8Encoding]::new($false))

# Copy bundled custom search plugins
if (Test-Path $PluginsDir) {
    Get-ChildItem -Path $PluginsDir -File | Where-Object { $_.Extension -in '.py', '.ico' } | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination (Join-Path $enginesDir $_.Name) -Force
    }
}

# Optionally restore saved search history
if ($ImportSearchHistory -and $config.search_history) {
    $historyPath = Join-Path $searchUiDir "History.txt"
    [System.IO.File]::WriteAllLines($historyPath, [string[]]$config.search_history, [System.Text.UTF8Encoding]::new($false))
}

Write-Output "Applied qBittorrent export successfully:"
Write-Output "  INI:     $iniPath"
Write-Output "  Engines: $enginesDir"
if ($ImportSearchHistory) {
    Write-Output "  History: $(Join-Path $searchUiDir 'History.txt')"
}
