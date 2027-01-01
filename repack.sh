#!/usr/bin/env bash
# repack.sh <upstream tag> <clients dir> <out dir>
#
# Download Horizon's nightly archives for <upstream tag> (nightly-<date>-<commit>),
# check them against Horizon's signed SHA256SUMS, and write each one to <out dir>
# with horizon-client replaced by the patched build found in
# <clients dir>/client-<archive>/ and the built-in voice chat's notice added. Also
# writes <out dir>/CLIENT_SHA256, the hash of the client inside each archive, and
# <out dir>/SHA256SUMS of all of them.
set -euo pipefail

upstream="$1"
here="$(cd "$(dirname "$0")" && pwd)"
clients="$(cd "$2" && pwd)"
for asset in horizon-windows-x64.zip horizon-linux-x86_64.tar.gz horizon-macos-arm64.zip; do
  [[ -d "$clients/client-$asset" ]] || { echo "no client was built for $asset" >&2; exit 1; }
done
mkdir -p "$3"
out="$(cd "$3" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"

# Horizon's release keys (crates/horizon-release-sign/release-keys.txt).
keys=(MU4oiIQcCxkZvbwSjjXs7SySCuM6ywRQ3nGaJYZG0gw= m++JJAsVOqwwVfOArWR4yvwctB7mxJbeapvFs2ZcUfw=)

# The upstream 26.3 release expired. Pin the checksums of the published Neko 4 repack.
if [[ "$upstream" == nightly-2026-12-20-c666da0 ]]; then
  base="https://github.com/alice-magic/horizon-neko/releases/download/$upstream-neko4"
  curl -fsSL -o SHA256SUMS "$base/SHA256SUMS"
  echo "0b0d52d1989150785a9f3c9667bbb21449335ab791da4eda1ad248eee7204763  SHA256SUMS" | sha256sum -c -
else
base="https://github.com/horizon-rust/horizon/releases/download/${HORIZON_RELEASE:-nightly}"
curl -fsSL -o SHA256SUMS "$base/SHA256SUMS"
curl -fsSL -o SHA256SUMS.v2.sig "$base/SHA256SUMS.v2.sig"

# The v2 signature covers "horizon release <dated tag>\n" + SHA256SUMS, so it
# fails if the rolling nightly moved on to another build meanwhile.
{ printf 'horizon release %s\n' "$upstream"; cat SHA256SUMS; } > message
verified=0
for sig in $(cat SHA256SUMS.v2.sig); do
  printf '%s' "$sig" | base64 -d > sig.bin 2>/dev/null || continue
  for key in "${keys[@]}"; do
    { printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; printf '%s' "$key" | base64 -d; } > key.der
    openssl pkey -pubin -inform DER -in key.der -out key.pem 2>/dev/null
    if openssl pkeyutl -verify -pubin -inkey key.pem -rawin -in message -sigfile sig.bin >/dev/null 2>&1; then
      verified=1
    fi
  done
done
[[ "$verified" == 1 ]] || { echo "Horizon's signature does not match $upstream" >&2; exit 1; }
echo "Horizon's signature for $upstream: OK"

fi

: > "$out/SHA256SUMS"
: > "$out/CLIENT_SHA256"
for folder in "$clients"/client-*; do
  asset="${folder##*/client-}"
  client="$(ls "$folder"/horizon-client*)"
  expected="$(awk -v a="$asset" '$2 == a || $2 == "*"a {print $1}' SHA256SUMS)"
  # Horizon publishes without an optional platform whose build failed; so do we.
  if [[ -z "$expected" && "$asset" =~ ^horizon-(windows-arm64|macos-x64)\.zip$ ]]; then
    echo "::warning::this nightly has no $asset"
    continue
  fi
  curl -fsSL -o "$asset" "$base/$asset"
  [[ -n "$expected" && "$(sha256sum "$asset" | cut -d' ' -f1)" == "$expected" ]] \
    || { echo "$asset does not match Horizon's SHA256SUMS" >&2; exit 1; }

  rm -rf unpacked && mkdir unpacked
  case "$asset" in
    *.zip) unzip -q "$asset" -d unpacked ;;
    *.tar.gz) tar -xzf "$asset" -C unpacked ;;
  esac
  top="$(ls unpacked)"
  [[ "$(ls unpacked | wc -l)" == 1 && -f "unpacked/$top/${client##*/}" ]] \
    || { echo "$asset: no $top/${client##*/}" >&2; exit 1; }
  cp "$client" "unpacked/$top/${client##*/}"
  chmod 755 "unpacked/$top/${client##*/}"
  # The 26.3 game has no voice chat.
  if [[ "$upstream" != nightly-2026-12-20-c666da0 ]]; then
    mkdir -p "unpacked/$top/LICENSES"
    cp "$here/LICENSES/proximity_voice.txt" "unpacked/$top/LICENSES/"
  fi
  rm -f "$out/$asset"
  case "$asset" in
    *.zip) (cd unpacked && zip -qry -X "$out/$asset" "$top") ;;
    *.tar.gz) tar -czf "$out/$asset" -C unpacked "$top" ;;
  esac
  (cd "$out" && sha256sum "$asset" >> SHA256SUMS)
  echo "$(sha256sum < "$client" | cut -d' ' -f1)  $asset" >> "$out/CLIENT_SHA256"
  echo "$asset: patched"
done
(cd "$out" && sha256sum CLIENT_SHA256 >> SHA256SUMS)
cat "$out/SHA256SUMS"
