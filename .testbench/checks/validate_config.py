"""Read-only schema and integrity checks for qbittorrent-export.json.

Run from the project root: python -I -B .testbench/checks/validate_config.py
"""
import json
import re
import sys

EXPORT = 'qbittorrent-export.json'
FORMAT = 'ai-agent-qbittorrent-export'
REQUIRED_TOP = [
    '$schema_version', 'format', 'target_paths', 'parameters_to_ask_user',
    'webui_local_wifi_only_policy', 'ini_sections', 'search_plugins', 'search_history',
]
REQUIRED_INI = ['Application', 'BitTorrent', 'Core', 'Preferences']
EXPECTED_CUSTOM = {'fitgirl_repacks', 'snowfl'}


def fail(msg):
    print('FAIL: ' + msg)
    sys.exit(1)


def main():
    raw = open(EXPORT, encoding='utf-8-sig').read()
    d = json.loads(raw)

    missing = [k for k in REQUIRED_TOP if k not in d]
    if missing:
        fail(f'missing top-level keys: {missing}')
    if d['format'] != FORMAT:
        fail(f"unexpected format: {d['format']!r}")

    ini = d['ini_sections']
    if not isinstance(ini, dict) or not ini:
        fail('ini_sections must be a non-empty object')
    for name, section in ini.items():
        if not isinstance(section, dict) or not section:
            fail(f'ini section [{name}] is empty or not an object')
    absent = [s for s in REQUIRED_INI if s not in ini]
    if absent:
        fail(f'missing ini sections: {absent}')
    for name, section in ini.items():
        for key in section:
            if 'assword' in key:
                fail(f'plaintext credential-like key in [{name}]: {key}')

    bt = ini['BitTorrent']
    if bt.get('Session\\DefaultSavePath') != '${DEFAULT_SAVE_PATH}':
        fail('BitTorrent Session\\DefaultSavePath is not the ${DEFAULT_SAVE_PATH} placeholder')

    webui = d['webui_local_wifi_only_policy']
    if webui.get('WebUI\\UseUPnP') is not False:
        fail('WebUI\\UseUPnP must be false (no UPnP exposure)')
    if webui.get('WebUI\\Address') != '${RESERVED_LAN_IP}':
        fail('WebUI\\Address must be the ${RESERVED_LAN_IP} placeholder')
    rule = webui.get('windows_firewall_rule', {})
    if rule.get('remote_address') != 'LocalSubnet' or rule.get('profile') != 'Private':
        fail('firewall rule must be Private profile + LocalSubnet only')

    placeholders = set(re.findall(r'\$\{([A-Z_]+)\}', raw))
    unknown = placeholders - set(d['parameters_to_ask_user'])
    if unknown:
        fail(f'placeholders without a parameters_to_ask_user entry: {sorted(unknown)}')

    sp = d['search_plugins']
    if not isinstance(sp.get('builtin_expected'), list) or not all(isinstance(x, str) for x in sp['builtin_expected']):
        fail('search_plugins.builtin_expected must be a list of strings')
    if not sp['builtin_expected']:
        fail('search_plugins.builtin_expected is empty')
    names = {p.get('name') for p in sp.get('custom_plugins', [])}
    if names != EXPECTED_CUSTOM:
        fail(f'custom_plugins names {sorted(names)} != {sorted(EXPECTED_CUSTOM)}')
    for plugin in sp['custom_plugins']:
        for path in plugin['bundled_files']:
            if not __import__('os').path.isfile(path):
                fail(f"bundled file missing on disk: {path}")

    hist = d['search_history']
    if not isinstance(hist, list) or not all(isinstance(x, str) for x in hist):
        fail('search_history must be a list of strings')

    print(f'OK: {EXPORT} valid - {len(ini)} ini sections, {len(sp["custom_plugins"])} custom plugins, '
          f'{len(sp["builtin_expected"])} builtin engines, {len(hist)} history entries, '
          f'placeholders {sorted(placeholders)}')


if __name__ == '__main__':
    main()
