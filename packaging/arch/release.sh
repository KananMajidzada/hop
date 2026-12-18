#!/bin/bash
# Stage signed assets for one GitHub release. Never upload or push.
set -euo pipefail
export LC_ALL=C
if [[ $# != 1 || ! $1 =~ ^[[:xdigit:]]{40}$ ]]; then
	echo "usage: bash packaging/arch/release.sh PRIMARY_KEY_FINGERPRINT" >&2
	exit 2
fi
key=${1^^}
cd build/arch
version=$(awk '$1 == "pkgver" {print $3}' .SRCINFO)
rel=$(awk '$1 == "pkgrel" {print $3}' .SRCINFO)
src="hop-$version.tar.gz"
pkg="hop-terminal-$version-$rel-x86_64.pkg.tar.zst"
grep -Fq "source = https://github.com/KananMajidzada/hop/releases/download/v$version/$src" .SRCINFO ||
	{ echo 'Run prepare.sh KananMajidzada first.' >&2; exit 1; }
hash=$(awk '$1 == "sha256sums" {print $3}' .SRCINFO)
echo "$hash  $src" | sha256sum -c -
[[ $(pacman -Qp "$pkg") == "hop-terminal $version-$rel" ]]
out=$(mktemp -d release.XXXXXX)
cp "$src" "$pkg" "$out/"
cd "$out"
sign() {
	gpg --local-user "$key" --detach-sign --output "$1.sig" "$1"
	gpg --verify "$1.sig" "$1"
}
gpg --armor --export-options export-minimal --export "$key" >hop-signing-key.asc
[[ -s hop-signing-key.asc ]]
sign "$pkg"
repo-add hop-terminal.db.tar.gz "$pkg"
# GitHub release assets must be regular files, not repo-add symlinks.
for suffix in db files; do
	mv -fT "hop-terminal.$suffix.tar.gz" "hop-terminal.$suffix"
	sign "hop-terminal.$suffix"
done
sha256sum "$src" "$pkg" hop-terminal.db hop-terminal.files hop-signing-key.asc >SHA256SUMS
sign SHA256SUMS
echo "Signed release assets: $PWD"
echo "Publish this primary fingerprint separately: $key"
