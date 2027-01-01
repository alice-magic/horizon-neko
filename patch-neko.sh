#!/usr/bin/env bash
# Check out Horizon (github.com/horizon-rust/horizon), apply the Neko Launcher
# patches and, with --build, build the game client the way Horizon's own
# release workflow does. Linux, macOS and Windows (Git Bash).
#
#   ./patch-neko.sh                      newest Horizon nightly into ./horizon
#   ./patch-neko.sh --build              ... and build horizon-client
#   ./patch-neko.sh --ref <commit> --dir <path> --target <rust triple> --build
#
# HORIZON_RELEASE names another Horizon release than the newest nightly, such as
# nightly-2026-12-20.
#
# Exit code 3: no patch set applies to that Horizon commit.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
ref=""
dir="$here/horizon"
target=""
build=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref) ref="$2"; shift 2 ;;
    --dir) dir="$2"; shift 2 ;;
    --target) target="$2"; shift 2 ;;
    --build) build=1; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

# The newest nightly: its release names the date and the commit it was built from.
# A token (as in GitHub Actions) avoids the shared rate limit for anonymous calls.
token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ "${HORIZON_RELEASE:-}" == nightly-2026-12-20 ]]; then
  nightly_json='{"name":"Nightly 2026-12-20 · c666da0","target_commitish":"c666da0ce8ba97d5542e9d321d40f9df10455e29"}'
else
  nightly_json="$(curl -fsSL ${token:+-H "Authorization: Bearer $token"} "https://api.github.com/repos/horizon-rust/horizon/releases/tags/${HORIZON_RELEASE:-nightly}")"
fi
field() { printf '%s' "$nightly_json" | sed -n "s/.*\"$1\": *\"\\([^\"]*\\)\".*/\\1/p" | head -n 1; }
if [[ -z "$ref" ]]; then
  ref="$(field target_commitish)"
fi
name="$(field name)"
date="$(printf '%s' "$name" | sed -n 's/^Nightly \([0-9-]\{10\}\) .*/\1/p')"
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { echo "need a full 40-character commit, got: $ref" >&2; exit 1; }

mkdir -p "$dir"
cd "$dir"
if [[ ! -d .git ]]; then
  git init -q
  git config core.autocrlf false
  git remote add origin https://github.com/horizon-rust/horizon.git
fi
git fetch -q --depth 1 origin "$ref"
git checkout -q --force FETCH_HEAD
git clean -q -fdx -e target
# One patch set per Minecraft line, newest first. git apply takes a whole set or
# nothing, so a set that does not fit leaves the tree untouched. Horizon's docs change
# almost daily and no build reads what the patches say there, so they stay as they are.
applied=""
for set in $(ls "$here/patches" | sort -rV); do
  if cat "$here/patches/$set"/*.patch | git apply --whitespace=nowarn --exclude='docs/*' - 2>/dev/null; then
    applied="$set"
    break
  fi
done
if [[ -z "$applied" ]]; then
  nightly="$ref"
  [[ "$ref" == "$(field target_commitish)" ]] && nightly="nightly-$date-${ref:0:7}"
  echo "no patch set in patches/ applies to Horizon $nightly" >&2
  exit 3
fi
echo "applied patches/$applied"

[[ "$build" == 1 ]] || exit 0

toolchain="$(cat tools/ci/rust-version)"
rustup toolchain install "$toolchain" --profile minimal ${target:+--target "$target"} >/dev/null
# Horizon's release build: version stamps, and a static C runtime on Windows.
if [[ -n "$date" && "$ref" == "$(field target_commitish)" ]]; then
  export HORIZON_VERSION="nightly-$date" HORIZON_NIGHTLY="$date ${ref:0:7}"
fi
case "${target:-$(rustc +"$toolchain" -vV | sed -n 's/^host: //p')}" in
  *windows*) export RUSTFLAGS="-C target-feature=+crt-static" ;;
esac
cargo +"$toolchain" build --release --locked ${target:+--target "$target"} \
  -p horizon-official --bin horizon-official
bin="target/${target:+$target/}release/horizon-official"
[[ -f "$bin.exe" ]] && bin="$bin.exe"
echo "built $dir/$bin"
