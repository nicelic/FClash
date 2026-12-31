#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME is required}"
: "${CONCORD_COMMIT:?CONCORD_COMMIT is required}"
: "${CONCORD_TAG:?CONCORD_TAG is required}"
: "${CONCORD_RUST_VERSION:?CONCORD_RUST_VERSION is required}"
: "${CONCORD_GO:?CONCORD_GO is required}"
: "${CONCORD_CA_BUNDLE:?CONCORD_CA_BUNDLE is required}"
: "${CONCORD_CA_SHA256:?CONCORD_CA_SHA256 is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

test -x "${CONCORD_GO}" || { echo "::error::CONCORD_GO is not executable: ${CONCORD_GO}" >&2; exit 1; }

runner_tmp="$(cd "${RUNNER_TEMP}" && pwd)"
concord_dir="${runner_tmp}/concord-src"
wrap_root="${runner_tmp}/concord-cc-wrap"
rm -rf "${concord_dir}" "${wrap_root}"
mkdir -p "${concord_dir}" "${wrap_root}"
cleanup() {
  rm -rf "${concord_dir}" "${wrap_root}"
}
trap cleanup EXIT

git -C "${concord_dir}" init -q
git -C "${concord_dir}" remote add origin https://github.com/concord-net/concord.git
git -C "${concord_dir}" fetch --depth 1 origin "${CONCORD_COMMIT}"
git -C "${concord_dir}" checkout -q --detach FETCH_HEAD
actual_commit="$(git -C "${concord_dir}" rev-parse HEAD)"
if [[ "${actual_commit}" != "${CONCORD_COMMIT}" ]]; then
  echo "::error::Concord commit mismatch: expected ${CONCORD_COMMIT}, got ${actual_commit}" >&2
  exit 1
fi

bundle="${runner_tmp}/${CONCORD_CA_BUNDLE}"
curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 -o "${bundle}" "https://curl.se/ca/${CONCORD_CA_BUNDLE}"
echo "${CONCORD_CA_SHA256}  ${bundle}" | sha256sum -c -
mkdir -p "${concord_dir}/assets"
cp "${bundle}" "${concord_dir}/assets/ca-certificates.crt"

host="$(ls -d "${ANDROID_NDK_HOME}"/toolchains/llvm/prebuilt/*/ | head -n 1)"
readelf_bin="${host}bin/llvm-readelf"
test -x "${readelf_bin}" || { echo "::error::llvm-readelf not found under ${host}bin" >&2; exit 1; }

check_page_align() {
  local so_path="$1"
  local abi="$2"
  if [[ "${abi}" != 'arm64-v8a' && "${abi}" != 'x86_64' ]]; then
    return 0
  fi
  python3 - "${readelf_bin}" "${so_path}" <<'PY'
import subprocess, sys
readelf, path = sys.argv[1], sys.argv[2]
out = subprocess.check_output([readelf, '-lW', path], text=True, encoding='utf-8')
aligns = [int(line.split()[-1], 16) for line in out.splitlines() if line.strip().startswith('LOAD ')]
if not aligns:
    print(f'::error::No PT_LOAD segments found in {path}', file=sys.stderr)
    sys.exit(1)
bad = [hex(a) for a in aligns if a < 0x4000]
if bad:
    print(f'::error::{path} has PT_LOAD alignment < 16KB: {bad}', file=sys.stderr)
    sys.exit(1)
print(f'16KB align OK: {path} ({[hex(a) for a in aligns]})')
PY
}

api=24
for spec in \
  'aarch64-linux-android:arm64-v8a:aarch64-linux-android' \
  'armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi' \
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
    export "CARGO_TARGET_${upper}_RUSTFLAGS=-C link-arg=-Wl,-z,max-page-size=16384"
    export BORING_BSSL_RUST_CPPLIB=c++_static
    export CONCORD_TSNET_REQUIRED=1
    export CONCORD_BUILD_ID="${CONCORD_COMMIT}-${CONCORD_TAG#v}"
    export GO="${CONCORD_GO}"
    cargo +"${CONCORD_RUST_VERSION}" build --release --locked --target "${triple}" -p concord-android
  )

  dest="android/core/src/main/jniLibs/${abi}"
  mkdir -p "${dest}"
  cp "${concord_dir}/target/${triple}/release/libconcord.so" "${dest}/libconcord.so"
  tsnet_so="$(find "${concord_dir}/target/${triple}/release/build" -path '*/concord-tsnet-*/out/libconcord_tsnet.so' -type f -print -quit)"
  test -n "${tsnet_so}" && test -s "${tsnet_so}" || { echo "::error::Missing libconcord_tsnet.so for ${abi}" >&2; exit 1; }
  cp "${tsnet_so}" "${dest}/libconcord_tsnet.so"
  check_page_align "${dest}/libconcord.so" "${abi}"
  check_page_align "${dest}/libconcord_tsnet.so" "${abi}"
  rm -rf "${concord_dir}/target/${triple}" "${toolchain}"
  echo "Staged Concord ${abi}: libconcord.so + libconcord_tsnet.so"
done
