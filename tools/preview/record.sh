#!/bin/zsh
# Records docs/preview.webp, the animation in the README. Needs Xcode, Node 20.19 or later, Google Chrome and "brew install webp".
set -e
cd "${0:A:h}/../.."
HERE=tools/preview WORK=build/preview CORE=EarshotCore
KIT=$WORK/skills/stageshow REPO=https://github.com/benjitaylor/skills.git VERSION=299140fafd08df55a9c234e610c3f64af3f45531
for tool in node img2webp; do command -v $tool >/dev/null || { echo "$tool is missing" >&2; exit 1; }; done
mkdir -p $WORK

# The Stageshow kit draws the desktop, window and cursor. It is fetched rather than kept here, always at the same version.
if [[ $(git -C $WORK/skills rev-parse HEAD 2>/dev/null) != $VERSION || ! -d $KIT/node_modules ]]; then
  rm -rf $WORK/skills
  git init -q $WORK/skills
  git -C $WORK/skills fetch -q --depth 1 $REPO $VERSION
  git -C $WORK/skills checkout -q FETCH_HEAD
  (cd $KIT && npm ci --silent)
fi

SCENE=$KIT/examples/earshot
rm -rf $SCENE && cp -R $HERE/scene $SCENE

# Real numbers and icons, from the app's own code and from macOS.
mkdir -p $WORK/data && cp -f $HERE/data.swift $WORK/data/main.swift
for f in dsp find fit; do clang -O2 -Wno-nullability-completeness -c $CORE/DSP/$f.c -o $WORK/data/$f.o; done
swiftc -Onone -Xcc -Wno-nullability-completeness -framework Accelerate -import-objc-header $CORE/EarshotCore-Bridging-Header.h \
  $WORK/data/main.swift $CORE/EQ/*.swift $CORE/Headphones/Library.swift $CORE/Sounds/Profiles.swift $WORK/data/*.o -o $WORK/data/data
$WORK/data/data $CORE/Headphones/Data >| $SCENE/data.json
swiftc $HERE/symbols.swift -o $WORK/data/symbols
$WORK/data/symbols >| $SCENE/symbols.json

node $HERE/record.mjs $KIT $WORK/frames docs/preview.webp
