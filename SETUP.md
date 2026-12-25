# Home Media Server & Torrent Setup Prompt (Windows + Android)

> **How to use this kit on the target Windows PC:**
> 1. Clone or copy the `media-server-setup-kit/` folder (containing `SETUP.md`, `qbittorrent-export.json`, `apply-qbittorrent-export.ps1`, and `search-plugins/`) onto the target Windows PC.
> 2. Open Claude Code, Antigravity, T3 Code, or Codex (with terminal + browser/desktop automation) in that folder.
> 3. Paste the prompt below and follow the interactive prompts (you will enter router and app passwords directly in the browser/app UI—never in chat).

---

## Copy-Pasteable Agent Prompt

```markdown
You are setting up a complete local-network media server and torrent stack on this Windows PC (and optionally on the user's Android phones).

### Tool Routing Rules
- **Terminal / PowerShell**: Use for network discovery, `winget` installations, Windows Firewall rules, file/config imports, and ADB installs.
- **Browser Automation (Claude in Chrome / equivalent)**: Use for the router admin panel (Phase 1), Jellyfin initial setup wizard (Phase 3), and verifying qBittorrent WebUI (Phase 4).
- **Desktop GUI Automation (Claude Computer Use / equivalent)**: Use for qBittorrent GUI password entry & Search plugin verification (Phase 4) and Moonfin desktop setup & preferences (Phase 5).
- **Security & Credential Rule**: NEVER ask the user to type passwords into chat. Whenever a login or password creation screen appears (router admin page, Jellyfin admin account, qBittorrent WebUI password, Moonfin sign-in), open the screen, pause, and ask the user to type their credentials directly into the UI, then tell you to continue.

---

### Phase 0: Quick User Intake (Ask Once Before Starting)
Before making changes, ask the user these concise questions in a single message:
1. **Media Library Paths**: Exact Windows folder paths for Jellyfin libraries (e.g., Movies, TV Series, Photos, Music — skip any they don't use).
2. **qBittorrent Preferences**:
   - Default download folder (e.g., `D:\Torrent`) and optional `.torrent` backup folder (e.g., `D:\Torrent\Files`, or none).
   - Preferred WebUI port (default `2207`) and WebUI username.
   - Whether to import the saved search history list from `qbittorrent-export.json` (search plugins will be installed either way).
3. **Moonfin Preferences**:
   - Theme / interface style (e.g., Dark, Glass/Modern, Desktop UI scale).
   - Home screen options (poster size, hide watched items in recent rows, media bar / previews, series thumbnails).
   - Playback defaults (preferred audio language, subtitle language & mode: Default / Smart / Always / Forced).
   - Optional: Seerr/Jellyseerr URL or gamepad navigation.
4. **Android Phones**: Which Android phones should get **Moonfin**, **qBitController**, and the **DeskDeck CA certificate**, and whether they prefer **USB/ADB auto-install** or **Google Play / direct APK links**.
5. **DeskDeck Preferences**:
   - Install folder on Windows (default `C:\DeskDeck`).
   - DeskDeck username(s) (passwords will be entered directly by the user in PowerShell, never in chat) and which Windows apps to wire into DeskDeck (e.g., Jellyfin, Moonfin, qBittorrent, Chrome, etc.).
   - Whether to enable silent auto-start on Windows boot (`install-startup.ps1`).

Wait for the user's answers, then proceed phase by phase.

---

### Phase 1: Reserve Static Local IP on Router (by MAC Address)
1. Run this PowerShell snippet to detect the active physical network adapter, MAC address, current IPv4, and router gateway IP, then show the result to the user to confirm it is the LAN adapter (not a VPN or virtual adapter):
   ```powershell
   $upPhysical = (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }).InterfaceIndex
   $route = Get-NetRoute -DestinationPrefix "0.0.0.0/0" |
     Where-Object { $upPhysical -contains $_.InterfaceIndex } |
     Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
     Select-Object -First 1
   $nic = Get-NetAdapter -InterfaceIndex $route.InterfaceIndex
   $ip = (Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 | Select-Object -First 1).IPAddress
   [PSCustomObject]@{
     Adapter = $nic.Name
     Description = $nic.InterfaceDescription
     MAC = $nic.MacAddress
     CurrentIP = $ip
     Gateway = $route.NextHop
   } | Format-List
   ```
2. Ensure the active network profile is set to **Private** (so LAN-only firewall rules apply):
   ```powershell
   $upPhysical = (Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' }).InterfaceIndex
   $route = Get-NetRoute -DestinationPrefix "0.0.0.0/0" |
     Where-Object { $upPhysical -contains $_.InterfaceIndex } |
     Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
     Select-Object -First 1
   Get-NetConnectionProfile -InterfaceIndex $route.InterfaceIndex
   # If NetworkCategory is Public, elevate and run:
   # Set-NetConnectionProfile -InterfaceIndex $route.InterfaceIndex -NetworkCategory Private
   ```
3. Open `http://<Gateway>` (or `https://<Gateway>` if redirected) using **Claude in Chrome**.
4. **Pause and ask the user** to enter the router username and password directly in the browser login page, and notify you once logged in.
5. Navigate to the router's **DHCP / LAN / Address Reservation / Static DHCP** section.
6. Create a new reservation binding this PC's **MAC address** to `<CurrentIP>` (or a user-preferred static IP in the same subnet). Save/apply.
   - If the router warns that a reboot is required, ask the user before rebooting.
7. Verify the reserved IP is active (`ipconfig /all` or `Get-NetIPAddress`). Record this IP as `<RESERVED_LAN_IP>` for all remaining phases.

---

### Phase 2: Install Apps on Windows PC & Android Phones

#### 2A. Windows PC (via `winget`)
Install Jellyfin Server, Moonfin, qBittorrent (5.3.0+ required), Python 3.13+ (`Python.Python.3.14`, required by qBittorrent's Search engine), plus Node.js LTS and Git (required for DeskDeck + OpenSSL CA certificate generation).

Before installing or upgrading Jellyfin, check if it is already installed:
```powershell
winget list --id Jellyfin.Server --exact
```
If Jellyfin is already installed, **pause and ask the user before upgrading**:
- Moving from Jellyfin 10.x to 12.x makes a one-way database change. Direct upgrade is supported from 10.10.7 and 10.11.x (upgrade to 10.10.7 first from anything older).
- Before upgrading: stop Jellyfin, copy the entire Jellyfin data folder as a backup, remove non-built-in plugins, upgrade, run a full library scan, then add plugins back. Going back requires restoring that folder copy.

Always pass `--source winget` so fresh Windows 11 installs without Microsoft Store sign-in do not fail on `msstore`, and check `$LASTEXITCODE` after each install (`0`, `-1978335189` / `0x8A15002B` "already installed, no upgrade", and `-1978335135` / `0x8A150061` "already installed" are success):
```powershell
$packages = @(
  @('Jellyfin.Server', @()), # omit if the user chose not to upgrade an existing Jellyfin install
  @('Moonfin.Moonfin', @('--silent', '--override', '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART')),
  @('qBittorrent.qBittorrent', @()),
  @('Python.Python.3.14', @()),
  @('OpenJS.NodeJS.LTS', @()),
  @('Git.Git', @())
)
foreach ($pkg in $packages) {
  $id, $extra = $pkg[0], $pkg[1]
  & winget install --id $id --exact --source winget @extra --accept-package-agreements --accept-source-agreements
  if ($LASTEXITCODE -notin @(0, -1978335189, -1978335135)) {
    throw "winget install failed for $id (exit code $LASTEXITCODE)"
  }
}
```
Refresh `PATH` and verify real tools are installed (not Windows 11's `WindowsApps\python.exe` Microsoft Store stub):
```powershell
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
node -v
git --version
python --version
```
Confirm `python --version` outputs `Python 3.13+` (e.g. `Python 3.14.x`).
Fallback official downloads if `winget` is unavailable for any package (always use `curl.exe -sSL` or a browser, and pick `x64` installers — never `ARM64` on x64 PCs):
- Jellyfin Server: `https://repo.jellyfin.org/files/server/windows/latest-stable/amd64/` (`jellyfin_*_windows-x64.exe`)
- Moonfin: `https://github.com/Moonfin-Client/Moonfin-Core/releases` (`Moonfin_Windows_v*.exe`, NOT `WindowsARM64`)
- qBittorrent (5.3.0+): `https://www.qbittorrent.org/download` (if scripting SourceForge, pass `-A "Wget/1.21"` to `curl.exe -sSL` and verify file size > 10 MB)
- Python 3.13+: `https://www.python.org/downloads/windows/`
- Node.js LTS: `https://nodejs.org/` | Git for Windows: `https://git-scm.com/download/win`

#### 2B. Windows Firewall for qBittorrent WebUI (LAN-Only — Requires Admin)
Do not open Jellyfin port `8096` yet; add that rule in Phase 3 after the setup wizard creates the admin account.

Confirm the active LAN adapter is on the **Private** network profile (Phase 1 Step 2) before adding these rules — Windows Firewall Block rules override Allow rules, so a `Public` profile would block your own LAN access.

Remove any previous rule with the same display name first so re-running or changing `<WEBUI_PORT>` does not pile up rules or leave an old port open, then create the LAN-only allow rule:
```powershell
$ErrorActionPreference = "Stop"
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (LAN Only)" -ErrorAction SilentlyContinue
New-NetFirewallRule -DisplayName "qBittorrent WebUI (LAN Only)" -Direction Inbound -Protocol TCP -LocalPort <WEBUI_PORT> -Profile Private -RemoteAddress LocalSubnet -Action Allow
```
Inspect the qBittorrent installer's own firewall rules (it usually adds an enabled program-wide allow rule):
```powershell
Get-NetFirewallRule -DisplayName "*qBittorrent*" -ErrorAction SilentlyContinue | ForEach-Object {
  [PSCustomObject]@{
    DisplayName   = $_.DisplayName
    Enabled       = $_.Enabled
    Direction     = $_.Direction
    Profile       = $_.Profile
    Action        = $_.Action
    LocalPort     = ($_ | Get-NetFirewallPortFilter).LocalPort
    RemoteAddress = ($_ | Get-NetFirewallAddressFilter).RemoteAddress
  }
} | Format-Table -AutoSize
```
Keep the installer's program rule so torrent peers still work. If any **Enabled**, **Inbound**, **Allow** qBittorrent rule is wider than `Private` / `LocalSubnet`, add Block rules for the WebUI TCP port so only the local subnet on a Private network can reach it (`Internet` excludes `LocalSubnet`, so same-subnet LAN devices keep access; if the user's phone is on a different home VLAN/subnet or a LAN VPN, omit the `Block Internet` rule or restrict only `Public` so it does not cut LAN access):
```powershell
$ErrorActionPreference = "Stop"
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Internet)" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Public)" -ErrorAction SilentlyContinue
New-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Internet)" -Direction Inbound -Protocol TCP -LocalPort <WEBUI_PORT> -Profile Private,Domain -RemoteAddress Internet -Action Block
New-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Public)" -Direction Inbound -Protocol TCP -LocalPort <WEBUI_PORT> -Profile Public -Action Block
```
To undo or reset these qBittorrent WebUI rules at any time (for example, if a multi-subnet LAN or Public profile cuts off LAN access):
```powershell
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (LAN Only)" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Internet)" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "qBittorrent WebUI (Block Public)" -ErrorAction SilentlyContinue
```

#### 2C. Android Phones (Moonfin + qBitController)
For each Android phone requested by the user:
- **If using USB / ADB**:
  1. Verify connection with `adb devices -l`.
  2. Download the latest universal/arm64 APKs from:
     - Moonfin: `https://github.com/Moonfin-Client/Moonfin-Core/releases/latest`
     - qBitController: `https://github.com/Bartuzen/qBitController/releases/latest`
  3. Install on each target serial:
     ```powershell
     adb -s <SERIAL> install -r <moonfin.apk>
     adb -s <SERIAL> install -r <qbitcontroller.apk>
     ```
- **If using Play Store / manual install**:
  Give the user these direct links (or display QR codes in Chrome):
  - Moonfin: `https://play.google.com/store/apps/details?id=org.moonfin.androidtv` or `https://github.com/Moonfin-Client/Moonfin-Core/releases/latest`
  - qBitController: `https://play.google.com/store/apps/details?id=dev.bartuzen.qbitcontroller` or `https://github.com/Bartuzen/qBitController/releases/latest`

---

### Phase 3: Setup Jellyfin (Movies, Series, Photos, etc.)
1. Ensure Jellyfin Server is running (start it from Start Menu if not running as a service) and verify `http://localhost:8096` responds.
2. Open `http://localhost:8096` in **Claude in Chrome**.
3. Walk through the Jellyfin Setup Wizard:
   - Select preferred display language.
   - On the **Create Admin User** screen, **pause and let the user type their username & password directly in Chrome**.
   - On **Media Libraries**, click **Add Media Library** for every folder the user provided in Phase 0, matching the right content type (`Movies`, `Shows`, `Photos`, `Music`, `Home videos and photos`).
   - Select preferred metadata language/country.
   - On **Remote Access**, keep **"Allow remote connections to this server"** unchecked if the user wants LAN-only access (or follow their preference).
   - Finish the wizard and sign in.
4. Now that the admin account exists, add the LAN-only Windows Firewall rule for Jellyfin (requires Admin; repeatable and reversible):
   ```powershell
   $ErrorActionPreference = "Stop"
   Remove-NetFirewallRule -DisplayName "Jellyfin Server (LAN Only)" -ErrorAction SilentlyContinue
   New-NetFirewallRule -DisplayName "Jellyfin Server (LAN Only)" -Direction Inbound -Protocol TCP -LocalPort 8096 -Profile Private -RemoteAddress LocalSubnet -Action Allow
   # Rollback: Remove-NetFirewallRule -DisplayName "Jellyfin Server (LAN Only)" -ErrorAction SilentlyContinue
   ```
5. Trigger a library scan (`Dashboard -> Libraries -> Scan All Libraries`) and confirm `http://<RESERVED_LAN_IP>:8096` is reachable.

---

### Phase 4: Setup qBittorrent (LAN-Only WebUI + Settings + Search Plugins & Saved Searches)
Requires **qBittorrent 5.3.0 or newer** (older versions read `[Preferences] WebUI\...` and ignore `[WebUI]`). If upgrading an existing pre-5.3 installation, open qBittorrent 5.3+ once and close it cleanly so it migrates its config before running the script.

1. Read `qbittorrent-export.json` in this setup kit folder (along with `search-plugins/fitgirl_repacks.py`, `fitgirl_repacks.ico`, `snowfl.py`, `snowfl.ico`).
2. Make sure qBittorrent is **closed cleanly**: ask the user to close it via `File -> Exit` (or tray icon -> Exit) and wait until `Get-Process -Name qbittorrent -ErrorAction SilentlyContinue` returns nothing. Do not force-kill with `Stop-Process` unless the user explicitly approves.
3. Apply the export bundle using the bundled helper script (it merges only the kit's keys into an existing `qBittorrent.ini`, preserving other settings and passwords):
   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
   & .\apply-qbittorrent-export.ps1 `
     -ExportJson .\qbittorrent-export.json `
     -PluginsDir .\search-plugins `
     -ReservedLanIp "<RESERVED_LAN_IP>" `
     -WebUiPort <WEBUI_PORT> `
     -WebUiUsername "<WEBUI_USERNAME>" `
     -DefaultSavePath "<DEFAULT_SAVE_PATH>" `
     -TorrentBackupDir "<TORRENT_BACKUP_DIR>" `
     -ImportSearchHistory   # omit this flag if the user does not want saved search history imported
   ```
   (Pass `-TorrentBackupDir ""` or omit `-TorrentBackupDir` if the user chose no backup folder.)
   Verify that `Address=<RESERVED_LAN_IP>` and `UseUPnP=false` are set under `[WebUI]`, and `Search\SearchEnabled=true` is set under `[Preferences]` in `%APPDATA%\qBittorrent\qBittorrent.ini`.
4. Launch qBittorrent and use **Claude Computer Use**:
   - Open `Tools -> Options -> Web UI`.
   - Confirm IP address is `<RESERVED_LAN_IP>`, Port is `<WEBUI_PORT>`, UPnP is **unchecked**, and Username is `<WEBUI_USERNAME>`.
   - **Pause and ask the user** to type their chosen WebUI password into the Password field, then click **OK** (this lets qBittorrent generate a proper PBKDF2 hash).
   - Switch to the **Search** tab (enable `View -> Search Engine` if not visible), click **Search plugins...**, and click **Check for updates** (required so qBittorrent downloads the official built-in engines: `eztv`, `jackett`, `limetorrents`, `piratebay`, `solidtorrents`, `torlock`, `torrentproject`, `torrentscsv`). Confirm those built-in engines plus `fitgirl_repacks` and `snowfl` appear and are enabled. Note that `jackett` requires a separate Jackett server and can be disabled if unused.
5. Open `http://<RESERVED_LAN_IP>:<WEBUI_PORT>` in **Claude in Chrome** and confirm the WebUI login page loads and works over the LAN IP.

---

### Phase 5: Setup Moonfin (Per User's Preferences)
1. Launch **Moonfin** on Windows and use **Claude Computer Use**:
   - Add the Jellyfin server URL: `http://<RESERVED_LAN_IP>:8096`.
   - **Pause and let the user sign in** with their Jellyfin username and password directly in Moonfin.
   - Open Moonfin **Settings** and apply every preference the user gave in Phase 0 (interface layout/style, theme, desktop UI scale, poster sizes, home rows / hide watched, media bar/preview mode, preferred audio & subtitle languages/mode, optional Seerr/gamepad settings).
   - Return to Home and verify the user's Jellyfin libraries render cleanly.

---

### Phase 6: Setup DeskDeck + HTTPS CA Certificate (Windows & Android)
DeskDeck also ships with its own detailed agent runbook at `skills\deskdeck-install\SKILL.md` inside the cloned repository.

**No certificate on the phones (optional):** some banking apps refuse to run when a custom CA certificate is installed. If that affects the user, or they prefer it, ask for a free DuckDNS name and follow **No certificate on the phone** in DeskDeck's `README.md` (installs the `Caddy` Windows service on TCP `443` and sets `"publicDomain": "<name>.duckdns.org"` under `"server"` in `config.json`). Then skip steps 3, 4 and 5, skip step 8 Option B (no `:8420` setup sheet or `deskdeck-ca.crt` install), skip `-OpenCertSettings` in step 8 Option A, and use `https://deskdeck.<name>.duckdns.org` instead of `nip.io:8443` everywhere below (ports `8420` and `8443` stop working from the phone once `server.publicDomain` is set).

1. Clone DeskDeck into `<DESKDECK_DIR>` (default `C:\DeskDeck`), restrict `<DESKDECK_DIR>` with `icacls` immediately so other local Windows accounts cannot modify `server.js` or read/write secret files (`config.json`, `auth.json`, `passkeys.json`, `certs\`), and initialize `config.json` (if running `icacls` in an Administrator PowerShell under a different account, replace `${env:USERNAME}` with your real Windows username):
   ```powershell
   git clone https://github.com/raghavsatyadev/DeskDeck.git "<DESKDECK_DIR>"
   if ($LASTEXITCODE -ne 0) { throw "Clone failed or <DESKDECK_DIR> already exists; ask the user before continuing" }
   icacls "<DESKDECK_DIR>" /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "${env:USERNAME}:(OI)(CI)M"
   if ($LASTEXITCODE -ne 0) { throw "icacls failed on <DESKDECK_DIR>; fix permissions before creating secrets" }
   cd "<DESKDECK_DIR>"
   if (!(Test-Path -LiteralPath .\config.json)) { Copy-Item .\config.example.json .\config.json }
   ```
   - **Security note:** The directory-level ACL strips inherited `Authenticated Users` access while keeping `<DESKDECK_DIR>` editable by your Windows user account (and AI agents running as your user) rather than locked down to Administrators only. All files created next (`config.json`, `certs\`, `auth.json`, `passkeys.json`) inherit this restricted ACL at creation time and keep it across atomic renames. Because DeskDeck's startup task runs with elevated rights (`SYSTEM`), **any program running as your Windows user account can change code in `<DESKDECK_DIR>` that runs with elevated rights.**
2. Build the native Windows helper (`win\DeskHelper.exe`, uses built-in .NET Framework `csc.exe`):
   ```powershell
   npm.cmd run build:helper
   ```
3. Generate DeskDeck's **machine-local**, name-constrained Root CA (`certs\deskdeck-ca.crt` + `certs\deskdeck-ca.key`) and HTTPS server certificate (`certs\server.crt`) bound to **this PC's own** `<RESERVED_LAN_IP>` (`certs\` and its private keys inherit the restricted ACL set on `<DESKDECK_DIR>` in step 1):
   ```powershell
   npm.cmd run setup:certs -- -WifiIp "<RESERVED_LAN_IP>"
   ```
   This creates HTTPS certs for `https://deskdeck.<DASHED_LAN_IP>.nip.io:8443` and `https://<COMPUTERNAME>.local:8443` (where `<DASHED_LAN_IP>` replaces `.` with `-`, e.g. `192-168-1-50`).
   - *Note*: No static certificate is shipped in the repo (`certs/` is gitignored) because every PC has a different LAN IP and a shared Root CA private key would be unsafe. If the PC's LAN IP ever changes later, re-running `npm.cmd run setup:certs` re-signs `server.crt` using the same local Root CA so phones do not need to reinstall the CA. The Root CA is name-constrained to `nip.io`, `.local`, `localhost`, `192.168.0.0/16`, `10.0.0.0/8`, `172.16.0.0/12`, and `127.0.0.0/8`. Run `setup-certs.ps1` without `2>&1` under `$ErrorActionPreference = "Stop"` (OpenSSL writes normal keygen progress dots to stderr).
4. **Install the DeskDeck Root CA certificate on Windows** (requires Administrator PowerShell so Windows/Chrome/Edge trust DeskDeck HTTPS + Passkeys with zero cert warnings):
   ```powershell
   Import-Certificate -FilePath "<DESKDECK_DIR>\certs\deskdeck-ca.crt" -CertStoreLocation "Cert:\LocalMachine\Root"
   ```
   Verify installation:
   ```powershell
   Get-ChildItem Cert:\LocalMachine\Root | Where-Object { $_.Subject -eq 'CN=DeskDeck' }
   ```
5. Create DeskDeck's private-LAN Windows Firewall rules (TCP `8420` HTTP + TCP `8443` HTTPS, `Profile=Private`, `RemoteAddress=LocalSubnet` for Wi-Fi or Ethernet, requires Admin):
   ```powershell
   $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"<DESKDECK_DIR>\scripts\setup-firewall.ps1`""
   if ($p.ExitCode -ne 0) { throw "setup-firewall.ps1 failed with exit code $($p.ExitCode)" }
   ```
6. **Set DeskDeck login credentials**: Pause and ask the user to run this command directly in their PowerShell window (works on Windows PowerShell 5.1+ with UTF-8 passwords; pipes via `--stdin` so the password never enters chat or shell history; minimum 8 characters):
   ```powershell
   $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
   $p = Read-Host -AsSecureString "DeskDeck password"
   [Net.NetworkCredential]::new('', $p).Password | npm.cmd run set-auth -- <DESKDECK_USERNAME> --stdin
   Remove-Variable p
   ```
   Also wire any requested apps (e.g., Moonfin, qBittorrent, Chrome) into `config.json` using `npm.cmd run apps -- add ...` or editing `config.json`, and configure `users` permissions per the user's Phase 0 preferences.
7. Enable silent auto-start on Windows boot (if requested, requires Admin) and start DeskDeck:
   ```powershell
   $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"<DESKDECK_DIR>\scripts\install-startup.ps1`""
   if ($p.ExitCode -ne 0) { throw "install-startup.ps1 failed with exit code $($p.ExitCode)" }
   ```
   Verify `https://deskdeck.<DASHED_LAN_IP>.nip.io:8443` (or `https://localhost:8443`) loads cleanly in Chrome with a trusted HTTPS connection. On the DuckDNS path, verify `https://deskdeck.<name>.duckdns.org` instead (ports `8420` and `8443` stop working from the phone once `server.publicDomain` is set).
8. **Install the DeskDeck Root CA certificate & standalone PWA on every Android phone**:
   - **Option A — Over ADB (USB or Wireless Debugging)**:
     *(On the DuckDNS path, skip steps 1–2 below for CA installation; run only `npm.cmd run install:android -- -Device <SERIAL-OR-IP> -OpenBrowser` — `install:android` skips CA steps when `server.publicDomain` is enabled — or open `https://deskdeck.<name>.duckdns.org` directly in Chrome.)*
     1. Run DeskDeck's Android installer helper to verify phone-to-PC Wi-Fi reachability (`8420` & `8443`), push `deskdeck-ca.crt` to `/sdcard/Download/deskdeck-ca.crt`, and open Security Settings on the phone:
        ```powershell
        npm.cmd run install:android -- -Device <SERIAL-OR-IP> -OpenCertSettings
        ```
     2. Install the CA certificate in Android Settings (see paths below; the user confirms their phone PIN / Face / Fingerprint once), then open the trusted HTTPS domain in Chrome:
        ```powershell
        npm.cmd run install:android -- -Device <SERIAL-OR-IP> -OpenBrowser
        ```
   - **Option B — Without ADB (Built-in HTTP Setup Sheet, local CA path only — skip on the DuckDNS path)**:
     1. Open `http://<RESERVED_LAN_IP>:8420` in Chrome on the phone (same Wi-Fi).
     2. Tap **Install HTTPS certificate & app** on the login screen, then tap **1. Download `deskdeck-ca.crt`** (tap **Keep** if Chrome prompts).
     3. Install the downloaded CA certificate in Android Settings:
        - **Stock Android / Pixel**: **Settings -> Security & privacy -> More security & privacy -> Encryption & credentials -> Install a certificate -> CA certificate -> Install anyway -> select `deskdeck-ca.crt`**.
        - **Xiaomi / HyperOS / Samsung One UI**: **Settings -> search `CA certificate`** (or **Security and privacy -> Other security settings -> Install from device storage -> CA certificate**) **-> Install anyway -> select `deskdeck-ca.crt`**.
        - **Unlisted brands (Vivo, OPPO, OnePlus, Realme, Motorola, etc.)**: complete setup using Settings search (`CA certificate`) and record the exact menu path that worked. Once verified, ask the user before filing a GitHub issue on `https://github.com/raghavsatyadev/DeskDeck/issues/new` with only the device brand/model, OS/skin version, and exact Settings path (never include personal IPs, credentials, or cert files).
     4. Return to Chrome and tap **Open Trusted HTTPS Deck** (`https://deskdeck.<DASHED_LAN_IP>.nip.io:8443`) right inside the DeskDeck sheet.
   - **Finish PWA & Passkey install in Chrome**:
     Confirm `https://deskdeck.<DASHED_LAN_IP>.nip.io:8443` (or `https://deskdeck.<name>.duckdns.org` on the DuckDNS path) loads securely (`HTTPS · <RESERVED_LAN_IP>`), tap **Menu (⋮) -> Install and create shortcut** (or **Add to Home screen**) **-> Install**, sign in once, and optionally tap **PC Controls -> Enable Face / Fingerprint** to register a Passkey.

---

### Phase 7: Final Verification & Android Connection Card
Run a final verification check and present a clean summary to the user:
1. Confirm static IP reservation (`<RESERVED_LAN_IP>`) is active.
2. Confirm Jellyfin responds at `http://<RESERVED_LAN_IP>:8096`.
3. Confirm qBittorrent WebUI responds at `http://<RESERVED_LAN_IP>:<WEBUI_PORT>`, `UseUPnP=false`, Windows Firewall rule is `Private / LocalSubnet`, and list any WebUI block rules (`qBittorrent WebUI (Block Internet)` / `qBittorrent WebUI (Block Public)`).
4. Confirm qBittorrent Search tab + plugins (`fitgirl_repacks`, `snowfl`, built-ins) work with Python.
5. Confirm Moonfin desktop is signed in and configured.
6. Confirm DeskDeck is running. On the local CA path, confirm `CN=DeskDeck` Root CA is trusted on Windows (`Cert:\LocalMachine\Root`), `Get-NetFirewallRule -DisplayName "DeskDeck LAN*"` shows the `8420`/`8443` rules, and `https://deskdeck.<DASHED_LAN_IP>.nip.io:8443` responds over HTTPS. On the DuckDNS path, skip `CN=DeskDeck` and `DeskDeck LAN*`; instead confirm the `Caddy` Windows service is running, `Get-NetFirewallRule -DisplayName "Caddy LAN HTTPS (443)"` allows TCP `443` on `Private / LocalSubnet`, and `https://deskdeck.<name>.duckdns.org` responds over HTTPS.
7. Print a **Phone Connection Card** for the user's Android phones (connected to the same Wi-Fi):
   - **Moonfin Server URL**: `http://<RESERVED_LAN_IP>:8096`
   - **qBitController Server**: Host `<RESERVED_LAN_IP>`, Port `<WEBUI_PORT>`, Protocol `HTTP`, Username `<WEBUI_USERNAME>` (enter password on phone).
   - **DeskDeck First-Time Setup (local CA path only)**: `http://<RESERVED_LAN_IP>:8420` -> tap **Install HTTPS certificate & app** to download `deskdeck-ca.crt`, trust it once in Settings, and jump to HTTPS. *(Omit on the DuckDNS path — port `8420` stops working from the phone once `server.publicDomain` is set.)*
   - **DeskDeck App URL (HTTPS PWA)**: `https://deskdeck.<DASHED_LAN_IP>.nip.io:8443` on the local CA path, or `https://deskdeck.<name>.duckdns.org` on the DuckDNS path *(do not share `nip.io:8443` when `server.publicDomain` is set)* — tap **Menu (⋮) -> Install and create shortcut -> Install** in Chrome.
```
