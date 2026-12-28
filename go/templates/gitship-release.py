#!/usr/bin/env python3
"""Publishes a GitHub release for the tag that started the workflow. Created by gitship; settings come from .gitship.json.

1. the tagged commit must be on the main branch
2. the version files must say the same version as the tag
3. release notes: the CHANGELOG.md section of this version (or GitHub's generated notes)
4. optional build ("build": {"command": "...{version}...", "artifacts": ["dist/*"]})
5. gh release create
"""
import glob
import json
import os
import re
import subprocess
import sys


def run(cmd, shell=False):
    print('$', cmd if shell else ' '.join(cmd), flush=True)
    subprocess.run(cmd, shell=shell, check=True)


def stop(message):
    print('::error::' + message)
    sys.exit(message)


cfg = json.load(open('.gitship.json', encoding='utf-8'))
prefix = cfg.get('tagPrefix', 'v')
branch = cfg.get('branch', 'main')
tag = os.environ['GITHUB_REF_NAME']
sha = os.environ['GITHUB_SHA']
if not tag.startswith(prefix):
    stop('The tag %s does not start with "%s" (tagPrefix in .gitship.json).' % (tag, prefix))
version = tag[len(prefix):]

# 1. on the main branch
run(['git', 'fetch', 'origin', branch])
if subprocess.run(['git', 'merge-base', '--is-ancestor', sha, 'origin/' + branch]).returncode != 0:
    stop('The tagged commit is not on %s. Tag a commit that is on %s.' % (branch, branch))

# 2. versions agree
for item in cfg.get('versionFiles', []):
    text = open(item['path'], encoding='utf-8').read()
    found = re.search(item['pattern'], text, re.M)
    if not found or found.group(1) != version:
        stop('%s says %s but the tag is %s. Use "gitship release" so they always agree.' % (
            item['path'], found.group(1) if found else '(no version found)', tag))

# 3. release notes
notes = ['--generate-notes']
if cfg.get('changelog', True) and os.path.exists('CHANGELOG.md'):
    section, inside = [], False
    for line in open('CHANGELOG.md', encoding='utf-8').read().splitlines():
        if line.rstrip() == '## ' + version:
            inside = True
            continue
        if inside and line.startswith('## '):
            break
        if inside:
            section.append(line)
    text = '\n'.join(section).strip()
    if text:
        open('notes.md', 'w', encoding='utf-8').write(text + '\n')
        notes = ['--notes-file', 'notes.md']

# 4. build
build = cfg.get('build') or {}
if build.get('command'):
    run(build['command'].replace('{version}', version), shell=True)
files = []
for pattern in build.get('artifacts', []):
    files += sorted(glob.glob(pattern))
if build.get('artifacts') and not files:
    stop('The build produced no files matching %s.' % build['artifacts'])

# 5. publish
name = os.environ.get('GITHUB_REPOSITORY', 'release').split('/')[-1]
run(['gh', 'release', 'create', tag] + files + ['--title', '%s %s' % (name, version)] + notes + ['--verify-tag'])
