#!/usr/bin/env bash
# Check out Horizon (github.com/horizon-rust/horizon), apply the Neko Launcher
# patches and, with --build, build the game client the way Horizon's own
# release workflow does. Linux, macOS and Windows (Git Bash).
#
#   ./patch-neko.sh                      newest Horizon nightly into ./horizon
#   ./patch-neko.sh --build              ... and build horizon-client
#   ./patch-neko.sh --ref <commit> --dir <path> --target <rust triple> --build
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
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

# The newest nightly: its release names the date and the commit it was built from.
# A token (as in GitHub Actions) avoids the shared rate limit for anonymous calls.
token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
nightly_json="$(curl -fsSL ${token:+-H "Authorization: Bearer $token"} https://api.github.com/repos/horizon-rust/horizon/releases/tags/nightly)"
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
for patch in "$here"/patches/*.patch; do
  git apply --whitespace=nowarn "$patch"
  echo "applied $(basename "$patch")"
done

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
