# hop — a small, fast terminal written in Hare

A lightweight native Wayland terminal emulator written in Hare. **0.1.0**
is a working Linux x86-64 MVP, tested on CachyOS. MIT licensed.

hop starts a shell in a single window. It implements its own streaming VT
parser, scrollback and software renderer. It uses FreeType, Fontconfig,
libxkbcommon and Wayland shared memory. No GUI toolkit, GPU or X server
is required.

## Build and run

Arch/CachyOS packages (run the package command as root if needed):

```sh
pacman -S --needed base-devel hare harec qbe wayland wayland-protocols libxkbcommon freetype2 fontconfig ttf-dejavu
```

Tested with Hare 0.26.0.1. `hare`, `harec`, `qbe` and `wayland-scanner`
must be on PATH. The Makefile detects `~/.local/src/hare/stdlib` as well
as the system location. Set `HAREPATH` for other installations.
If only `wayland-protocols` is missing, `make protocols` fetches and
checksum-verifies protocol XML into `build/` using curl. The build also
fetches missing decoration and layer-shell XML there.

```sh
make
make check
./hop
./hop -e bash
./hop -e sh -c 'echo hello; read answer'
./hop -o font-size=14 -o 'background=#161620' -e vim
```

Run in a Wayland session with xdg-shell, wl_shm and wl_compositor v4+.
`./hop` starts `/bin/bash`. Set `shell=auto` to follow `$SHELL` with a
`/bin/sh` fallback, or specify another executable. `-e` takes the rest of
the command line verbatim. The window closes when the command exits;
hop returns its status. See `./hop --help`, `./hop --version` and
[hop(1)](docs/hop.1).

`make run`, `make debug`, `make release` (stripped), and `make clean` are
available. To install for one user:

```sh
make install PREFIX="$HOME/.local"
# To remove the same installation:
make uninstall PREFIX="$HOME/.local"
```

`PREFIX` defaults to `/usr/local`. Packaging can use
`make install DESTDIR="$PWD/build/pkg" PREFIX=/usr`.

## Configuration

Try [the optional features](examples/hop.conf) without installing settings:

```sh
./hop --config examples/hop.conf --check-config
./hop --config examples/hop.conf --list-keys
./hop --config examples/hop.conf
```

Compare `./hop --print-defaults` and `examples/hop.conf` with your own
`$XDG_CONFIG_HOME/hop/config` or `~/.config/hop/config`. Merge only the
desired lines in your editor. Validate with `./hop --check-config`, then
press **Ctrl+Shift+R** to reload. A bad file leaves live settings intact.
Toggles never rewrite the file. The older [explicit palette](examples/config)
also works. The format is
UTF-8, up to 64 KiB. Use one `key=value` per line. Empty lines and
whole-line `#` comments are ignored. Invalid entries produce diagnostics.
Repeat `-o key=value` to override individual settings. Send `SIGUSR1`
to the hop process to reload the file, reapply overrides and reset zoom.

Defaults: 100×30 cells, monospace 12 pt, 4 px padding, white on black,
thin blinking white cursor and 10,000 history lines. Compositor sizing takes
precedence. Font size accepts 5–72, padding 0–128, scrollback 0–100000,
opacity 0–1 and cursor-style `block`, `bar` or `underline`. Colors are
`#RRGGBB`; `color0` through `color15` set the ANSI palette.
`theme` accepts onyx (default), meadow, paper, amber, phosphor and bunix.
Onyx renders text white on black, including ANSI, 256-color and true-color
output. Inverse video still swaps the two colors. Choose `theme=bunix`
or another color theme to use application colors and the ANSI palette.
Explicit foreground and background colors, including `bg` and `fg` aliases, win regardless of order.
Comment out explicit colors to see a theme's own values.

`minimal-status-bar=true` enables Ctrl+Shift+B. The row starts hidden
unless `status-bar-visible=true`. Use `status-bar-position=top` or `bottom`;
`status-bar-height` is a minimum in logical pixels, at least one font row.
`status-bar-left` and `status-bar-right` are ordered comma lists of
`cwd,git,shell,exit,duration`, or `none`. Unknown values are omitted.
Local directories come from the PTY leader's `/proc` entry. Prompt
notifications refresh the directory and cached branch. Git runs
asynchronously only for a visible Git field. Without integration, toggle
the row to refresh after changing directories.

## Controls

| Action | Binding |
| --- | --- |
| Select | Left drag; hold Shift to bypass application mouse mode |
| Copy / paste | Ctrl+Shift+C / Ctrl+Shift+V |
| Scroll | Wheel or Shift+PageUp / Shift+PageDown |
| Zoom in / out / reset | Ctrl+Shift+Plus / Ctrl+Minus / Ctrl+0 |
| New shell window | Ctrl+Shift+N |
| Fullscreen | F11 |

Ctrl+C and Ctrl+D go to the foreground application. F11 is reserved.
The clipboard uses the Wayland data device. Pasting supports bracketed
mode, discards NUL and ESC, and rejects transfers over 1 MiB. OSC 52
clipboard access and automatic URL opening are disabled.

## Optional controls

`examples/hop.conf` enables the following shortcuts except dropdown and
Burrow. Use `bind-…=none` to unbind. Chords are case-insensitive; disabled
features release their shortcuts. Two active actions cannot share a key.

| Ctrl+Shift plus | Action |
| --- | --- |
| B / R | Toggle status / reload (enabled by default) |
| Z | Zen: hide status, marks and decorations where allowed; independent of F11 |
| Y | Quick Copy: arrows or hjkl, Space anchors, Enter copies, Escape cancels |
| P | Peek: arrows, j/k, PageUp/PageDown or wheel; Escape restores the original view or live output |
| M / Up / Down | Toggle marks / previous / next prompt |
| J / H | Jump (directories) / Trail (commands); type to filter, Up/Down to select, Escape cancels |
| D / E | Split right / below |
| Left / Right / W | Cycle focus / close focused pane; Enter confirms active jobs, Escape cancels |
| A / U | Open the default Burrow in another window / detach the focused Burrow |

One split pair per window. Click to focus. Ctrl+Alt+arrows resize the
divider. Each pane has its own PTY, screen and scrollback. Turning off
splits hides the other pane without killing its job. Re-enable to see it
again. Quick Copy and Peek use primary scrollback; expired rows cannot
be recovered.

### Shell integration

Source the matching file in an interactive shell. Omit `HOP_TRAIL=1` for
prompt events without command text. Use your actual repository path:

```sh
# Bash
HOP_TRAIL=1; source /absolute/path/to/hop/integration/hop.bash
# Zsh
HOP_TRAIL=1; source /absolute/path/to/hop/integration/hop.zsh
# Fish
set -g HOP_TRAIL 1; source /absolute/path/to/hop/integration/hop.fish
```

For automatic setup add the appropriate line yourself to `.bashrc`,
`.zshrc` or `~/.config/fish/config.fish`. To remove, delete that line
and start a fresh shell. hop never edits shell files. Hooks send OSC 133
prompt, start and completion events, and optionally OSC 777;hop with
accepted single-line history. OSC 7 is a refresh hint, not a trusted path.
Without hooks, marks, completion data and Trail may be unavailable.
Marks are gray, green or red for unknown, success or failure.
`jump-limit` and `trail-limit` bound in-memory lists per pane (0 disables,
maximum 4096). Disable a feature to clear its list. There is no hop
history file. The shell's history policy remains separate.

Enter inserts a selection for review at an idle Bash, Zsh or Fish prompt
with bracketed paste enabled, **without** a newline. Otherwise it copies
to the clipboard. Paths with quotes or backslashes use clipboard fallback.

### Dropdown

Set `dropdown=true` and run `./hop --toggle-dropdown`. Repeat to hide or
show the separate shell. F12 is local to an enabled hop window. For global
access, bind `/absolute/path/to/hop/hop --toggle-dropdown` in your
compositor (include `--config PATH` if needed). On layer-shell v4 the
window is top-anchored with `dropdown-height-percent=45` on the first
output. Otherwise the compositor places a regular `hop-dropdown` window.
Exit the shell to stop it.

### Burrow

Set `burrow=true` or use per-command overrides:

```sh
./hop -o burrow=true --burrow work         # create or reattach
./hop -o burrow=true --start-session job -e bash  # detached
./hop --list-sessions
./hop -o burrow=true --attach job
./hop --stop-session job
```

Ctrl+Shift+U or closing the viewer detaches; exiting the session shell
ends it. Plain windows are not persistent. Only explicit creation starts
an owner. One viewer per session, names of 1–32 ASCII letters, digits,
`_` or `-`, private `XDG_RUNTIME_DIR`, same-UID peer checks. The owner
retains the last 64 KiB of raw output in memory, not a full screen
snapshot. Long output may start mid-sequence on reconnect; redraw a
full-screen application if necessary. Sessions do not survive reboot or
termination of the user's processes at logout. An unlocked stale socket
is replaced on next start.

## Verification

- `make test`: independent Hare terminal, PTY and configuration suites.
- `make check`: also builds hop, checks CLI, renders into memory with a
  real font and validates the desktop entry if `desktop-file-validate` exists.
- `make test-wayland`: isolated headless Weston smoke test (tested with
  Weston 15; install with `pacman -S --needed weston`). Checks configure,
  title, buffer release and teardown. No desktop input injection.
- `make bench`: release-mode parser/grid benchmark, excluding PTY and rendering.

See [PROGRESS.md](PROGRESS.md) for observed results.

## Scope and limitations

- `TERM=xterm-256color`, `COLORTERM=truecolor` describe the compatibility
  target. Common CSI, DEC modes, alternate screen, colors, cursor reports,
  bracketed paste, focus and mouse reports work. This is a subset: no
  graphics protocols, programmable palette, full VT conformance or shell
  integration. DCS payloads are skipped.
- Unicode uses libc character widths, one combining mark per cell and
  bounded font fallback. No shaping, color emoji, IME or full grapheme
  support. Edits that split a wide character clear the broken pair.
- No line reflow on resize; wide lines may be cropped. History is capped
  at 4,194,304 cells. Grid limit: 1024×512, buffer limit: 8192 per axis.
- Integer scaling, one seat and one window per process.
  `--decorations=auto` and `server` prefer compositor decorations with a
  client fallback. `client` requests hop's title bar; `none` hides it.
  The compositor has final say. Set `title=hop` or `decorations=auto` in config.
  No primary selection, tabs, fractional scale or GPU backend.
