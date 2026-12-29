#!/bin/zsh
# Builds Earshot.app for Apple silicon and Intel with the Xcode project. "./build.sh test" runs the sound checks first.
set -e
cd "${0:A:h}"
xcode() { xcodebuild -project Earshot.xcodeproj -scheme Earshot -derivedDataPath build -quiet "$@"; }
# Uses the team chosen in Xcode. Without one, it signs with the first Apple Development certificate on this Mac, or ad hoc:
# a stable identity keeps the audio permission across rebuilds.
SIGN=()
TEAM=$(xcodebuild -project Earshot.xcodeproj -target Earshot -configuration Release -showBuildSettings 2>/dev/null | awk '$1 == "DEVELOPMENT_TEAM" {print $3}')
if [[ -z $TEAM ]]; then
  ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
  SIGN=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${ID:--}")
fi
if [[ $1 == test ]]; then xcode test -destination "platform=macOS,arch=$(uname -m)" $SIGN; fi
xcode build -configuration Release -destination 'generic/platform=macOS' $SIGN
rm -rf Earshot.app
ditto build/Build/Products/Release/Earshot.app Earshot.app
echo "Built Earshot.app"
