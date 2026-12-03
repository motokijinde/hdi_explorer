#!/bin/sh
# HDI Explorer をビルドして build/HDIExplorer.app を作る
set -e
cd "$(dirname "$0")"
# Apple シリコンと Intel の両方で動くように、CPU ごとにビルドして 1 つにまとめる
for ARCH in arm64 x86_64; do
	swift build -c release --product HDIExplorer --triple $ARCH-apple-macosx14.0
done
APP=build/HDIExplorer.app
mkdir -p "$APP/Contents/MacOS"
# 起動中のアプリを上書きすると署名チェックで落ちるため、新しいファイルを作って差し替える
lipo -create -output "$APP/Contents/MacOS/HDIExplorer.new" \
	.build/arm64-apple-macosx/release/HDIExplorer \
	.build/x86_64-apple-macosx/release/HDIExplorer
mv -f "$APP/Contents/MacOS/HDIExplorer.new" "$APP/Contents/MacOS/HDIExplorer"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# 日本語と英語に対応していることを macOS に知らせる（Mac の言語に合わせて画面の言葉が切り替わる）
cp -R Localization/en.lproj Localization/ja.lproj "$APP/Contents/Resources/"
# Finder が付ける情報が残っていると署名できないので消す
xattr -cr "$APP"
codesign --force -s - "$APP"
echo "$APP"
