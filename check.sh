#!/usr/bin/env bash
# check.sh <release tag> <archive>
#
# Start the game in <archive> of this repository's release <release tag> on a server of its own, with voice
# chat on, and have it join. Everything is written to the current directory: about 2 GB with Minecraft's files,
# which come from Mojang, as the launcher gets them.
set -euo pipefail

tag="$1" asset="$2"
root="$(pwd -W 2>/dev/null || pwd)"

gh release download "$tag" --pattern "$asset"
mkdir game files
case "$asset" in
  # GitHub's Windows has no unzip.
  *windows*) 7z x "$asset" -ogame > /dev/null ;;
  *.zip) unzip -q "$asset" -d game ;;
  *.tar.gz) tar -xzf "$asset" -C game ;;
esac
game="$root/$(dirname "$(find game -name 'horizon-prepare*' -type f)")"

get() { curl -fsSL --retry 5 --retry-all-errors "$@"; }
version="$(jq -r .minecraft.version "$game/research-lock.json" | tr -d '\r')"
manifest="$(jq -r .minecraft.manifest_sha1 "$game/research-lock.json" | tr -d '\r')"
cd files
get -o version.json "https://piston-meta.mojang.com/v1/packages/$manifest/$version.json"
index="$(jq -r .assetIndex.id version.json | tr -d '\r')"
get --create-dirs -o "assets/indexes/$index.json" "$(jq -r .assetIndex.url version.json | tr -d '\r')"
{
  jq -r '.downloads | to_entries[] | select(.key == "client" or .key == "server") | "\(.value.sha1) \(.key).jar \(.value.url)"' version.json
  jq -r '.libraries[].downloads.artifact // empty | "\(.sha1) libraries/\(.path) \(.url)"' version.json
  jq -r '.objects[].hash | "\(.) assets/objects/\(.[:2])/\(.) https://resources.download.minecraft.net/\(.[:2])/\(.)"' "assets/indexes/$index.json"
} | tr -d '\r' | sort -u > list
awk '{ printf "url = \"%s\"\noutput = \"%s\"\n", $3, $2 }' list | get --parallel --parallel-max 48 --create-dirs --config -
awk '{ print $1 "  " $2 }' list | "$(command -v shasum || command -v sha1sum)" -c --quiet
cd "$root"
"$game/horizon-prepare" --prepare --server-jar "$root/files/server.jar" --version-json "$root/files/version.json" \
  --client-jar "$root/files/client.jar" --libraries-dir "$root/files/libraries" --assets-dir "$root/files/assets" \
  --output "$root/resources" --complete | tail -n 3

# Neither is called with its output sent elsewhere where it can end this script: a Mac's old bash would send
# what the trap says there as well.
server() { "$game/horizon-server" --dir "$root/server" "$@"; }
player="$root/player"
control() { "$game/horizon-ctl" --socket "$player/control.sock" --timeout 600 "$@"; }
mkdir player
trap 'status=$?; (( status == 0 )) || { server logs -n 60; tail -n 60 player/logs/latest.log; } || true; server stop || true; exit "$status"' EXIT
server init --eula --world world --level-type minecraft:flat --port 25570 --no-whitelist --offline --yes
server config set "engine.resources=$root/resources"
server start
for _ in {1..60}; do server cmd list > /dev/null 2>&1 && break; sleep 1; done

export HORIZON_HOME="$player" HORIZON_LAUNCHER_HOME="$player/launcher" XDG_DATA_HOME="$player/data" XDG_CONFIG_HOME="$player/config"
export HORIZON_NO_AUDIO=1 HORIZON_LAUNCHER_NO_SELF_UPDATE=1
# What an instance with voice chat ships.
: > player/proximity-voice.txt
control launch --game "$(ls "$game"/horizon-client*)" --offscreen --server 127.0.0.1:25570 --name Player --wait \
  --resources "$root/resources" --game-dir "$player" --home "$player"
control screenshot "$root/joined.png"
sleep 10
server cmd list | tee players.txt
grep -q Player players.txt
control status
# It may be gone before its answer is through.
control quit || true
