#!/usr/bin/env python3
"""Export checked-in dependency inventories and optional resolved Pub edges."""
import argparse
import csv
import json
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path


def write_csv(out, name, header, rows):
    with (out / name).open('w', newline='', encoding='utf-8') as f:
        writer = csv.writer(f)
        writer.writerow(header)
        writer.writerows(rows)


def inventory(root, out, resolve_pub=False):
    out.mkdir(parents=True, exist_ok=True)
    pub = []
    lock = (root / 'pubspec.lock').read_text(encoding='utf-8')
    for m in re.finditer(r'^  ([\w-]+):\s*\n(.*?)(?=^  [\w-]+:\s*\n|^sdks:|\Z)', lock, re.M | re.S):
        def field(key):
            x = re.search(r'^    ' + key + r':\s*(.*)$', m.group(2), re.M)
            return x.group(1).strip().strip('"\'') if x else ''
        pub.append((m.group(1), field('version'), field('dependency'), field('source')))
    write_csv(out, 'dart-packages.csv', ['package', 'version', 'classification', 'source'], pub)
    components, artifacts = [], []
    for node in ET.parse(root / 'android/gradle/verification-metadata.xml').getroot().iter():
        if node.tag.split('}')[-1] != 'component':
            continue
        coord = tuple(node.get(k, '') for k in ('group', 'name', 'version'))
        components.append(coord)
        for art in node:
            if art.tag.split('}')[-1] == 'artifact':
                for chk in art:
                    artifacts.append((*coord, art.get('name', ''), chk.tag.split('}')[-1], chk.get('value', ''), chk.get('origin', '')))
    write_csv(out, 'android-verification-components.csv', ['group', 'artifact', 'version'], components)
    write_csv(out, 'android-verification-artifacts.csv', ['group', 'artifact', 'version', 'file', 'verification_type', 'value', 'origin'], artifacts)
    locks = []
    for f in sorted(root.rglob('gradle.lockfile')):
        if any(x in f.relative_to(root).parts for x in ('.git', '.gradle', 'build', '.dart_tool')):
            continue
        for line in f.read_text(encoding='utf-8').splitlines():
            if not line or line.startswith('#') or line.startswith('empty='):
                continue
            coord, sep, configs = line.partition('=')
            if sep:
                locks.extend((str(f.relative_to(root)), coord, c) for c in configs.split(','))
    write_csv(out, 'gradle-locked-configurations.csv', ['lockfile', 'coordinate', 'configuration'], locks)
    imports = []
    for base in ('lib', 'android/app/src', 'ios/Runner', 'ios/ScanShare', 'ios/RunnerTests', 'test', 'integration_test', 'third_party/image_picker_android'):
        for f in sorted((root / base).rglob('*')):
            if not f.is_file() or f.suffix not in ('.dart', '.kt', '.java', '.swift') or any(x in f.relative_to(root).parts for x in ('build', '.dart_tool', '.gradle')):
                continue
            for n, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
                pattern = r'\s*(import|export)\s+["\']([^"\']+)["\']' if f.suffix == '.dart' else r'\s*(import)\s+(?:static\s+)?([^;\s]+)'
                m = re.match(pattern, line)
                if m:
                    imports.append((str(f.relative_to(root)), n, *m.groups()))
    write_csv(out, 'source-import-edges.csv', ['file', 'line', 'kind', 'target'], imports)
    for f in root.glob('ios/**/Package.resolved'):
        (out / ('swift-' + str(f.relative_to(root)).replace('/', '_'))).write_bytes(f.read_bytes())
    if resolve_pub:
        result = subprocess.run(['flutter', 'pub', 'deps', '--json'], cwd=root, check=True, capture_output=True, text=True)
        data = json.loads(result.stdout)
        (out / 'dart-resolved-graph.json').write_text(json.dumps(data, indent=2), encoding='utf-8')
        edges = [(p['name'], p.get('version', ''), dep) for p in data.get('packages', []) for dep in p.get('dependencies', [])]
        write_csv(out, 'dart-package-edges.csv', ['parent', 'parent_version', 'dependency'], edges)
    print(f'Exported {len(pub)} Dart packages, {len(components)} verification components, {len(locks)} Gradle configuration edges, {len(imports)} source imports/exports.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('checkout', type=Path)
    parser.add_argument('--out', type=Path, default=Path('betaapp-audit'))
    parser.add_argument('--resolve-pub', action='store_true')
    args = parser.parse_args()
    inventory(args.checkout.resolve(), args.out.resolve(), args.resolve_pub)
