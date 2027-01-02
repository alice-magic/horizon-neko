# horizon-neko

[Horizon](https://github.com/horizon-rust/horizon) as Neko Launcher runs it: each Horizon
nightly with the small patch in [`patches/`](patches/), so the launcher can name the game
and learn when it joins a server. Horizon is an unofficial fan project, not affiliated with
Mojang or Microsoft; neither is this repository affiliated with the Horizon project.

## What the patch changes

Revision 5 grants the enabled Figura Wasm mod (id `figura`, manifest property `network = true`) HTTP and WebSocket access to public addresses. Install Figura only from a trusted source. Account sign-in is limited to the HTTPS authentication endpoints at `figura.furi.moe`. The local network test switch is disabled in release builds.

Revision 6 backports Horizon's thread CPU-time budget fix to Minecraft 26.3 (upstream commit 5dd059f27b). A descheduled game thread keeps its hook budget, with the existing CPU budget and wall-clock backstop still enforced. Minecraft 26.4 already contains this fix.

Revision 8 stops a mod for a hook's wall-clock time only after 60 seconds, not after 5 (Minecraft 26.4): a file that a busy disk kept waiting for longer than that stopped Figura until the next start. The budget of 100 ms of CPU time is as before.

The 2026-12-20 upstream archives expired. Rebuilding that version uses the Neko 4 archives with their pinned SHA256SUMS digest.

Launcher environment variables:

| Variable | Effect | Without it |
|---|---|---|
| `HORIZON_WINDOW_TITLE` | The window's title | `Horizon` |
| `HORIZON_CLIENT_BRAND` | The brand sent to servers that are not Horizon (Horizon servers still get `horizon`) | `vanilla` |
| `HORIZON_DEBUG_LABEL` | Text after the version on the debug screen (F3) | nothing |
| `HORIZON_JOIN_NOTIFY=stdout` | After the session service accepts a join, print `@horizon-joined <server hash>` on standard output | nothing |
| `HORIZON_PLAYER_MARK_ICON` | A PNG (at most 64x64) drawn before marked players' names in the tab list and on name tags | no mark |
| `HORIZON_PLAYER_MARK_LIST` | A text file of player UUIDs, one per line, that marks those players; reread when it changes | no mark |

Neko Launcher sets all of them. The server hash is the one the game already sends to
Mojang's session service when it joins an online-mode server.

The patch also adds one option, listed by `horizon-client --launch-api`. With `--mods-stdin`
the game reads content and wasm mods from standard input, before the session JSON, and keeps
them in memory:

```text
"HZNMODS1\n"                    9 bytes
u32                             the number of mods, 0 to 64 (integers are big endian)
for each mod:
  u16, then the path in UTF-8   horizon-mods/<name>.hmod, each name (1 to 200 characters) once
  32 bytes                      the SHA-256 of the package
  u64, then the package         1 byte to 128 MiB; all packages together at most 512 MiB
```

While such a mod is loaded the game writes no module, sprite, image or recipe cache and
refuses F3+S and `render-capture`. Only the merged block, item and world generation tables
(`.horizon-cache/mod-content`) are on disk; the game removes them as it exits (a crash leaves
them). A frame that breaks a rule and a native mod end the start with exit code 2.

There is no copy on disk, but the mods are in the game's memory: whoever can read that memory
can read them. On Windows a launcher can restrict access to the process against that. The game
still joins servers then; agent control and Play with Friends do not work.

### Voice chat

The game has [Proximity Voice](https://playhorizon.dev/mods/proximity_voice) 0.5.4 built in, a
voice chat client for servers with Plasmo Voice 2.x: it is a native mod, and Neko Launcher takes
none. It is only there when the folder the game is started in holds a file named
`proximity-voice.txt`, whatever is in it. Without that file nothing changes. With it,
`mod.proximity_voice:false` in `horizon-mods.txt` turns the mod off again.

The game opens the microphone when it joins a server with voice chat, and sends sound only while
the player holds the talk key (Left Alt). In the voice menu (V) they can choose to be heard
whenever they speak, or from one press of the key to the next. Turning voice chat off closes the
microphone.

Add-ons of Plasmo Voice on the server or its proxy, such as groups and broadcast, each have their
own key and choices in that menu. None of these keys is set at first: nothing the player says goes
there until they set one, or choose "As proximity" or "Voice".

## Build it yourself

Linux and macOS, or Git Bash on Windows:

```sh
./patch-neko.sh            # newest Horizon nightly in ./horizon, patched
./patch-neko.sh --build    # ... and build it: horizon/target/release/horizon-official
```

Windows (cmd):

```bat
.\patch-neko.bat --build
```

Options: `--ref <commit>` (a full commit of horizon-rust/horizon), `--dir <path>`,
`--target <Rust target triple>`. The build needs git, curl and rustup; the script installs
the Rust toolchain Horizon pins. On Linux, first install
`libasound2-dev libudev-dev cmake libxcursor-dev libxi-dev libxrandr-dev libxss-dev libxtst-dev`.

## Patch sets

Each folder in [`patches/`](patches/) holds the same changes for one Minecraft line
(`26.3`, `26.4`, ...). `patch-neko` tries the newest line first and takes the first set that
applies as a whole; when none does, it changes nothing and exits with code 3.

When Horizon changes code a set touches, rebase that set. When Horizon moves to a new
Minecraft line and the newest set no longer applies, add a folder and keep the older ones:
they are the source of the builds already released.

## Releases

[`build.yml`](.github/workflows/build.yml) checks for a new Horizon nightly every three
hours. It builds the patched game client on Windows, Linux and macOS, takes Horizon's own
nightly archives (after checking Horizon's signature) and replaces only `horizon-client`
in them. `CLIENT_SHA256` lists the SHA-256 of the client inside each archive, one line per
archive (`<sha256>  <archive>`), and `SHA256SUMS` covers the archives and that file, so a
launcher can check an installed client.

The result is a release here named `nightly-<date>-<commit>-neko<revision>`, where the
revision is [`PATCH_REVISION`](PATCH_REVISION). Neko Launcher installs these builds from its
own CDN, signed with its own key.

There is one revision for all sets. Raise it only to build the current nightly again,
because the patches it was released with changed. A new set, or a set rebased for a nightly
that has no release yet, needs no new revision.

Horizon keeps its last nightlies as releases named after their dates. To build one of those,
for example to give a Minecraft line that has moved on a new revision, run the workflow by
hand with `nightly` set to that release (`nightly-2026-12-20`). The newest nightly stays the
latest release, so Neko Launcher's workflow "Horizon mirror" has to be run with the new tag then.

Before anything is built, the workflow checks that a patch set applies to the nightly. If
none does, it opens an issue named after that nightly and builds nothing.

A release is a pre-release until [`check.yml`](.github/workflows/check.yml) has started its game
on Windows, Linux and macOS and had it join a server. Neko Launcher passes pre-releases over, so
players keep the build they have when a new one doesn't start; an issue then says which, and how
to try again.

## License

Horizon is licensed under the [GNU LGPL, version 3 or later](LICENSE) (with the
[GNU GPL, version 3](LICENSES/GPL-3.0.txt) it builds on); so are the patches and the
builds made from them, but for the voice chat (`0006-voice-chat.patch`): that is under the LGPL,
version 3 only, with parts under the BSD 3-Clause license
([notice](LICENSES/proximity_voice.txt), also in each archive). The complete source of each
build is the Horizon commit its release names plus the patches in this repository at the
release's commit.
