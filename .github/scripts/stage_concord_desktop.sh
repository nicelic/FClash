#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "::error::Usage: $0 <platform> <arch>" >&2
  exit 1
fi

platform="$1"
arch="$2"

: "${CONCORD_TAG:?CONCORD_TAG is required}"
: "${CONCORD_ASSET_VERSION:?CONCORD_ASSET_VERSION is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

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

archive="concord-${CONCORD_ASSET_VERSION}-${triple}.${ext}"
tag_encoded="${CONCORD_TAG//+/%2B}"
base_url="https://github.com/concord-net/concord/releases/download/${tag_encoded}"
work_dir="$(cd "${RUNNER_TEMP}" && pwd)/concord-dl"
stage_dir="$(cd "${RUNNER_TEMP}" && pwd)/concord-stage"
rm -rf "${work_dir}" "${stage_dir}"
mkdir -p "${work_dir}" "${stage_dir}" "libclash/${platform}"

curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "${work_dir}/SHA256SUMS" "${base_url}/SHA256SUMS"
curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "${work_dir}/${archive}" "${base_url}/${archive}"

sum_lines="$(tr -d '\r' < "${work_dir}/SHA256SUMS" | awk -v f="${archive}" 'NF == 2 && $2 == f { print $1 "  " $2 }')"
sum_count="$(printf '%s\n' "${sum_lines}" | sed '/^$/d' | wc -l | tr -d ' ')"
test "${sum_count}" -eq 1 || { echo "::error::Expected 1 checksum line for ${archive}, found ${sum_count}" >&2; exit 1; }
sum_line="${sum_lines}"
if [[ ! "${sum_line}" =~ ^[0-9a-fA-F]{64}[[:space:]]{2} ]]; then
  echo "::error::Invalid checksum format for ${archive}: ${sum_line}" >&2
  exit 1
fi
if command -v sha256sum >/dev/null 2>&1; then
  (cd "${work_dir}" && printf '%s\n' "${sum_line}" | sha256sum -c -)
else
  (cd "${work_dir}" && printf '%s\n' "${sum_line}" | shasum -a 256 -c -)
fi

mkdir -p "${work_dir}/extract"
if [[ "${ext}" == 'zip' ]]; then
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "${work_dir}/${archive}" -d "${work_dir}/extract"
  else
    ps_bin="$(command -v pwsh || command -v powershell || true)"
    test -n "${ps_bin}" || { echo "::error::Neither unzip nor PowerShell is available to extract ${archive}" >&2; exit 1; }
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

test -s "${work_dir}/extract/${core_name}" || { echo "::error::Missing ${core_name} in ${archive}" >&2; exit 1; }
test -s "${work_dir}/extract/${tsnet_name}" || { echo "::error::Missing ${tsnet_name} in ${archive}" >&2; exit 1; }
test -s "${work_dir}/extract/dist.json" || { echo "::error::Missing dist.json in ${archive}" >&2; exit 1; }
test -s "${work_dir}/extract/LICENSE" || { echo "::error::Missing LICENSE in ${archive}" >&2; exit 1; }
test -s "${work_dir}/extract/THIRD_PARTY_NOTICES.md" || { echo "::error::Missing THIRD_PARTY_NOTICES.md in ${archive}" >&2; exit 1; }

cp "${work_dir}/extract/${core_name}" "${stage_dir}/${core_name}"
cp "${work_dir}/extract/${tsnet_name}" "${stage_dir}/${tsnet_name}"
cp "${work_dir}/extract/LICENSE" "${stage_dir}/CONCORD_LICENSE"
cp "${work_dir}/extract/THIRD_PARTY_NOTICES.md" "${stage_dir}/CONCORD_THIRD_PARTY_NOTICES.md"
if [[ "${platform}" != 'windows' ]]; then
  chmod +x "${stage_dir}/${core_name}"
fi
cp "${stage_dir}/"* "libclash/${platform}/"
rm -rf "${work_dir}"
echo "Staged Concord ${platform}/${arch}: ${core_name} + ${tsnet_name}"
