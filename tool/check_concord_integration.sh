#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

bom="$(od -An -tx1 -N3 concord-version.txt | tr -d ' \r\n')"
if [[ "${bom}" == 'efbbbf' ]]; then
  echo 'concord-version.txt must not contain a UTF-8 BOM' >&2
  exit 1
fi
version="$(tr -d '\r\n' < concord-version.txt)"
tag_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\+[0-9]+)?$'
if [[ ! "${version}" =~ ${tag_re} ]]; then
  echo "concord-version.txt has invalid version format: ${version}" >&2
  exit 1
fi

for script in .github/scripts/build_concord_android.sh .github/scripts/stage_concord_desktop.sh; do
  test -f "${script}" || { echo "Missing script: ${script}" >&2; exit 1; }
  bash -n "${script}"
  ! grep -q $'\r' "${script}" || { echo "CRLF found in ${script}" >&2; exit 1; }
  script_bom="$(od -An -tx1 -N3 "${script}" | tr -d ' \r\n')"
  if [[ "${script_bom}" == 'efbbbf' ]]; then
    echo "${script} must not contain a UTF-8 BOM" >&2
    exit 1
  fi
done

py_bin=''
for candidate in python3 python; do
  if command -v "${candidate}" >/dev/null 2>&1 && "${candidate}" -c 'import sys' >/dev/null 2>&1; then
    py_bin="${candidate}"
    break
  fi
done
test -n "${py_bin}" || { echo 'Python is required for Concord integration checks' >&2; exit 1; }

remote_flag="${1:-}"
"${py_bin}" - "${version}" "${remote_flag}" <<'PY'
import hashlib
import re
import subprocess
import sys
import time
import urllib.request

version, remote_flag = sys.argv[1:3]

with open('.github/workflows/release.yml', 'r', encoding='utf-8') as f:
    release_text = f.read()
with open('.github/workflows/release-retry.yml', 'r', encoding='utf-8') as f:
    retry_text = f.read()
with open('android/gradle/libs.versions.toml', 'r', encoding='utf-8') as f:
    libs_toml = f.read()

def env_value(name):
    m = re.search(rf"^  {re.escape(name)}:\s*['\"]?([^'\"\r\n]+?)['\"]?\s*$", release_text, re.M)
    if not m:
        print(f'::error::Missing env {name} in .github/workflows/release.yml', file=sys.stderr)
        sys.exit(1)
    return m.group(1).strip()

concord_tag = env_value('CONCORD_TAG')
concord_asset = env_value('CONCORD_ASSET_VERSION')
concord_commit = env_value('CONCORD_COMMIT')
concord_rust = env_value('CONCORD_RUST_VERSION')
concord_go = env_value('CONCORD_GO_VERSION')
concord_ca_bundle = env_value('CONCORD_CA_BUNDLE')
concord_ca_sha = env_value('CONCORD_CA_SHA256')
ndk_version = env_value('NDK_VERSION')
sums_sha = env_value('CONCORD_SHA256SUMS_SHA256')
archive_shas = {
    'x86_64-pc-windows-msvc.zip': env_value('CONCORD_WINDOWS_AMD64_SHA256'),
    'x86_64-unknown-linux-gnu.tar.gz': env_value('CONCORD_LINUX_AMD64_SHA256'),
    'aarch64-apple-darwin.tar.gz': env_value('CONCORD_MACOS_ARM64_SHA256'),
    'x86_64-apple-darwin.tar.gz': env_value('CONCORD_MACOS_AMD64_SHA256'),
}

if concord_tag != version:
    print(f'::error::concord-version.txt ({version}) does not match CONCORD_TAG ({concord_tag})', file=sys.stderr)
    sys.exit(1)
expected_asset = concord_tag.replace('+', '.')
if concord_asset != expected_asset:
    print(f'::error::CONCORD_ASSET_VERSION ({concord_asset}) does not match {expected_asset}', file=sys.stderr)
    sys.exit(1)
if not re.fullmatch(r'[0-9a-f]{40}', concord_commit):
    print(f'::error::CONCORD_COMMIT must be a 40-char lowercase SHA, got: {concord_commit}', file=sys.stderr)
    sys.exit(1)
if not re.fullmatch(r'\d+\.\d+\.\d+', concord_rust):
    print(f'::error::Invalid CONCORD_RUST_VERSION: {concord_rust}', file=sys.stderr)
    sys.exit(1)
if not re.fullmatch(r'\d+\.\d+\.\d+', concord_go):
    print(f'::error::Invalid CONCORD_GO_VERSION: {concord_go}', file=sys.stderr)
    sys.exit(1)
if not re.fullmatch(r'cacert-\d{4}-\d{2}-\d{2}\.pem', concord_ca_bundle):
    print(f'::error::Invalid CONCORD_CA_BUNDLE: {concord_ca_bundle}', file=sys.stderr)
    sys.exit(1)
for label, digest in [('CONCORD_CA_SHA256', concord_ca_sha), ('CONCORD_SHA256SUMS_SHA256', sums_sha), *archive_shas.items()]:
    if not re.fullmatch(r'[0-9a-f]{64}', digest):
        print(f'::error::Invalid SHA256 for {label}: {digest}', file=sys.stderr)
        sys.exit(1)

nm = re.search(r'^ndkVersion\s*=\s*"(\d+)\.', libs_toml, re.M)
if not nm:
    print('::error::Could not read ndkVersion major from android/gradle/libs.versions.toml', file=sys.stderr)
    sys.exit(1)
expected_ndk = f'r{nm.group(1)}'
if ndk_version != expected_ndk:
    print(f'::error::NDK_VERSION ({ndk_version}) does not match android/gradle/libs.versions.toml ({expected_ndk})', file=sys.stderr)
    sys.exit(1)

run_with_retry_match = re.search(
    r'run_with_retry\(\)\s*\{(.*?)^\s*move_single\(\)\s*\{',
    release_text,
    re.S | re.M,
)
if not run_with_retry_match:
    print('::error::Could not locate run_with_retry() block in release.yml', file=sys.stderr)
    sys.exit(1)
run_with_retry_block = run_with_retry_match.group(1)

required_release_markers = (
    'concord-version.txt',
    'Concord binaries are required',
    'Concord core and companion library must both',
    'Missing required Concord',
    'Invalid Concord',
    'No Concord tsnet library',
    'Concord notices are required',
)
for marker in required_release_markers:
    if marker not in run_with_retry_block:
        print(f'::error::Missing Concord deterministic marker in release.yml run_with_retry(): {marker}', file=sys.stderr)
        sys.exit(1)

retry_patterns_match = re.search(
    r'deterministic_patterns\s*=\s*\((.*?)\)',
    retry_text,
    re.S,
)
if not retry_patterns_match:
    print('::error::Could not locate deterministic_patterns in release-retry.yml', file=sys.stderr)
    sys.exit(1)
retry_patterns_block = retry_patterns_match.group(1)

required_retry_markers = (
    'concord-version.txt',
    'Concord binaries are required',
    'Concord core and companion library must both',
    'Missing required Concord',
    'Invalid Concord',
    'No Concord tsnet library',
    'Concord notices are required',
    'the Tailscale library was not built',
    'Concord CC wrapper path must not contain whitespace',
    'Missing NDK clang compiler',
    'llvm-readelf not found',
    'Official Concord tag not found',
    'CONCORD_COMMIT must be',
    'CONCORD_GO is not executable',
    'CONCORD_GO version mismatch',
    'Expected 1 checksum line for',
    'dist.json ',
    'has no arm64 slice',
    'has no x86_64 slice',
    'CONCORD_LICENSE',
    'CONCORD_THIRD_PARTY_NOTICES.md',
)
for marker in required_retry_markers:
    if marker not in retry_patterns_block:
        print(f'::error::Missing Concord deterministic marker in release-retry.yml deterministic_patterns: {marker}', file=sys.stderr)
        sys.exit(1)

if remote_flag == '--remote':
    concord_url = 'https://github.com/concord-net/concord.git'
    refs_out = None
    for attempt in range(1, 4):
        try:
            refs_out = subprocess.check_output(
                ['git', 'ls-remote', concord_url, f'refs/tags/{concord_tag}^{{}}', f'refs/tags/{concord_tag}'],
                text=True,
                encoding='utf-8',
                timeout=30,
            )
            break
        except (subprocess.SubprocessError, OSError) as exc:
            if attempt == 3:
                print(f'::error::Failed to query official Concord tag {concord_tag}: {exc}', file=sys.stderr)
                sys.exit(1)
            time.sleep(attempt * 3)
    ref_map = {}
    for line in refs_out.splitlines():
        parts = line.split('\t', 1)
        if len(parts) == 2:
            ref_map[parts[1]] = parts[0]
    remote_commit = ref_map.get(f'refs/tags/{concord_tag}^{{}}') or ref_map.get(f'refs/tags/{concord_tag}')
    if not remote_commit:
        print(f'::error::Official Concord tag not found: {concord_tag}', file=sys.stderr)
        sys.exit(1)
    if remote_commit != concord_commit:
        print(f'::error::CONCORD_COMMIT ({concord_commit}) does not match {concord_tag} ({remote_commit})', file=sys.stderr)
        sys.exit(1)

    tag_encoded = concord_tag.replace('+', '%2B')
    sums_url = f'https://github.com/concord-net/concord/releases/download/{tag_encoded}/SHA256SUMS'
    raw_sums = None
    for attempt in range(1, 4):
        try:
            with urllib.request.urlopen(sums_url, timeout=30) as resp:
                raw_sums = resp.read()
            break
        except OSError as exc:
            if attempt == 3:
                print(f'::error::Failed to download Concord SHA256SUMS: {exc}', file=sys.stderr)
                sys.exit(1)
            time.sleep(attempt * 3)
    actual_sums_sha = hashlib.sha256(raw_sums).hexdigest()
    if actual_sums_sha != sums_sha:
        print(f'::error::CONCORD_SHA256SUMS_SHA256 mismatch: expected {sums_sha}, got {actual_sums_sha}', file=sys.stderr)
        sys.exit(1)
    sums_map = {}
    for raw_line in raw_sums.decode('utf-8').splitlines():
        if not raw_line:
            continue
        m = re.fullmatch(r'([0-9a-fA-F]{64}) [ *](.+)', raw_line)
        if not m:
            print(f'::error::Invalid checksum line in remote SHA256SUMS: {raw_line}', file=sys.stderr)
            sys.exit(1)
        if m.group(2) in sums_map:
            print(f'::error::Duplicate entry in remote SHA256SUMS: {m.group(2)}', file=sys.stderr)
            sys.exit(1)
        sums_map[m.group(2)] = m.group(1).lower()
    for suffix, pinned_sha in archive_shas.items():
        fname = f'concord-{concord_asset}-{suffix}'
        listed = sums_map.get(fname)
        if listed != pinned_sha:
            print(f'::error::Pinned hash for {fname} ({pinned_sha}) does not match remote SHA256SUMS ({listed})', file=sys.stderr)
            sys.exit(1)

print(f'Concord integration checks passed for {concord_tag}')
PY
