#!/bin/zsh
# Builds Earshot.app for Apple silicon and Intel with the Xcode project. "./build.sh test" runs the sound checks first.
set -e
cd "${0:A:h}"
xcode() { xcodebuild -project Earshot.xcodeproj -scheme Earshot -derivedDataPath build -quiet "$@"; }
# Sign with your Apple Development certificate if there is one: a stable identity keeps the audio permission across rebuilds.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
SIGN=(CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY="${ID:--}")
if [[ $1 == test ]]; then xcode test -destination "platform=macOS,arch=$(uname -m)" $SIGN; fi
xcode build -configuration Release -destination 'generic/platform=macOS' $SIGN
rm -rf Earshot.app
ditto build/Build/Products/Release/Earshot.app Earshot.app
echo "Built Earshot.app"
