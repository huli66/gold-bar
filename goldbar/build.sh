#!/bin/sh
# ./build.sh [macos|windows|all]，VERSION 可由发布标签传入。
set -eu
cd "$(dirname "$0")"
VERSION=${VERSION:-0.3.0}
if ! printf '%s\n' "$VERSION" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
	echo "版本号应为 X.Y.Z" >&2
	exit 1
fi
mkdir -p dist
stage=$(mktemp -d "$PWD/.goldbar-build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM

build_macos() {
	arch=$(go env GOARCH)
	image_dir="$stage/image"
	app="$image_dir/GoldBar.app"
	mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
	cp assets/GoldBar.icns "$app/Contents/Resources/"
	# 设置 Apple SDK 的部署目标，避免继承构建机器的 macOS 版本。
	MACOSX_DEPLOYMENT_TARGET=13.0 CGO_ENABLED=1 go build -trimpath -ldflags="-s -w" -o "$app/Contents/MacOS/goldbar" .
	cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>goldbar</string>
	<key>CFBundleIconFile</key><string>GoldBar.icns</string>
	<key>CFBundleIdentifier</key><string>local.goldbar</string>
	<key>CFBundleName</key><string>GoldBar</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
	codesign --force --sign - "$app"
	codesign --verify --strict "$app"
	out="GoldBar-$VERSION-macos-$arch.dmg"
	dmgbuild -s assets/installer.py -D app="$app" GoldBar "$stage/$out"
	hdiutil verify -quiet "$stage/$out"
	if [ -e GoldBar.app ]; then mv GoldBar.app "$stage/previous.app"; fi
	mv "$app" GoldBar.app
	mv "$stage/$out" "dist/$out"
	echo "$PWD/dist/$out"
}

build_windows() {
	# Isolate the generated COFF resource so parallel builds cannot share a version.
	mkdir "$stage/windows"
	cp ./*.go go.mod go.sum "$stage/windows/"
	go run github.com/tc-hib/go-winres@v0.3.3 simply --arch amd64 --manifest none \
		--product-name GoldBar --file-version "$VERSION" --product-version "$VERSION" \
		--out "$stage/windows/rsrc"
	(cd "$stage/windows" && CGO_ENABLED=0 GOOS=windows GOARCH=amd64 go build -trimpath \
		-ldflags="-s -w -H=windowsgui" -o "$stage/GoldBar.exe" .)
	out="GoldBar-$VERSION-windows-amd64.zip"
	(cd "$stage" && zip -q -9 "$out" GoldBar.exe)
	unzip -tq "$stage/$out"
	mv "$stage/$out" "dist/$out"
	echo "$PWD/dist/$out"
}

case "${1:-macos}" in
	macos) build_macos ;;
	windows) build_windows ;;
	all) build_macos; build_windows ;;
	*) echo "用法: $0 [macos|windows|all]" >&2; exit 1 ;;
esac
