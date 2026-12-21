#!/usr/bin/env bash
# Builds the app on this Mac for the newest tag, uploads the zip to its GitHub release and writes the cask into the slytech tap.
set -euo pipefail
cd "$(dirname "$0")/.."
name=slycbar
app=slycbar.app
tag="$(git describe --tags --abbrev=0)"
version="${tag#v}"
out="$PWD/.build/dist"
mkdir -p "$out"
swift build -c release --product "$name"
".build/release/$name" pack "$out"
zip="$out/$name-$version-arm64.zip"
ditto -c -k --keepParent "$out/$app" "$zip"
gh release upload "$tag" "$zip" --clobber -R "SlyOtis/$name"
sha="$(shasum -a 256 "$zip" | cut -d' ' -f1)"
tap="$out/tap"
if [ -d "$tap/.git" ]; then
	git -C "$tap" fetch -q origin
	git -C "$tap" reset -q --hard origin/main
else
	git clone -q git@github.com:SlyOtis/homebrew-slytech.git "$tap"
fi
mkdir -p "$tap/Casks"
sed -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" "packaging/homebrew/Casks/$name.rb" > "$tap/Casks/$name.rb"
git -C "$tap" add "Casks/$name.rb"
git -C "$tap" diff --cached --quiet || git -C "$tap" commit -qm "$name $version"
git -C "$tap" push -q origin HEAD:main
echo "released $name $version to the slytech tap"
