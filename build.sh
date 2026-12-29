#!/bin/zsh
# Builds Earshot.app for Apple silicon and Intel. "./build.sh test" also runs the sound checks.
set -e
cd "${0:A:h}"
mkdir -p build
APP=Earshot.app
# No Swift optimiser: Swift 6.4 miscompiled struct copies here and crashed. The audio path is C at -O2, so nothing slows down.
compile() { # architecture, output, Swift files...
  local arch=$1 out=$2; shift 2
  for c in dsp fit; do clang -O2 -Wall -Wno-nullability-completeness -target $arch-apple-macos15.0 -c src/$c.c -o build/$c-$arch.o; done
  swiftc -Onone -swift-version 5 -target $arch-apple-macos15.0 -import-objc-header src/dsp.h $@ build/{dsp,fit}-$arch.o -o $out
}
if [[ $1 == test ]]; then compile $(uname -m) build/test src/EQ.swift src/Library.swift src/Profiles.swift test/main.swift && build/test; fi
rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
for arch in arm64 x86_64; do compile $arch build/Earshot-$arch src/*.swift; done
lipo -create build/Earshot-arm64 build/Earshot-x86_64 -output $APP/Contents/MacOS/Earshot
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
