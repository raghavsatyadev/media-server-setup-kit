# Home Media Server Setup Kit (Windows + Android)

An agent-ready setup kit to configure a local-network media and utility stack on a Windows PC (and Android phones) using Claude (Computer Use + Claude in Chrome) or Codex.

## Software included

| Software | Platform | Official Links |
| --- | --- | --- |
| **Jellyfin Server** | Windows | [Website](https://jellyfin.org/) · [Windows Downloads](https://jellyfin.org/downloads/windows) · [GitHub](https://github.com/jellyfin/jellyfin) |
| **Moonfin** | Windows & Android | [GitHub Releases (Windows & APK)](https://github.com/Moonfin-Client/Moonfin-Core/releases) · [GitHub Repo](https://github.com/Moonfin-Client/Moonfin-Core) |
| **qBittorrent** | Windows | [Website & Downloads](https://www.qbittorrent.org/download) · [GitHub](https://github.com/qbittorrent/qBittorrent) |
| **qBitController** | Android | [Google Play](https://play.google.com/store/apps/details?id=com.bartuzen.qbitcontroller) · [GitHub Releases](https://github.com/Bartuzen/qBitController/releases) |
| **DeskDeck** | Windows + Mobile PWA | [GitHub](https://github.com/raghavsatyadev/DeskDeck) |
| **Python 3** *(for qBittorrent Search)* | Windows | [python.org](https://www.python.org/downloads/windows/) |
| **Node.js LTS** *(for DeskDeck)* | Windows | [nodejs.org](https://nodejs.org/) |
| **Git for Windows** *(for DeskDeck + OpenSSL)* | Windows | [git-scm.com](https://git-scm.com/download/win) |

Bundled custom qBittorrent search plugins in `search-plugins/`:
- `fitgirl_repacks.py` (v3.3)
- `snowfl.py` (v2.1 — [ChocoTonic/snowfl](https://github.com/ChocoTonic/snowfl))

## What this sets up

1. **Static local IP reservation** on your router (by MAC address)
2. **[Jellyfin Server](https://jellyfin.org/)** for your Movies, TV Series, Photos, and Music folders
3. **[Moonfin](https://github.com/Moonfin-Client/Moonfin-Core)** on Windows and Android phones, configured to your preferences
4. **[qBittorrent](https://www.qbittorrent.org/)** with LAN-only WebUI (no UPnP, Private/LocalSubnet firewall rule), Python 3, built-in search engines, and bundled custom plugins (`fitgirl_repacks`, `snowfl`) — plus **[qBitController](https://github.com/Bartuzen/qBitController)** on Android
5. **[DeskDeck](https://github.com/raghavsatyadev/DeskDeck)** with local HTTPS Root CA certificate installed on both Windows and Android phones

No passwords or secrets are included in this repo. The agent pauses and lets you type credentials directly into the router, Jellyfin, qBittorrent, Moonfin, and DeskDeck.

## How to use

1. Clone this repo or download it as a ZIP and unzip it on the target Windows PC:
   ```powershell
   git clone https://github.com/raghavsatyadev/media-server-setup-kit.git
   cd media-server-setup-kit
   ```
2. Open **Claude** (with Computer Use + Claude in Chrome enabled) or **Codex** in this folder.
3. Send this short prompt (no need to copy-paste the whole guide):
   ```
   Read SETUP.md in this folder and complete all phases step by step.
   ```
4. Answer the initial intake questions, and enter passwords directly when the agent pauses at login screens.

## Files

- [`SETUP.md`](SETUP.md) — Complete 7-phase setup guide for the AI agent
- [`qbittorrent-export.json`](qbittorrent-export.json) — Sanitized qBittorrent settings and search plugin manifest
- [`apply-qbittorrent-export.ps1`](apply-qbittorrent-export.ps1) — PowerShell script to write `qBittorrent.ini` and install bundled search plugins
- [`search-plugins/`](search-plugins/) — Bundled custom qBittorrent search plugins (`fitgirl_repacks`, `snowfl`)
