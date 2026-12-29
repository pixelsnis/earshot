#!/bin/zsh
# Builds Earshot.app. "./build.sh test" also runs the sound checks.
set -e
cd "${0:A:h}"
mkdir -p build
# No Swift optimiser: Swift 6.4 miscompiled struct copies here and crashed. The audio path is C at -O2, so nothing slows down.
FLAGS=(-Onone -swift-version 5 -target arm64-apple-macos15.0 -import-objc-header src/dsp.h)
clang -O2 -Wall -Wno-nullability-completeness -target arm64-apple-macos15.0 -c src/dsp.c -o build/dsp.o
if [[ $1 == test ]]; then swiftc $FLAGS src/EQ.swift test/main.swift build/dsp.o -o build/test && build/test; fi
APP=Earshot.app
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
swiftc $FLAGS src/*.swift build/dsp.o -o $APP/Contents/MacOS/Earshot
cp Info.plist $APP/Contents/
cp data/* $APP/Contents/Resources/
if [[ ! -f build/Earshot.icns ]]; then
  mkdir -p build/Earshot.iconset && swiftc icon.swift -o build/icon && build/icon build/Earshot.iconset
  iconutil -c icns build/Earshot.iconset -o build/Earshot.icns
fi
cp build/Earshot.icns $APP/Contents/Resources/
# A stable identity keeps the audio permission across rebuilds. Falls back to ad-hoc signing.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" $APP
echo "Built $APP"
