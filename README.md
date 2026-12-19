# hop

                       ![hop](docs/hop.png)

hop is a small Wayland terminal written in Hare. It opens Bash with white
text on a black background and a thin blinking cursor.

Build and run

On Arch Linux or CachyOS (Because i use Cachy as default):

```sh
sudo pacman -S --needed base-devel hare harec qbe wayland wayland-protocols \
    libxkbcommon freetype2 fontconfig ttf-dejavu
make
./hop
```

To install it for your user, run `make install PREFIX="$HOME/.local"`.

Arch users can install the package with `sudo pacman -S hop-terminal` after
the one-time setup in [packaging/arch/README.md](packaging/arch/README.md).

Settings

hop reads `~/.config/hop/config`. For example, if you want your usual
shell and color output:

```ini
shell=auto
theme=bunix
```

Press `Ctrl+Shift+R` to reload, or `Ctrl+Shift+B` to toggle the status bar.
Shell changes take effect in new windows.

See the [example config](examples/hop.conf) and [guide](docs/guide.md)
for shortcuts, splits and persistent sessions.

[MIT license](LICENSE)
