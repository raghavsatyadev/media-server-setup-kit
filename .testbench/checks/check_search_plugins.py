"""Static (AST-only) contract checks for qBittorrent search plugins in search-plugins/.

Nothing is imported or executed, so no network calls can happen and no __pycache__ is written.
Run from the project root: python -I -B .testbench/checks/check_search_plugins.py
"""
import ast
import glob
import json
import os
import sys

NETWORK_CALLS = {'urlopen', 'urlretrieve', 'create_connection', 'connect', 'get', 'post', 'request', 'socket'}
EXPECTED_CLASS_ATTRS = {'url', 'name', 'supported_categories'}


def fail(msg):
    print('FAIL: ' + msg)
    sys.exit(1)


def class_attrs(cls):
    out = {}
    for node in cls.body:
        if isinstance(node, ast.Assign):
            for tgt in node.targets:
                if isinstance(tgt, ast.Name):
                    out[tgt.id] = node.value
    return out


def check_plugin(path):
    tree = ast.parse(open(path, encoding='utf-8').read(), filename=path)

    # Module-level code must not perform calls that touch the network.
    for node in tree.body:
        if isinstance(node, (ast.Import, ast.ImportFrom, ast.ClassDef, ast.FunctionDef)):
            continue
        for sub in ast.walk(node):
            if isinstance(sub, ast.Call):
                func = sub.func
                name = getattr(func, 'attr', getattr(func, 'id', ''))
                if name in NETWORK_CALLS:
                    fail(f'{path}: module-level call to {name}() at line {sub.lineno}')

    plugins = []
    for node in tree.body:
        if not isinstance(node, ast.ClassDef):
            continue
        attrs = class_attrs(node)
        if not EXPECTED_CLASS_ATTRS.issubset(attrs):
            continue
        if not isinstance(attrs['supported_categories'], ast.Dict):
            fail(f'{path}: supported_categories must be a dict literal')
        methods = {m.name: m for m in node.body if isinstance(m, ast.FunctionDef)}
        if 'search' not in methods:
            fail(f'{path}: class {node.name} has no search() method')
        args = [a.arg for a in methods['search'].args.args]
        if args[:3] != ['self', 'what', 'cat']:
            fail(f'{path}: {node.name}.search signature is {args}, expected (self, what, cat)')
        plugins.append(node.name)

    if len(plugins) != 1:
        fail(f'{path}: expected exactly one plugin class, found {plugins}')
    return plugins[0]


def main():
    files = sorted(glob.glob('search-plugins/*.py'))
    if not files:
        fail('no search-plugins/*.py found')

    found = {}
    for path in files:
        found[os.path.basename(path)[:-3]] = check_plugin(path)

    export = json.load(open('qbittorrent-export.json', encoding='utf-8-sig'))
    declared = {p['name'] for p in export['search_plugins']['custom_plugins']}
    if declared != set(found):
        fail(f'export declares {sorted(declared)} but files define {sorted(found)}')
    for plugin in export['search_plugins']['custom_plugins']:
        for bundled in plugin['bundled_files']:
            if not os.path.isfile(bundled):
                fail(f'bundled file missing: {bundled}')

    print('OK: ' + ', '.join(f'{mod}.py -> class {cls}' for mod, cls in sorted(found.items()))
          + ' (AST contract ok, no module-level network calls)')


if __name__ == '__main__':
    main()
