#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

bom="$(od -An -tx1 -N3 mihomo-version.txt | tr -d ' \r\n')"
if [[ "$bom" == 'efbbbf' ]]; then
  echo "mihomo-version.txt must not contain a UTF-8 BOM" >&2
  exit 1
fi
version="$(tr -d '\r\n' < mihomo-version.txt)"
if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "mihomo-version.txt must contain exactly vMAJOR.MINOR.PATCH" >&2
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
if grep -Eq '^[[:space:]]*core_version[[:space:]]*:' build_config.yaml; then
  echo "build_config.yaml must not declare core_version" >&2
  exit 1
fi
tags_value="$(sed -n 's/^tags:[[:space:]]*//p' build_config.yaml | head -n 1 | tr -d "\r'\"" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
[[ -n "$tags_value" ]] || {
  echo "Could not read tags from build_config.yaml" >&2
  exit 1
}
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

check_go_versions() {
  local versions count
  versions="$(
    git grep -h -E "^[[:space:]]+GO_VERSION:" -- .github/workflows |
      sed -E "s/\r$//; s/^[[:space:]]+GO_VERSION:[[:space:]]*['\"]?([^'\"[:space:]]+)['\"]?[[:space:]]*$/\1/" |
      sort -u
  )"
  count="$(printf '%s\n' "$versions" | grep -c '[^[:space:]]' || true)"
  if [[ "$count" -ne 1 ]]; then
    echo "GO_VERSION must be identical across all workflows, found:" >&2
    printf '%s\n' "$versions" >&2
    exit 1
  fi
}

check_go_versions

extract_directive() {
  local directive="$1"
  local file="$2"
  awk -v dir="$directive" '
    BEGIN { in_block = 0 }
    {
      sub(/\r$/, "")
      sub(/\/\/.*$/, "")
      gsub(/^[ \t]+|[ \t]+$/, "")
      if ($0 == "") next
      if (in_block) {
        if ($0 == ")") { in_block = 0; next }
        gsub(/[ \t]+/, " ")
        print $0
        next
      }
      if ($0 ~ ("^" dir "[ \t]*\\($")) { in_block = 1; next }
      if ($0 ~ ("^" dir "[ \t]+")) {
        sub("^" dir "[ \t]+", "")
        gsub(/[ \t]+/, " ")
        print $0
      }
    }
  ' "$file" | sort
}

if [[ -f core/Clash.Meta/go.mod ]]; then
  core_replaces="$(extract_directive replace core/go.mod | grep -v -F 'github.com/metacubex/mihomo => ./Clash.Meta' || true)"
  upstream_replaces="$(extract_directive replace core/Clash.Meta/go.mod || true)"
  if [[ "$core_replaces" != "$upstream_replaces" ]]; then
    echo "core/go.mod replace directives do not match core/Clash.Meta/go.mod:" >&2
    diff -u <(printf '%s\n' "$upstream_replaces") <(printf '%s\n' "$core_replaces") >&2 || true
    exit 1
  fi
  core_excludes="$(extract_directive exclude core/go.mod || true)"
  upstream_excludes="$(extract_directive exclude core/Clash.Meta/go.mod || true)"
  if [[ "$core_excludes" != "$upstream_excludes" ]]; then
    echo "core/go.mod exclude directives do not match core/Clash.Meta/go.mod:" >&2
    diff -u <(printf '%s\n' "$upstream_excludes") <(printf '%s\n' "$core_excludes") >&2 || true
    exit 1
  fi
fi

gitlink_commit="$(git ls-tree HEAD core/Clash.Meta | awk '$2 == "commit" { print $3 }')"
[[ "$gitlink_commit" =~ ^[0-9a-f]{40}$ ]] || {
  echo "Missing or invalid gitlink commit for core/Clash.Meta: $gitlink_commit" >&2
  exit 1
}

pinned_commit=""
if [[ -e core/Clash.Meta/.git ]]; then
  pinned_commit="$(git -C core/Clash.Meta rev-parse HEAD)"
  [[ "$pinned_commit" == "$gitlink_commit" ]] || {
    echo "submodule HEAD ($pinned_commit) does not match gitlink ($gitlink_commit)" >&2
    exit 1
  }
  if [[ -n "$(git -C core/Clash.Meta status --porcelain)" ]]; then
    echo "core/Clash.Meta has uncommitted changes" >&2
    exit 1
  fi
fi

if [[ "${1:-}" == "--remote" ]]; then
  refs=""
  for attempt in 1 2 3; do
    if refs="$(git ls-remote "$url" "refs/tags/$version^{}" "refs/tags/$version")"; then
      break
    fi
    if [[ "$attempt" -eq 3 ]]; then
      echo "failed to query official mihomo tag $version" >&2
      exit 1
    fi
    sleep $((attempt * 3))
  done
  tag_commit="$(printf '%s\n' "$refs" | awk -v ref="refs/tags/$version^{}" '$2 == ref { print $1; exit }')"
  if [[ -z "$tag_commit" ]]; then
    tag_commit="$(printf '%s\n' "$refs" | awk -v ref="refs/tags/$version" '$2 == ref { print $1; exit }')"
  fi
  [[ -n "$tag_commit" ]] || {
    echo "Official mihomo tag not found: $version" >&2
    exit 1
  }
  [[ "$gitlink_commit" == "$tag_commit" ]] || {
    echo "gitlink commit ($gitlink_commit) does not match official mihomo tag $version ($tag_commit)" >&2
    exit 1
  }
  if [[ -n "$pinned_commit" && "$pinned_commit" != "$tag_commit" ]]; then
    echo "submodule commit ($pinned_commit) does not match official mihomo tag $version ($tag_commit)" >&2
    exit 1
  fi
fi

echo "mihomo migration checks passed for $version"
