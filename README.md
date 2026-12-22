# horizon-neko

[Horizon](https://github.com/horizon-rust/horizon) as Neko Launcher runs it: each Horizon
nightly with the small patch in [`patches/`](patches/), so the launcher can name the game
and learn when it joins a server. Horizon is an unofficial fan project, not affiliated with
Mojang or Microsoft; neither is this repository affiliated with the Horizon project.

## What the patch changes

Nothing, unless the launcher that starts Horizon sets these environment variables:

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
the Rust toolchain Horizon pins. On Linux, install the ALSA and udev headers
(`libasound2-dev libudev-dev`) first.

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
in them. The result is a release here named `nightly-<date>-<commit>-neko<revision>`,
where the revision is [`PATCH_REVISION`](PATCH_REVISION). Neko Launcher installs these
builds from its own CDN, signed with its own key.

There is one revision for all sets. Raise it only to build the current nightly again,
because the patches it was released with changed. A new set, or a set rebased for a nightly
that has no release yet, needs no new revision.

Before anything is built, the workflow checks that a patch set applies to the nightly. If
none does, it opens an issue named after that nightly and builds nothing.

## License

Horizon is licensed under the [GNU LGPL, version 3 or later](LICENSE) (with the
[GNU GPL, version 3](LICENSES/GPL-3.0.txt) it builds on); so are the patches and the
builds made from them. The complete source of each build is the Horizon commit its
release names plus the patches in this repository at the release's commit.
