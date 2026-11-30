#!/usr/bin/env python3
"""Create the isolated Harmony dependency profile from the shared mobile app."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'apps/mobile'
TARGET = ROOT / 'apps/mobile_harmony'

def _harmony_override_block(manifest: dict) -> str:
    lines = [
        '  # Harmony-only plugin implementations; Android/iOS keep the original profile.\n'
    ]
    for name, version in manifest.get('compatibility_overrides', {}).items():
        lines.append(f'  {name}: {version}\n')
    for name, path in manifest.get('path_overrides', {}).items():
        lines.append(f'  {name}:\n    path: {path}\n')
    for name, spec in manifest['overrides'].items():
        lines.append(f'  {name}:\n    git:\n      url: {spec["url"]}\n      ref: {spec["ref"]}\n')
        if 'path' in spec:
            lines.append(f'      path: {spec["path"]}\n')
    return ''.join(lines)

def _merge_dependency_overrides(text: str, harmony_block: str) -> str:
    """Keep main-app overrides (e.g. petitparser) and append Harmony forks in-block."""
    match = re.search(r'^dependency_overrides:\n(?:[ \t].*\n|\n)*', text, re.M)
    if match is None:
        if not text.endswith('\n'):
            text += '\n'
        return text + '\ndependency_overrides:\n' + harmony_block
    insert_at = match.end()
    return text[:insert_at] + harmony_block + text[insert_at:]

def prepare():
    TARGET.mkdir(parents=True, exist_ok=True)
    manifest=json.loads((Path(__file__).parent/'plugins.json').read_text(encoding='utf-8'))
    text=(SOURCE/'pubspec.yaml').read_text(encoding='utf-8')
    for name in manifest.get('excluded_dev_dependencies', []):
        text, count = re.subn(rf'^  {re.escape(name)}:[^\n]*\n', '', text, flags=re.M)
        if count != 1:
            raise RuntimeError(f'Expected one single-line dev dependency: {name}')
    text = _merge_dependency_overrides(text, _harmony_override_block(manifest))
    (TARGET/'pubspec.yaml').write_text(text, encoding='utf-8')
    version = re.search(r'^version:\s*([^+\s]+)\+(\d+)', text, re.M)
    if version is None:
        raise RuntimeError('Mobile pubspec has no version')
    app_path = TARGET/'ohos/AppScope/app.json5'
    app = json.loads(app_path.read_text(encoding='utf-8'))
    app['app']['versionName'] = version[1]
    app['app']['versionCode'] = int(version[2])
    app_path.write_text(
        json.dumps(app, ensure_ascii=False, indent=2) + '\n',
        encoding='utf-8',
    )
    for name in ['lib','assets','third_party']:
        link=TARGET/name
        if link.is_symlink():
            if link.readlink()!=Path('../mobile')/name:raise RuntimeError(f'Unexpected link: {name}')
        elif link.is_file() and link.read_text(encoding='utf-8').strip()==f'../mobile/{name}':
            # Git's Windows checkout for a mode-120000 symlink. The real
            # Flutter-OH build runs in the documented macOS worktree.
            continue
        elif link.exists():
            raise RuntimeError(f'Refusing to replace existing {name}')
        else:link.symlink_to(Path('../mobile')/name,target_is_directory=True)
    (TARGET/'analysis_options.yaml').write_text(
        'include: ../mobile/analysis_options.yaml\n', encoding='utf-8'
    )
    print('Prepared Harmony profile sharing lib/assets with mobile; original pubspec untouched')

if __name__=='__main__':prepare()
