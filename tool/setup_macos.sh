#!/usr/bin/env bash
set -euo pipefail

actual_arch="$(uname -m)"
expected_arch="${FLCLASH_EXPECTED_MACOS_ARCH:-}"
case "$expected_arch" in
  amd64)
    expected_machine="x86_64"
    ;;
  arm64)
    expected_machine="arm64"
    ;;
  '')
    expected_machine=""
    ;;
  *)
    echo "Unsupported expected macOS architecture: $expected_arch" >&2
    exit 1
    ;;
esac

if [[ -n "$expected_machine" && "$actual_arch" != "$expected_machine" ]]; then
  echo "macOS runner architecture mismatch: expected $expected_machine, got $actual_arch" >&2
  exit 1
fi

echo "macOS runner architecture: $actual_arch"
sw_vers

developer_dir="$(xcode-select -p 2>/dev/null || true)"
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
  selected=""
  for candidate in /Applications/Xcode*.app; do
    if [[ -x "$candidate/Contents/Developer/usr/bin/xcodebuild" ]]; then
      selected="$candidate/Contents/Developer"
    fi
  done
  if [[ -z "$selected" ]]; then
    echo 'No usable Xcode installation was found.' >&2
    exit 1
  fi
  sudo xcode-select -s "$selected"
fi

echo "Xcode developer directory: $(xcode-select -p)"
xcodebuild -version
df -h /
for tool in go rustc node npm; do
  if command -v "$tool" >/dev/null 2>&1; then
    if [[ "$tool" == 'go' ]]; then
      go version | head -n 1
    else
      "$tool" --version | head -n 1
    fi
  else
    echo "$tool is not available yet"
  fi
done
