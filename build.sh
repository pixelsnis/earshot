#!/bin/zsh
# Builds Earshot.app for Apple silicon and Intel. "./build.sh test" also runs the sound checks.
set -e
cd "${0:A:h}"
mkdir -p build
APP=Earshot.app
# No Swift optimiser: Swift 6.4 miscompiled struct copies here and crashed. The audio path is C at -O2, so nothing slows down.
compile() { # architecture, output, Swift files...
  local arch=$1 out=$2; shift 2
  for c in dsp fit find; do clang -O2 -Wall -Wno-nullability-completeness -target $arch-apple-macos15.0 -c src/$c.c -o build/$c-$arch.o; done
  swiftc -Onone -swift-version 5 -target $arch-apple-macos15.0 -import-objc-header src/dsp.h $@ build/{dsp,fit,find}-$arch.o -framework Accelerate -o $out
}
if [[ $1 == test ]]; then compile $(uname -m) build/test src/EQ.swift src/Library.swift src/Profiles.swift test/main.swift && build/test; fi
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
for arch in arm64 x86_64; do compile $arch build/Earshot-$arch src/*.swift; done
lipo -create build/Earshot-arm64 build/Earshot-x86_64 -output $APP/Contents/MacOS/Earshot
cp Info.plist $APP/Contents/
cp data/* $APP/Contents/Resources/
# The menu bar uses the same drawing, cropped to its edges: six columns of 2 points each, as tall as its neighbours.
sed 's/viewBox="[^"]*" width="1024" height="1024"/viewBox="227 227 570 570" width="12" height="12"/' Earshot.icon/Assets/levels.svg > $APP/Contents/Resources/MenuBar.svg
# Assets.car carries every icon style for macOS 26 and later; the .icns beside it is for older versions.
xcrun actool Earshot.icon --compile $APP/Contents/Resources --app-icon Earshot --platform macosx --target-device mac \
  --minimum-deployment-target 15.0 --output-partial-info-plist build/icon.plist --errors --warnings > build/icon.log || { cat build/icon.log; exit 1; }
# A stable identity keeps the audio permission across rebuilds. Falls back to ad-hoc signing.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" $APP
echo "Built $APP"
