"""Read-only hygiene scan: no personal absolute paths, credentials, keys or private IPs in kit files.

Run from the project root: python -I -B .testbench/checks/check_secret_hygiene.py
"""
import os
import re
import sys

SKIP_DIRS = {'.git', '.testbench', 'tmp', '__pycache__'}
SKIP_EXT = {'.ico', '.png', '.jpg', '.pyc', '.zip'}

RULES = [
    ('personal Windows profile path', re.compile(r'[A-Za-z]:\\Users\\', re.I)),
    ('personal POSIX home path', re.compile(r'(?<![\w.])/(?:home|Users)/[A-Za-z0-9_.-]+/')),
    ('private key block', re.compile(r'-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----')),
    ('provider token', re.compile(r'\b(?:ghp_|github_pat_|sk-[A-Za-z0-9]|AKIA)[A-Za-z0-9_]{12,}')),
    ('credential assignment', re.compile(
        r'(?i)\b(?:password|passwd|api[_-]?key|client_secret)\s*[=:]\s*(?!\w+\s*\()[\'"]?[A-Za-z0-9/+_\-]{8,}')),
]
# Private LAN IPs are allowed only as documentation examples in markdown / JSON parameter text.
PRIVATE_IP = re.compile(r'\b(?:192\.168|10\.\d+|172\.(?:1[6-9]|2\d|3[01]))\.\d+\.\d+\b')
IP_FREE_EXT = {'.ps1', '.py', '.sh', '.yml', '.yaml'}


def files():
    for dirpath, dirnames, filenames in os.walk('.'):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if os.path.splitext(name)[1].lower() in SKIP_EXT:
                continue
            yield os.path.join(dirpath, name)


def main():
    hits = []
    scanned = 0
    for path in files():
        try:
            text = open(path, encoding='utf-8-sig').read()
        except UnicodeDecodeError:
            continue
        scanned += 1
        for lineno, line in enumerate(text.splitlines(), 1):
            for label, pattern in RULES:
                if pattern.search(line):
                    hits.append(f'{path}:{lineno}: {label}')
            if os.path.splitext(path)[1].lower() in IP_FREE_EXT and PRIVATE_IP.search(line):
                hits.append(f'{path}:{lineno}: private LAN IP in code/config')

    if hits:
        print(f'FAIL: {len(hits)} hygiene finding(s):')
        for h in hits:
            print('  ' + h)
        sys.exit(1)
    print(f'OK: scanned {scanned} text files; no personal paths, credentials, keys, or private IPs in code/config')


if __name__ == '__main__':
    main()
