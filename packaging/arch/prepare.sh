#!/bin/bash
# Run from the project root. No network writes or Git configuration changes.
set -euo pipefail
version=0.1.0
archive="hop-$version.tar.gz"
out=build/arch
mkdir -p "$out"
url=
source=$archive
if [[ $# == 1 && $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}$ ]]; then
	url="https://github.com/$1/hop"
	source="$url/releases/download/v$version/$archive"
elif [[ $# != 0 ]]; then
	echo "usage: bash packaging/arch/prepare.sh [github-owner]" >&2
	exit 2
fi

# Include the pinned protocol definitions so makepkg never fetches build inputs.
sha256sum --check <<'EOF'
9d9e27038ca722f159a361293f8c6cd270dab907ab52de5b8ecfbb8d6b9651c2  build/xdg-shell.xml
73101094eedd2295ac48972a2562d6f99881fee68f3d4d403675837434ab7c70  build/decoration.xml
996b8c66e1c2276c443336d4cb174634e8e5948823779042f244930525b79cc2  build/layer.xml
EOF
export LC_ALL=C
tar --sort=name --mtime='@0' --owner=0 --group=0 --numeric-owner \
	--mode='u=rwX,go=rX' --transform="s,^,hop-$version/," -cf - \
	LICENSE README.md CHANGELOG.md ARCHITECTURE.md ROADMAP.md Makefile \
	main.ha +test.ha {bench,config,display,input,local,pty,render,terminal}/*.ha \
	bindings/*.c bindings/*.h docs/hop.1 docs/hop.desktop \
	examples/config examples/hop.conf integration/hop.* \
	build/{xdg-shell,decoration,layer}.xml | gzip -n >"$out/$archive.tmp"
mv "$out/$archive.tmp" "$out/$archive"
hash=$(sha256sum "$out/$archive")
sed -e "s|@URL@|$url|" -e "s|@SOURCE@|$source|" \
	-e "s|@SHA256@|${hash%% *}|" packaging/arch/PKGBUILD.in >"$out/PKGBUILD"
cd "$out"
makepkg --printsrcinfo >.SRCINFO
sha256sum "$archive" >SHA256SUMS
if [[ -z $url ]]; then
	echo 'Local build only. Supply the GitHub owner before publishing to AUR.'
fi
