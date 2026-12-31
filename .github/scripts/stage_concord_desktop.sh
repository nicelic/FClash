#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "::error::Usage: $0 <platform> <arch>" >&2
  exit 1
fi

platform="$1"
arch="$2"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

: "${CONCORD_TAG:?CONCORD_TAG is required}"
: "${CONCORD_ASSET_VERSION:?CONCORD_ASSET_VERSION is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

tag_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\+[0-9]+)?$'
if [[ ! "${CONCORD_TAG}" =~ ${tag_re} ]]; then
  echo "::error::CONCORD_TAG has invalid version format: ${CONCORD_TAG}" >&2
  exit 1
fi
expected_asset="${CONCORD_TAG//+/.}"
if [[ "${CONCORD_ASSET_VERSION}" != "${expected_asset}" ]]; then
  echo "::error::CONCORD_ASSET_VERSION (${CONCORD_ASSET_VERSION}) does not match CONCORD_TAG (${CONCORD_TAG} -> ${expected_asset})" >&2
  exit 1
fi
expected_base_version="${CONCORD_TAG#v}"
expected_base_version="${expected_base_version%%+*}"

require_pin="${CONCORD_REQUIRE_PIN:-0}"
pinned_sums_sha="$(printf '%s' "${CONCORD_SHA256SUMS_SHA256:-}" | tr '[:upper:]' '[:lower:]')"
pinned_archive_sha="$(printf '%s' "${CONCORD_ARCHIVE_SHA256:-}" | tr '[:upper:]' '[:lower:]')"
if [[ "${require_pin}" == '1' ]]; then
  test -n "${pinned_sums_sha}" || { echo "::error::CONCORD_SHA256SUMS_SHA256 is required when CONCORD_REQUIRE_PIN=1" >&2; exit 1; }
  test -n "${pinned_archive_sha}" || { echo "::error::CONCORD_ARCHIVE_SHA256 is required when CONCORD_REQUIRE_PIN=1" >&2; exit 1; }
fi
if [[ -n "${pinned_sums_sha}" && ! "${pinned_sums_sha}" =~ ^[0-9a-f]{64}$ ]]; then
  echo "::error::Invalid CONCORD_SHA256SUMS_SHA256: ${pinned_sums_sha}" >&2
  exit 1
fi
if [[ -n "${pinned_archive_sha}" && ! "${pinned_archive_sha}" =~ ^[0-9a-f]{64}$ ]]; then
  echo "::error::Invalid CONCORD_ARCHIVE_SHA256: ${pinned_archive_sha}" >&2
  exit 1
fi

case "${platform}/${arch}" in
  windows/amd64)
    triple='x86_64-pc-windows-msvc'
    ext='zip'
    core_name='concord.exe'
    tsnet_name='concord_tsnet.dll'
    ;;
  linux/amd64)
    triple='x86_64-unknown-linux-gnu'
    ext='tar.gz'
    core_name='concord'
    tsnet_name='libconcord_tsnet.so'
    ;;
  macos/arm64)
    triple='aarch64-apple-darwin'
    ext='tar.gz'
    core_name='concord'
    tsnet_name='libconcord_tsnet.dylib'
    ;;
  macos/amd64)
    triple='x86_64-apple-darwin'
    ext='tar.gz'
    core_name='concord'
    tsnet_name='libconcord_tsnet.dylib'
    ;;
  *)
    echo "::error::Unsupported Concord desktop target: ${platform}/${arch}" >&2
    exit 1
    ;;
esac

py_bin=''
for candidate in python3 python; do
  if command -v "${candidate}" >/dev/null 2>&1 && "${candidate}" -c 'import sys' >/dev/null 2>&1; then
    py_bin="${candidate}"
    break
  fi
done
if [[ -z "${py_bin}" ]]; then
  echo "::error::Python is required to validate Concord release archives" >&2
  exit 1
fi

archive="concord-${CONCORD_ASSET_VERSION}-${triple}.${ext}"
tag_encoded="${CONCORD_TAG//+/%2B}"
base_url="https://github.com/concord-net/concord/releases/download/${tag_encoded}"
work_dir="$(cd "${RUNNER_TEMP}" && pwd)/concord-dl"
stage_dir="$(cd "${RUNNER_TEMP}" && pwd)/concord-stage"
rm -rf "${work_dir}" "${stage_dir}"
mkdir -p "${work_dir}" "${stage_dir}" "libclash/${platform}"
cleanup() {
  rm -rf "${work_dir}"
}
trap cleanup EXIT

curl -fsSL --retry 3 --retry-delay 2 --retry-connrefused --connect-timeout 20 --max-time 60 \
  -o "${work_dir}/SHA256SUMS" "${base_url}/SHA256SUMS"
curl -fsSL --retry 3 --retry-delay 2 --retry-connrefused --connect-timeout 20 --max-time 300 \
  -o "${work_dir}/${archive}" "${base_url}/${archive}"

"${py_bin}" - "${work_dir}/SHA256SUMS" "${work_dir}/${archive}" "${archive}" "${pinned_sums_sha}" "${pinned_archive_sha}" <<'PY'
import hashlib
import re
import sys

sums_path, archive_path, archive_name, want_sums_sha, want_archive_sha = sys.argv[1:6]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as fp:
        for chunk in iter(lambda: fp.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

actual_sums_sha = sha256_file(sums_path)
if want_sums_sha and actual_sums_sha != want_sums_sha:
    print(f'::error::Concord SHA256SUMS hash mismatch: expected {want_sums_sha}, got {actual_sums_sha}', file=sys.stderr)
    sys.exit(1)

matches = []
with open(sums_path, 'r', encoding='utf-8') as fp:
    for raw in fp:
        line = raw.rstrip('\r\n')
        if not line:
            continue
        m = re.fullmatch(r'([0-9a-fA-F]{64}) [ *](.+)', line)
        if not m:
            print(f'::error::Invalid checksum line in SHA256SUMS: {line}', file=sys.stderr)
            sys.exit(1)
        if m.group(2) == archive_name:
            matches.append(m.group(1).lower())

if len(matches) != 1:
    print(f'::error::Expected 1 checksum line for {archive_name}, found {len(matches)}', file=sys.stderr)
    sys.exit(1)

listed_archive_sha = matches[0]
if want_archive_sha and listed_archive_sha != want_archive_sha:
    print(f'::error::SHA256SUMS entry for {archive_name} ({listed_archive_sha}) does not match pinned hash ({want_archive_sha})', file=sys.stderr)
    sys.exit(1)

actual_archive_sha = sha256_file(archive_path)
if actual_archive_sha != listed_archive_sha:
    print(f'::error::Concord archive checksum mismatch for {archive_name}: expected {listed_archive_sha}, got {actual_archive_sha}', file=sys.stderr)
    sys.exit(1)
print(f'Verified checksum for {archive_name}: {actual_archive_sha}')
PY

mkdir -p "${work_dir}/extract"
"${py_bin}" - "${work_dir}/${archive}" "${ext}" <<'PY'
import posixpath
import stat
import sys
import tarfile
import zipfile

archive_path, ext = sys.argv[1:3]

def check_member(name):
    if not name or name.startswith('/') or name.startswith('\\') or re_drive(name):
        raise SystemExit(f'::error::Unsafe archive entry path: {name}')
    norm = posixpath.normpath(name.replace('\\', '/'))
    if norm == '..' or norm.startswith('../') or '/../' in norm or norm.endswith('/..') or norm.startswith('/'):
        raise SystemExit(f'::error::Unsafe archive traversal entry: {name}')

def re_drive(name):
    return len(name) >= 2 and name[1] == ':' and name[0].isalpha()

if ext == 'zip':
    with zipfile.ZipFile(archive_path, 'r') as zf:
        for info in zf.infolist():
            check_member(info.filename)
            mode = (info.external_attr >> 16) & 0o170000
            if mode == stat.S_IFLNK:
                raise SystemExit(f'::error::Refusing symlink entry in zip archive: {info.filename}')
else:
    with tarfile.open(archive_path, 'r:gz') as tf:
        for member in tf.getmembers():
            check_member(member.name)
            if member.issym() or member.islnk() or member.isdev() or member.isfifo():
                raise SystemExit(f'::error::Refusing special entry in tar archive: {member.name}')
PY

if [[ "${ext}" == 'zip' ]]; then
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "${work_dir}/${archive}" -d "${work_dir}/extract"
  else
    ps_bin="$(command -v pwsh || command -v powershell || true)"
    test -n "${ps_bin}" || { echo "::error::Neither unzip nor PowerShell is available to extract ${archive}" >&2; exit 1; }
    command -v cygpath >/dev/null 2>&1 || { echo "::error::cygpath is required for PowerShell Expand-Archive fallback" >&2; exit 1; }
    win_archive="$(cygpath -w "${work_dir}/${archive}")"
    win_extract="$(cygpath -w "${work_dir}/extract")"
    win_archive="${win_archive//\'/\'\'}"
    win_extract="${win_extract//\'/\'\'}"
    "${ps_bin}" -NoProfile -NonInteractive -Command \
      "\$ErrorActionPreference = 'Stop'; Expand-Archive -LiteralPath '${win_archive}' -DestinationPath '${win_extract}' -Force"
  fi
else
  tar -xzf "${work_dir}/${archive}" -C "${work_dir}/extract"
fi

for req in "${core_name}" "${tsnet_name}" dist.json LICENSE THIRD_PARTY_NOTICES.md; do
  req_path="${work_dir}/extract/${req}"
  if [[ ! -f "${req_path}" || -L "${req_path}" || ! -s "${req_path}" ]]; then
    echo "::error::Missing or invalid regular file ${req} in ${archive}" >&2
    exit 1
  fi
done

"${py_bin}" - "${work_dir}/extract" "${triple}" "${expected_base_version}" "${core_name}" "${tsnet_name}" <<'PY'
import hashlib
import json
import os
import sys

extract_dir, expected_target, expected_version, core_name, tsnet_name = sys.argv[1:6]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as fp:
        for chunk in iter(lambda: fp.read(1024 * 1024), b''):
            h.update(chunk)
    return h.hexdigest()

manifest_path = os.path.join(extract_dir, 'dist.json')
with open(manifest_path, 'r', encoding='utf-8') as fp:
    data = json.load(fp)

if data.get('schema') != 1:
    print(f"::error::Unsupported dist.json schema: {data.get('schema')}", file=sys.stderr)
    sys.exit(1)
if data.get('target') != expected_target:
    print(f"::error::dist.json target mismatch: expected {expected_target}, got {data.get('target')}", file=sys.stderr)
    sys.exit(1)
if data.get('version') != expected_version:
    print(f"::error::dist.json version mismatch: expected {expected_version}, got {data.get('version')}", file=sys.stderr)
    sys.exit(1)

core = data.get('core') or {}
tsnet = data.get('tsnet') or {}
if core.get('file') != core_name:
    print(f"::error::dist.json core.file mismatch: expected {core_name}, got {core.get('file')}", file=sys.stderr)
    sys.exit(1)
if tsnet.get('file') != tsnet_name:
    print(f"::error::dist.json tsnet.file mismatch: expected {tsnet_name}, got {tsnet.get('file')}", file=sys.stderr)
    sys.exit(1)
if tsnet.get('pinned') is not True:
    print(f"::error::dist.json tsnet.pinned must be true, got {tsnet.get('pinned')}", file=sys.stderr)
    sys.exit(1)

core_path = os.path.join(extract_dir, core_name)
tsnet_path = os.path.join(extract_dir, tsnet_name)
core_sha = sha256_file(core_path)
tsnet_sha = sha256_file(tsnet_path)
if core.get('sha256') != core_sha:
    print(f"::error::dist.json core.sha256 mismatch: manifest={core.get('sha256')}, file={core_sha}", file=sys.stderr)
    sys.exit(1)
if tsnet.get('sha256') != tsnet_sha:
    print(f"::error::dist.json tsnet.sha256 mismatch: manifest={tsnet.get('sha256')}, file={tsnet_sha}", file=sys.stderr)
    sys.exit(1)

with open(core_path, 'rb') as fp:
    core_bytes = fp.read()
if tsnet_sha.encode('ascii') not in core_bytes:
    print(f"::error::Concord core {core_name} does not embed tsnet pin {tsnet_sha}", file=sys.stderr)
    sys.exit(1)

print(f'Verified dist.json for {expected_target} {expected_version} (tsnet pin OK)')
PY

cp "${work_dir}/extract/${core_name}" "${stage_dir}/${core_name}"
cp "${work_dir}/extract/${tsnet_name}" "${stage_dir}/${tsnet_name}"
cp "${work_dir}/extract/LICENSE" "${stage_dir}/CONCORD_LICENSE"
cp "${work_dir}/extract/THIRD_PARTY_NOTICES.md" "${stage_dir}/CONCORD_THIRD_PARTY_NOTICES.md"
if [[ "${platform}" != 'windows' ]]; then
  chmod +x "${stage_dir}/${core_name}"
fi

host_os="$(uname -s)"
host_arch="$(uname -m)"
is_native=0
case "${platform}/${arch}:${host_os}:${host_arch}" in
  windows/amd64:MINGW*:x86_64|windows/amd64:MSYS*:x86_64|windows/amd64:CYGWIN*:x86_64) is_native=1 ;;
  linux/amd64:Linux:x86_64) is_native=1 ;;
  macos/arm64:Darwin:arm64) is_native=1 ;;
  macos/amd64:Darwin:x86_64) is_native=1 ;;
esac
if (( is_native )); then
  actual_version="$("${stage_dir}/${core_name}" --version | tr -d '\r\n')"
  if [[ "${actual_version}" != "${expected_base_version}" ]]; then
    echo "::error::Concord --version mismatch: expected ${expected_base_version}, got ${actual_version}" >&2
    exit 1
  fi
fi

for staged_file in "${core_name}" "${tsnet_name}" CONCORD_LICENSE CONCORD_THIRD_PARTY_NOTICES.md; do
  cp "${stage_dir}/${staged_file}" "libclash/${platform}/${staged_file}"
done
echo "Staged Concord ${platform}/${arch}: ${core_name} + ${tsnet_name}"
