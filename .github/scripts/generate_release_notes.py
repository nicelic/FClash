#!/usr/bin/env python3
import datetime
import json
import os
import re
import subprocess
import sys

BEGIN_MARKER = '<!-- flclash:changelog:begin -->'
END_MARKER = '<!-- flclash:changelog:end -->'
JSON_BEGIN_MARKER = '<!-- flclash:changelog:json'
JSON_END_MARKER = '-->'
EMPTY_NOTE = 'Internal improvements only.'
SCHEMA_VERSION = 2

CONVENTIONAL_RE = re.compile(
    r'^(feat|fix|perf|revert)(?:\(([a-z0-9,./_-]+)\))?(!)?:\s*(.+)$'
)
VERSION_TAG_RE = re.compile(r'^v(\d+)\.(\d+)\.(\d+)(?:-pre\.(\d+))?$')
GROUP_ORDER = ('breaking', 'feat', 'fix', 'perf', 'revert')
GROUP_TITLES = {
    'breaking': 'Breaking Changes',
    'feat': 'Features',
    'fix': 'Bug Fixes',
    'perf': 'Performance',
    'revert': 'Reverts',
}


def run_git(args):
    return subprocess.check_output(
        ['git', *args],
        text=True,
        encoding='utf-8',
        errors='replace',
    )


def parse_version_key(tag):
    m = VERSION_TAG_RE.match(tag.strip())
    if not m:
        return None
    major, minor, patch, pre = m.groups()
    return (int(major), int(minor), int(patch), 1 if pre is None else 0, int(pre or 0))


def find_previous_tag(current_tag):
    tags = [line.strip() for line in run_git(['tag', '--list', 'v*']).splitlines() if line.strip()]
    candidates = []
    current_key = parse_version_key(current_tag)
    for tag in tags:
        if tag == current_tag:
            continue
        key = parse_version_key(tag)
        if key is None:
            continue
        if current_key is not None and key >= current_key:
            continue
        if current_key is not None and current_key[3] == 1 and key[3] == 0:
            continue
        candidates.append((key, tag))
    candidates.sort(key=lambda item: item[0], reverse=True)
    for _, tag in candidates:
        rc = subprocess.run(
            ['git', 'merge-base', '--is-ancestor', tag, current_tag],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode
        if rc == 0:
            return tag
    return None


def collect_entries(current_tag):
    previous = find_previous_tag(current_tag)
    rev_range = f'{previous}..{current_tag}' if previous else current_tag
    cmd = ['log', '--no-merges', '-n', '50', '--format=%h%x1f%s', rev_range]
    lines = run_git(cmd).splitlines()

    grouped = {key: [] for key in GROUP_ORDER}
    fallback_items = []
    for line in lines:
        if '\x1f' not in line:
            continue
        short_hash, subject = line.split('\x1f', 1)
        subject = subject.strip()
        if not subject or '[skip ci]' in subject:
            continue
        match = CONVENTIONAL_RE.match(subject)
        if match:
            ctype, scope, breaking, text = match.groups()
            gid = 'breaking' if breaking else ctype
            entry = {'id': short_hash, 'text': text.strip()}
            if scope:
                entry['scope'] = scope
            grouped[gid].append(entry)
        elif not re.match(r'^(chore|docs|style|test|build|ci)(\([^)]*\))?:', subject):
            fallback_items.append({'id': short_hash, 'text': subject})

    groups = []
    for gid in GROUP_ORDER:
        if grouped[gid]:
            groups.append({'type': gid, 'entries': grouped[gid]})
    if not groups and fallback_items:
        groups.append({'type': 'feat', 'entries': fallback_items[:15]})
    return groups


def render_from_version_obj(version_obj):
    lines = [BEGIN_MARKER]
    groups = version_obj.get('groups') or []
    if not groups:
        lines.append(f'- {EMPTY_NOTE}')
    for group in groups:
        gtype = group.get('type', 'feat')
        title = GROUP_TITLES.get(gtype, gtype.title())
        lines.append(f'### {title}')
        for entry in group.get('entries') or []:
            scope = entry.get('scope')
            prefix = f'**{scope}** ' if scope else ''
            lines.append(f"- {prefix}{entry['text']}")
        lines.append('')
    lines.append(END_MARKER)
    lines.append('')
    payload = json.dumps(
        {'schemaVersion': SCHEMA_VERSION, 'versions': [version_obj]},
        ensure_ascii=False,
    ).replace('>', r'\u003e')
    lines.append(JSON_BEGIN_MARKER)
    lines.append(payload)
    lines.append(JSON_END_MARKER)
    return '\n'.join(lines) + '\n'


def existing_changelog_entry(tag):
    path = 'changelog.json'
    if not os.path.isfile(path):
        return None
    with open(path, 'r', encoding='utf-8') as f:
        data = json.load(f)
    for item in data.get('versions') or []:
        if item.get('tag') == tag:
            return item
    return None


def main():
    if len(sys.argv) < 4:
        print('Usage: generate_release_notes.py <tag> <is_stable> <out_path>', file=sys.stderr)
        sys.exit(64)
    tag, is_stable_raw, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
    is_stable = is_stable_raw.lower() == 'true'
    version = tag[1:] if tag.startswith('v') else tag

    entry = existing_changelog_entry(tag)
    if entry is not None:
        content = render_from_version_obj(entry)
    else:
        date_str = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
        version_obj = {
            'version': version,
            'tag': tag,
            'date': date_str,
            'prerelease': not is_stable,
            'groups': collect_entries(tag),
        }
        content = render_from_version_obj(version_obj)

    template_path = '.github/release_template.md'
    if os.path.isfile(template_path):
        with open(template_path, 'r', encoding='utf-8') as f:
            template = f.read()
        repo = os.environ.get('GITHUB_REPOSITORY', 'nicelic/FClash')
        template = template.replace('REPOSITORY', repo).replace('VERSION', version)
        content = content + '\n' + template

    with open(out_path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(content)
    print(f'Wrote release notes for {tag} to {out_path}')


if __name__ == '__main__':
    main()
