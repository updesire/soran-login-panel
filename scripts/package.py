#!/usr/bin/env python3
"""Build a runtime-only archive from tracked repository files."""
import json, pathlib, subprocess, tarfile
root = pathlib.Path(__file__).resolve().parents[1]
config = json.loads((root / 'deployment/component.json').read_text())
blocked = {'.git', '.github', 'deployment', 'scripts', 'tests', 'docs', 'design-system', 'node_modules', 'vendor', 'reports', '.idea', '.vscode'}
allowed = {'.php', '.js', '.css', '.json', '.svg', '.png', '.jpg', '.jpeg', '.gif', '.webp', '.ico', '.woff', '.woff2', '.ttf', '.otf', '.eot', '.mo', '.po', '.pot', '.html', '.htm', '.mp4', '.webm', '.pdf'}
files = []
for raw in subprocess.check_output(['git', 'ls-files', '-z'], cwd=root).split(b'\0'):
    if not raw:
        continue
    rel = pathlib.PurePosixPath(raw.decode())
    if any(part in blocked or (part.startswith('.') and part != '.htaccess') for part in rel.parts):
        continue
    if rel.suffix.lower() not in allowed and rel.name != '.htaccess':
        continue
    if rel.name in {'composer.json', 'package.json', 'package-lock.json'}:
        continue
    path = root / rel
    if path.is_symlink() or not path.is_file() or '..' in rel.parts or '\n' in str(rel):
        raise SystemExit(f'Unsafe runtime path: {rel}')
    files.append((path, str(rel)))
if config['entrypoint'] not in {rel for _, rel in files}:
    raise SystemExit('Required component entrypoint missing')
out = root / '.deploy-build'
out.mkdir(exist_ok=True)
with tarfile.open(out / 'package.tgz', 'w:gz') as archive:
    for path, rel in sorted(files):
        archive.add(path, arcname=rel, recursive=False)
print(f'Packaged {len(files)} runtime files')
