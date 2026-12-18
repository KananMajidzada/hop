# Publishing hop 0.1.0

The Arch package is `hop-terminal` because the AUR already has an
unrelated `hop` package. The executable and manual are both `hop`.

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

The public repository is `https://github.com/KananMajidzada/hop`. Review
`git status`, `git remote -v` and `git tag` before publishing. For a new
checkout with no commits, configure your author identity and prepare the
initial release as follows. Skip these setup steps if already done:

```sh
git add .gitignore ARCHITECTURE.md CHANGELOG.md LICENSE Makefile README.md ROADMAP.md \
  main.ha +test.ha bench bindings config display docs examples input integration \
  local packaging pty render terminal
git diff --cached --stat
git commit -m 'Release hop 0.1.0'
git branch -M main
git tag -a v0.1.0 -m 'hop 0.1.0'
git remote add origin https://github.com/KananMajidzada/hop.git
```

Publish from an authenticated checkout:

```sh
git push -u origin main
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
using the same signing key. Publish the expected fingerprint independently.
GitHub's automatic source archives do not include the pinned XML files.

## Pacman without the AUR

From this checkout, install the built package directly:

```sh
sudo pacman -U ./build/arch/hop-terminal-0.1.0-1-x86_64.pkg.tar.zst
```

After publication users can download the `.pkg.tar.zst` asset from the
[release page](https://github.com/KananMajidzada/hop/releases) and run
`sudo pacman -U ./hop-terminal-0.1.0-1-x86_64.pkg.tar.zst` in that directory.
Repeat with a newer package to upgrade. Remove with `sudo pacman -R hop-terminal`.

### One-time client setup after publication

Download the public key and compare its full fingerprint against the
maintainer's independently published fingerprint before trusting it:

```sh
curl -fLO https://github.com/KananMajidzada/hop/releases/latest/download/hop-signing-key.asc
gpg --show-keys --fingerprint hop-signing-key.asc
sudo pacman-key --add hop-signing-key.asc
sudo pacman-key --lsign-key VERIFIED_PRIMARY_FINGERPRINT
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
the key with `sudo pacman-key --delete VERIFIED_PRIMARY_FINGERPRINT`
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
git commit -m 'Initial release: hop-terminal 0.1.0-1'
git push origin master
```

Only the recipe and metadata go to the AUR. Official Arch repository
inclusion is a separate decision by Arch package maintainers.
