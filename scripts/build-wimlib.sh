#!/bin/bash
# Builds a universal, self-contained wimlib-imagex from the official source
# into build/wimlib. Needs only the Xcode Command Line Tools.
set -euo pipefail
version=1.14.5
sha256=84221a3abd5b91228f15f8e6065c335a336237b5738197b75bf419eea561a194
min_macos=13.0

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$root/build/wimlib"
if [ -x "$out/wimlib-imagex" ] && [ "$(cat "$out/VERSION" 2>/dev/null)" = "$version" ]; then exit 0; fi

# configure does not accept paths with spaces, so it runs in a temporary folder.
work="$(mktemp -d /tmp/sufur-wimlib.XXXXXX)"
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/src.tar.gz" "https://wimlib.net/downloads/wimlib-$version.tar.gz"
echo "$sha256  $work/src.tar.gz" | shasum -a 256 -c - >/dev/null

build() {
    local arch=$1 host=$2 dir="$work/$1"
    mkdir "$dir"
    tar xzf "$work/src.tar.gz" -C "$dir" --strip-components 1
    cd "$dir"
    # pkg-config is only consulted for FUSE and NTFS-3G, which are both off.
    PKG_CONFIG=/usr/bin/true ./configure --host="$host" --disable-shared --enable-static --without-fuse --without-ntfs-3g \
        CC="clang -arch $arch -mmacosx-version-min=$min_macos" > build.log 2>&1 \
        && make -j3 >> build.log 2>&1 || { tail -30 build.log >&2; return 1; }
}
build arm64 aarch64-apple-darwin & first=$!
build x86_64 x86_64-apple-darwin & second=$!
failed=0
wait "$first" || failed=1
wait "$second" || failed=1
[ "$failed" = 0 ] || { echo "wimlib build failed" >&2; exit 1; }

mkdir -p "$out"
lipo -create "$work/arm64/wimlib-imagex" "$work/x86_64/wimlib-imagex" -output "$out/wimlib-imagex"
strip -x "$out/wimlib-imagex"
codesign --force --sign - "$out/wimlib-imagex"
cp "$work/arm64/COPYING" "$out/COPYING"
cp "$work/arm64/COPYING.GPLv3" "$out/COPYING.GPLv3"
echo "$version" > "$out/VERSION"
