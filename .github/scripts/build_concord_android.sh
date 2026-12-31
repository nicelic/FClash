#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${repo_root}"

: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME is required}"
: "${CONCORD_COMMIT:?CONCORD_COMMIT is required}"
: "${CONCORD_TAG:?CONCORD_TAG is required}"
: "${CONCORD_RUST_VERSION:?CONCORD_RUST_VERSION is required}"
: "${CONCORD_GO:?CONCORD_GO is required}"
: "${CONCORD_CA_BUNDLE:?CONCORD_CA_BUNDLE is required}"
: "${CONCORD_CA_SHA256:?CONCORD_CA_SHA256 is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

tag_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(\+[0-9]+)?$'
if [[ ! "${CONCORD_TAG}" =~ ${tag_re} ]]; then
  echo "::error::CONCORD_TAG has invalid version format: ${CONCORD_TAG}" >&2
  exit 1
fi
if [[ ! "${CONCORD_COMMIT}" =~ ^[0-9a-f]{40}$ ]]; then
  echo "::error::CONCORD_COMMIT must be a 40-char lowercase SHA, got: ${CONCORD_COMMIT}" >&2
  exit 1
fi
ca_sha_lower="$(printf '%s' "${CONCORD_CA_SHA256}" | tr '[:upper:]' '[:lower:]')"
if [[ ! "${ca_sha_lower}" =~ ^[0-9a-f]{64}$ ]]; then
  echo "::error::Invalid CONCORD_CA_SHA256: ${CONCORD_CA_SHA256}" >&2
  exit 1
fi
asset_version="${CONCORD_ASSET_VERSION:-${CONCORD_TAG//+/.}}"
if [[ "${asset_version}" != "${CONCORD_TAG//+/.}" ]]; then
  echo "::error::CONCORD_ASSET_VERSION (${asset_version}) does not match CONCORD_TAG (${CONCORD_TAG})" >&2
  exit 1
fi

test -x "${CONCORD_GO}" || { echo "::error::CONCORD_GO is not executable: ${CONCORD_GO}" >&2; exit 1; }
if [[ -n "${CONCORD_GO_VERSION:-}" ]]; then
  actual_go="$("${CONCORD_GO}" env GOVERSION | tr -d '\r\n')"
  if [[ "${actual_go}" != "go${CONCORD_GO_VERSION}" ]]; then
    echo "::error::CONCORD_GO version mismatch: expected go${CONCORD_GO_VERSION}, got ${actual_go}" >&2
    exit 1
  fi
fi

api="$(sed -nE 's/^minSdk[[:space:]]*=[[:space:]]*"([0-9]+)"[[:space:]]*$/\1/p' android/gradle/libs.versions.toml | head -n 1 | tr -d '\r')"
if [[ ! "${api}" =~ ^[0-9]+$ ]]; then
  echo "::error::Could not read minSdk from android/gradle/libs.versions.toml" >&2
  exit 1
fi

runner_tmp="$(cd "${RUNNER_TEMP}" && pwd)"
concord_dir="${runner_tmp}/concord-src"
wrap_root="${runner_tmp}/concord-cc-wrap"
bundle="${runner_tmp}/${CONCORD_CA_BUNDLE}"
rm -rf "${concord_dir}" "${wrap_root}" "${bundle}"
mkdir -p "${concord_dir}" "${wrap_root}"
cleanup() {
  rm -rf "${concord_dir}" "${wrap_root}" "${bundle}" "${runner_tmp}"/concord-cargo-*.jsonl
}
trap cleanup EXIT

retry_cmd() {
  local attempt
  for attempt in 1 2 3; do
    if "$@"; then
      return 0
    fi
    if [[ "${attempt}" -lt 3 ]]; then
      sleep $((attempt * 3))
    fi
  done
  return 1
}

git -C "${concord_dir}" init -q
git -C "${concord_dir}" remote add origin https://github.com/concord-net/concord.git
if ! retry_cmd git -C "${concord_dir}" fetch --depth 1 origin "${CONCORD_COMMIT}"; then
  echo "Direct Concord commit fetch failed; retrying via tag ${CONCORD_TAG}."
  retry_cmd git -C "${concord_dir}" fetch --depth 1 origin "refs/tags/${CONCORD_TAG}"
fi
git -C "${concord_dir}" checkout -q --detach FETCH_HEAD
actual_commit="$(git -C "${concord_dir}" rev-parse HEAD)"
if [[ "${actual_commit}" != "${CONCORD_COMMIT}" ]]; then
  echo "::error::Concord commit mismatch: expected ${CONCORD_COMMIT}, got ${actual_commit}" >&2
  exit 1
fi

python3 - "${concord_dir}" "${CONCORD_RUST_VERSION}" "${CONCORD_GO_VERSION:-}" "${CONCORD_CA_BUNDLE}" "${ca_sha_lower}" <<'PY'
import os
import re
import sys

root, want_rust, want_go, want_ca_bundle, want_ca_sha = sys.argv[1:6]

toolchain_path = os.path.join(root, 'rust-toolchain.toml')
with open(toolchain_path, 'r', encoding='utf-8') as fp:
    toolchain_text = fp.read()
m = re.search(r'^channel\s*=\s*"([^"]+)"', toolchain_text, re.M)
if not m or m.group(1) != want_rust:
    print(f'::error::CONCORD_RUST_VERSION ({want_rust}) does not match upstream rust-toolchain.toml ({m.group(1) if m else "missing"})', file=sys.stderr)
    sys.exit(1)

if want_go:
    gomod_path = os.path.join(root, 'crates', 'tsnet', 'go', 'go.mod')
    with open(gomod_path, 'r', encoding='utf-8') as fp:
        gomod_text = fp.read()
    m = re.search(r'^toolchain\s+go([0-9.]+)\s*$', gomod_text, re.M)
    if not m or m.group(1) != want_go:
        print(f'::error::CONCORD_GO_VERSION ({want_go}) does not match upstream crates/tsnet/go/go.mod ({m.group(1) if m else "missing"})', file=sys.stderr)
        sys.exit(1)

ca_action_path = os.path.join(root, '.github', 'actions', 'ca-bundle', 'action.yml')
with open(ca_action_path, 'r', encoding='utf-8') as fp:
    ca_text = fp.read()
mb = re.search(r'^\s*CA_BUNDLE:\s*(\S+)\s*$', ca_text, re.M)
ms = re.search(r'^\s*CA_BUNDLE_SHA256:\s*([0-9a-fA-F]{64})\s*$', ca_text, re.M)
if not mb or mb.group(1) != want_ca_bundle:
    print(f'::error::CONCORD_CA_BUNDLE ({want_ca_bundle}) does not match upstream action.yml ({mb.group(1) if mb else "missing"})', file=sys.stderr)
    sys.exit(1)
if not ms or ms.group(1).lower() != want_ca_sha:
    print(f'::error::CONCORD_CA_SHA256 ({want_ca_sha}) does not match upstream action.yml ({ms.group(1) if ms else "missing"})', file=sys.stderr)
    sys.exit(1)
print('Verified Concord upstream toolchain and CA bundle pins.')
PY

curl -fsSL --retry 3 --retry-delay 2 --retry-connrefused --connect-timeout 20 --max-time 60 \
  -o "${bundle}" "https://curl.se/ca/${CONCORD_CA_BUNDLE}"
echo "${ca_sha_lower}  ${bundle}" | sha256sum -c -
mkdir -p "${concord_dir}/assets"
cp "${bundle}" "${concord_dir}/assets/ca-certificates.crt"

mapfile -t prebuilts < <(find "${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort)
if [[ "${#prebuilts[@]}" -ne 1 ]]; then
  echo "::error::Expected 1 NDK LLVM prebuilt directory under ${ANDROID_NDK_HOME}/toolchains/llvm/prebuilt, found ${#prebuilts[@]}" >&2
  exit 1
fi
host="${prebuilts[0]}/"
readelf_bin="${host}bin/llvm-readelf"
nm_bin="${host}bin/llvm-nm"
test -x "${readelf_bin}" || { echo "::error::llvm-readelf not found under ${host}bin" >&2; exit 1; }
test -x "${nm_bin}" || { echo "::error::llvm-nm not found under ${host}bin" >&2; exit 1; }

check_elf() {
  local so_path="$1"
  local abi="$2"
  local is_core="$3"
  python3 - "${readelf_bin}" "${nm_bin}" "${so_path}" "${abi}" "${is_core}" <<'PY'
import re
import subprocess
import sys

readelf, nm, path, abi, is_core = sys.argv[1:6]
expected_machine = {
    'arm64-v8a': 'AArch64',
    'armeabi-v7a': 'ARM',
    'x86_64': 'Advanced Micro Devices X86-64',
}[abi]

hdr = subprocess.check_output([readelf, '-hW', path], text=True, encoding='utf-8')
m = re.search(r'^\s*Machine:\s*(.+?)\s*$', hdr, re.M)
if not m or m.group(1) != expected_machine:
    print(f'::error::{path} ELF machine mismatch: expected {expected_machine}, got {m.group(1) if m else "unknown"}', file=sys.stderr)
    sys.exit(1)

if abi in ('arm64-v8a', 'x86_64'):
    ph = subprocess.check_output([readelf, '-lW', path], text=True, encoding='utf-8')
    aligns = [int(line.split()[-1], 16) for line in ph.splitlines() if line.strip().startswith('LOAD ')]
    if not aligns:
        print(f'::error::No PT_LOAD segments found in {path}', file=sys.stderr)
        sys.exit(1)
    bad = [hex(a) for a in aligns if a < 0x4000]
    if bad:
        print(f'::error::{path} has PT_LOAD alignment < 16KB: {bad}', file=sys.stderr)
        sys.exit(1)
    print(f'16KB align OK: {path} ({[hex(a) for a in aligns]})')

if is_core == '1':
    dyn = subprocess.check_output([readelf, '-dW', path], text=True, encoding='utf-8')
    sm = re.search(r'\(SONAME\).*\[([^\]]+)\]', dyn)
    if not sm or sm.group(1) != 'libconcord.so':
        print(f'::error::{path} SONAME mismatch: expected libconcord.so, got {sm.group(1) if sm else "missing"}', file=sys.stderr)
        sys.exit(1)
    syms_out = subprocess.check_output([nm, '-D', '--defined-only', path], text=True, encoding='utf-8')
    defined = {line.split()[-1].split('@', 1)[0] for line in syms_out.splitlines() if line.strip()}
    required = {
        'concord_start',
        'concord_set_platform_host',
        'concord_adopt_fd',
        'concord_open_callback',
        'concord_send',
        'concord_close',
    }
    missing = sorted(required - defined)
    if missing:
        print(f'::error::{path} is missing required exported symbols: {missing}', file=sys.stderr)
        sys.exit(1)
print(f'ELF OK: {path} ({expected_machine})')
PY
}

if [[ -n "${CONCORD_NDK_VERSION:-}" ]]; then
  ndk_rev="$(sed -nE 's/^Pkg\.Revision[[:space:]]*=[[:space:]]*([^[:space:]]+).*$/\1/p' "${ANDROID_NDK_HOME}/source.properties" | head -n 1 | tr -d '\r')"
  if [[ "${ndk_rev}" != "${CONCORD_NDK_VERSION}" ]]; then
    echo "::error::Concord NDK revision mismatch: expected ${CONCORD_NDK_VERSION}, got ${ndk_rev:-missing} (${ANDROID_NDK_HOME})" >&2
    exit 1
  fi
fi
export ANDROID_NDK_ROOT="${ANDROID_NDK_HOME}"
clean_path="$(python3 - "${PATH}" "${ANDROID_NDK_HOME}" <<'PY'
import os
import sys

path_val, want_ndk = sys.argv[1], os.path.realpath(sys.argv[2]).replace('\\', '/')
kept = []
for entry in path_val.split(':'):
    if not entry:
        continue
    real = (os.path.realpath(entry) if os.path.exists(entry) else entry).replace('\\', '/')
    if ('/ndk/' in real or real.endswith('/ndk')) and not (real == want_ndk or real.startswith(want_ndk + '/')):
        continue
    kept.append(entry)
print(':'.join(kept))
PY
)"
export PATH="${clean_path}"
echo "Using Concord NDK: ${ANDROID_NDK_HOME} (clang=$(command -v clang || echo missing))"

rm -rf android/core/src/main/jniLibs

for spec in \
  'armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi' \
  'aarch64-linux-android:arm64-v8a:aarch64-linux-android' \
  'x86_64-linux-android:x86_64:x86_64-linux-android'; do
  IFS=':' read -r triple abi clang_prefix <<< "${spec}"
  clang="${host}bin/${clang_prefix}${api}-clang"
  test -x "${clang}" || { echo "::error::Missing NDK clang compiler: ${clang}" >&2; exit 1; }
  under="${triple//-/_}"
  upper="${under^^}"
  toolchain="${runner_tmp}/concord-${abi}.toolchain.cmake"
  printf 'set(ANDROID_ABI "%s")\nset(ANDROID_PLATFORM "android-%s")\ninclude("%s")\n' \
    "${abi}" "${api}" "${ANDROID_NDK_HOME}/build/cmake/android.toolchain.cmake" > "${toolchain}"

  cc_wrap_dir="${wrap_root}/${abi}"
  cc_wrapper="${cc_wrap_dir}/${clang_prefix}${api}-clang"
  mkdir -p "${cc_wrap_dir}"
  if [[ "${cc_wrapper}" == *[[:space:]]* ]]; then
    echo "::error::Concord CC wrapper path must not contain whitespace: ${cc_wrapper}" >&2
    exit 1
  fi
  clang_quoted="$(printf '%q' "${clang}")"
  # Upstream crates/tsnet/build_plan.rs clears the env and drops CGO_LDFLAGS;
  # pass -Wl,-z,max-page-size=16384 through a wrapper on shared links only.
  cat > "${cc_wrapper}" <<EOF
#!/bin/bash
has_shared=0
for arg in "\$@"; do
  if [[ "\$arg" == '-shared' ]]; then
    has_shared=1
    break
  fi
done
if (( has_shared )); then
  exec ${clang_quoted} -Wl,-z,max-page-size=16384 "\$@"
fi
exec ${clang_quoted} "\$@"
EOF
  chmod 0755 "${cc_wrapper}"

  cargo_json="${runner_tmp}/concord-cargo-${abi}.jsonl"
  rm -f "${cargo_json}"
  (
    cd "${concord_dir}"
    unset CONCORD_VERSION
    export "CC_${under}=${cc_wrapper}"
    export "CXX_${under}=${clang}++"
    export "AR_${under}=${host}bin/llvm-ar"
    export "CARGO_TARGET_${upper}_LINKER=${clang}"
    export "CMAKE_TOOLCHAIN_FILE_${under}=${toolchain}"
    export "BINDGEN_EXTRA_CLANG_ARGS_${under}=--sysroot=${host}sysroot --target=${clang_prefix}${api}"
    export "CFLAGS_${under}=-DNDEBUG"
    export "CXXFLAGS_${under}=-DNDEBUG"
    export "CARGO_TARGET_${upper}_RUSTFLAGS=-C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,-soname,libconcord.so"
    export BORING_BSSL_RUST_CPPLIB=c++_static
    export CONCORD_TSNET_REQUIRED=1
    export CONCORD_BUILD_ID="${CONCORD_COMMIT}-${asset_version#v}"
    export GO="${CONCORD_GO}"
    if ! cargo +"${CONCORD_RUST_VERSION}" build --release --locked --target "${triple}" -p concord-android \
      --message-format=json-render-diagnostics > "${cargo_json}"; then
      echo "::error::Concord cargo build failed for ${abi}; diagnostics:" >&2
      echo "PATH=${PATH}" >&2
      echo "ANDROID_NDK_HOME=${ANDROID_NDK_HOME}" >&2
      echo "clang=$(command -v clang || echo missing)" >&2
      env | grep -iE '^(LIBCLANG|CLANG|BINDGEN|ANDROID_NDK|NDK)' | sort >&2 || true
      clang --version >&2 || true
      cmake --version >&2 || true
      rustc +"${CONCORD_RUST_VERSION}" --version >&2 || true
      find /usr/lib -maxdepth 3 -name 'libclang*.so*' 2>/dev/null | head -n 30 >&2 || true
      find "target/${triple}/release/build" -path '*boring-sys*/out/bindings.rs' -type f 2>/dev/null | while IFS= read -r bf; do
        echo "=== ${bf} ($(wc -l < "${bf}") lines) ===" >&2
        nl -ba "${bf}" >&2 || true
        echo "=== end ${bf} ===" >&2
        err_h="$(dirname "${bf}")/boringssl/include/openssl/err.h"
        ls -la "${err_h}" >&2 || true
      done
      echo "=== Re-run boring-sys with RUST_LOG=bindgen=warn -vv ===" >&2
      cargo +"${CONCORD_RUST_VERSION}" clean -p boring-sys --target "${triple}" >&2 || true
      RUST_LOG=bindgen=warn cargo +"${CONCORD_RUST_VERSION}" build --release --locked --target "${triple}" -p boring-sys -vv 2>&1 | tail -n 200 >&2 || true
      exit 1
    fi
  )

  dest="android/core/src/main/jniLibs/${abi}"
  mkdir -p "${dest}"
  cp "${concord_dir}/target/${triple}/release/libconcord.so" "${dest}/libconcord.so"
  tsnet_so="$(python3 - "${cargo_json}" "${concord_dir}/target/${triple}" "${abi}" <<'PY'
import json
import os
import sys

json_path, target_root, abi = sys.argv[1:4]
target_real = os.path.realpath(target_root)
candidates = []
seen = set()
with open(json_path, 'r', encoding='utf-8') as fp:
    for line in fp:
        line = line.strip()
        if not line:
            continue
        msg = json.loads(line)
        if msg.get('reason') != 'build-script-executed':
            continue
        pkg_id = msg.get('package_id') or ''
        if '#concord-tsnet@' not in pkg_id and not pkg_id.startswith('concord-tsnet '):
            continue
        out_dir = msg.get('out_dir') or ''
        if not out_dir:
            continue
        out_real = os.path.realpath(out_dir)
        if os.path.commonpath([target_real, out_real]) != target_real:
            continue
        env_map = dict(msg.get('env') or [])
        lib_name = env_map.get('CONCORD_TSNET_LIBRARY') or ''
        if lib_name != 'libconcord_tsnet.so':
            print(
                f'::error::Unexpected CONCORD_TSNET_LIBRARY for {abi}: {lib_name!r} (out_dir={out_dir})',
                file=sys.stderr,
            )
            sys.exit(1)
        candidate = os.path.join(out_real, lib_name)
        if candidate not in seen:
            seen.add(candidate)
            candidates.append(candidate)

if (
    len(candidates) != 1
    or not os.path.isfile(candidates[0])
    or os.path.islink(candidates[0])
    or os.path.getsize(candidates[0]) == 0
):
    print(
        f'::error::Expected exactly 1 non-empty libconcord_tsnet.so for {abi}, found {len(candidates)}: {candidates}',
        file=sys.stderr,
    )
    sys.exit(1)
print(candidates[0])
PY
)"
  cp "${tsnet_so}" "${dest}/libconcord_tsnet.so"
  check_elf "${dest}/libconcord.so" "${abi}" 1
  check_elf "${dest}/libconcord_tsnet.so" "${abi}" 0
  rm -rf "${concord_dir}/target/${triple}" "${toolchain}" "${cargo_json}"
  echo "Staged Concord ${abi}: libconcord.so + libconcord_tsnet.so"
done
