#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

version="$(tr -d '[:space:]' < mihomo-version.txt)"
if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "mihomo-version.txt must contain vMAJOR.MINOR.PATCH" >&2
  exit 1
fi

url="$(git config -f .gitmodules --get submodule.core/Clash.Meta.url)"
[[ "$url" == "https://github.com/MetaCubeX/mihomo.git" ]] || {
  echo "core/Clash.Meta is not the official mihomo repository: $url" >&2
  exit 1
}

if git config -f .gitmodules --get submodule.core/Clash.Meta.branch >/dev/null; then
  echo "core/Clash.Meta must be pinned by gitlink, not a branch" >&2
  exit 1
fi

grep -Fqx 'replace github.com/metacubex/mihomo => ./Clash.Meta' core/go.mod
! grep -Eq '^core_version:' build_config.yaml
[[ -f core/official_adapter.go && -f core/request_poll.go ]]
[[ ! -e core/hooks.go ]]
[[ ! -e core/certificate.go && ! -e core/certificate_test.go ]]

if git grep -n -E 'Default(RequestNotify|QueryNotify|ProviderLoadedHook|LoopNotify)|UrlTestHook|TLSConfigHook|GeoUpdateHook' -- core ':(exclude)tool/check_mihomo_migration.sh'; then
  echo "old mihomo fork hook symbols remain in core/" >&2
  exit 1
fi

if git grep -n -F 'github.com/chen08209/Clash.Meta' -- ':(exclude)tool/check_mihomo_migration.sh'; then
  echo "old Clash.Meta fork URL remains in tracked files" >&2
  exit 1
fi

check_runners() {
  local kind="$1"
  local declaration value
  while IFS= read -r declaration; do
    declaration="${declaration//$'\r'/}"
    value="${declaration#*"$kind:"}"
    value="$(printf '%s\n' "$value" | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    case "$value" in
      ubuntu-latest|windows-latest|macos-latest|macos-15|macos-15-intel|'${{ matrix.os }}') ;;
      *)
        echo "workflow uses a non-standard $kind: $value" >&2
        exit 1
        ;;
    esac
  done < <(git grep -h -E "^[[:space:]]+$kind:" -- .github/workflows || true)
}

check_runners runs-on
check_runners os

if [[ "${1:-}" == "--remote" ]]; then
  tag_commit="$(git ls-remote "$url" "refs/tags/$version^{}" | awk 'NR == 1 { print $1 }')"
  if [[ -z "$tag_commit" ]]; then
    tag_commit="$(git ls-remote "$url" "refs/tags/$version" | awk 'NR == 1 { print $1 }')"
  fi
  pinned_commit="$(git -C core/Clash.Meta rev-parse HEAD)"
  [[ -n "$tag_commit" && "$pinned_commit" == "$tag_commit" ]] || {
    echo "submodule commit does not match official mihomo tag $version" >&2
    exit 1
  }
fi

echo "mihomo migration checks passed for $version"
