# Packaging hop for Arch

The name `hop` is taken on the AUR, so the package is `hop-terminal`.
Run it with `hop`.

Run from the hop checkout with the three verified protocol XML files
in `build/`. For a new checkout without the system xdg-shell XML, use
`make protocols`. The release archive includes the pinned XML inputs so
the package build does not need network access.

## Prepare

For an offline local build, omit the owner. For publication, use the
actual GitHub owner of the public `hop` repository:

```sh
owner=KananMajidzada
bash packaging/arch/prepare.sh "$owner"
(cd build/arch && makepkg --cleanbuild --force)
```

Check `build/arch/PKGBUILD` and `.SRCINFO`. An ownerless build uses a
local source file and is **not** suitable for AUR submission.

## GitHub

Push the branch and release tag:

```sh
git push origin main
git push origin v0.1.0
```

## Signed repository on GitHub Releases

One binary repository serves pacman, yay and paru. No Pages site or AUR
account is required. Use a clean Arch build for public distribution.
Use a long-lived OpenPGP signing key you control. If you need one, run
`gpg --full-generate-key` locally. Identify the 40-character primary
fingerprint with `gpg --list-secret-keys --fingerprint`.

```sh
bash packaging/arch/release.sh YOUR_PRIMARY_FINGERPRINT
```

Create a [GitHub release](https://github.com/KananMajidzada/hop/releases/new)
for `v0.1.0`. Attach **every file** in the newly printed `release.XXXXXX`
directory, without renaming or zipping. This includes the exact source
archive with bundled protocols, the binary, databases, public key, checksums
and signatures. Mark it latest, not a prerelease. Repeat for future versions
using the same signing key. GitHub's automatic source archives do not
include the pinned XML files.

The 0.1.0 release is already published. Its signing key fingerprint is
`15CBF8E46E8F3C0CE4399577A60E898D01FB0F2A`. Check it through another
channel before trusting the key.

## Pacman without the AUR

From this checkout, install the built package directly:

```sh
sudo pacman -U ./build/arch/hop-terminal-0.1.0-3-x86_64.pkg.tar.zst
```

After publication users can download the `.pkg.tar.zst` asset from the
[release page](https://github.com/KananMajidzada/hop/releases) and run
`sudo pacman -U ./hop-terminal-0.1.0-3-x86_64.pkg.tar.zst` in that directory.
Repeat with a newer package to upgrade. Remove with `sudo pacman -R hop-terminal`.

### One-time client setup

Download the key, check its fingerprint against the one above, then trust it:

```sh
curl -fLO https://github.com/KananMajidzada/hop/releases/latest/download/hop-signing-key.asc
gpg --show-keys --fingerprint hop-signing-key.asc
sudo pacman-key --add hop-signing-key.asc
sudo pacman-key --lsign-key 15CBF8E46E8F3C0CE4399577A60E898D01FB0F2A
```

Append the contents of [hop-terminal.conf](hop-terminal.conf) to
`/etc/pacman.conf` once, after the official repositories. Run
`sudo pacman -Syu` to sync and upgrade. Then choose **one**:

```sh
sudo pacman -S hop-terminal
yay -S hop-terminal
paru -S hop-terminal
```

Start `hop` or read `man hop`. Normal system upgrades will pick up future
versions. To unsubscribe, remove the `[hop-terminal]` section and remove
the key with `sudo pacman-key --delete 15CBF8E46E8F3C0CE4399577A60E898D01FB0F2A`
if it is not used elsewhere.

## AUR

Use an AUR account with an SSH key registered at aur.archlinux.org.
Recheck package availability before creating the AUR repository. Test
the published source in a fresh directory with an empty source cache.

```sh
git clone ssh://aur@aur.archlinux.org/hop-terminal.git build/aur-hop-terminal
cp build/arch/PKGBUILD build/arch/.SRCINFO build/aur-hop-terminal/
cd build/aur-hop-terminal
makepkg --verifysource
makepkg --cleanbuild
git add PKGBUILD .SRCINFO
git commit -m 'Package hop 0.1.0'
git push origin master
```

Only the recipe and metadata go to the AUR. Official Arch repository
inclusion is a separate decision by Arch package maintainers.
