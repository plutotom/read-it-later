#!/bin/bash
# Build and verify a local archive. Upload is a separate, explicit operation.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 2 || ! $2 =~ ^[1-9][0-9]*$ || ! $1 =~ ^[[:xdigit:]-]{36}$ ]]; then
  echo "Usage: $0 <iPhone simulator UDID> <available build number>" >&2
  exit 2
fi
device=$1
build=$2
helper="$HOME/.local/bin/apple-testflight-local"
[[ -x "$helper" ]] || { echo "Missing $helper" >&2; exit 1; }
for tool in swift xcodegen xcodebuild; do command -v "$tool" >/dev/null; done
commit=$(git rev-parse HEAD)
check_source() {
  if [[ $(git rev-parse HEAD) != "$commit" || -n $(git status --porcelain) ]]; then
    echo "The checkout must be clean and stay at $commit throughout the build." >&2
    exit 1
  fi
}
check_source
out=$(mktemp -d "${TMPDIR:-/tmp}/PaperDrive-${build}.XXXXXXXX")
archive="$out/PaperDrive.xcarchive"
echo "Commit $commit, build $build, results $out"
xcodebuild -version
swift test --package-path ios/ReadingCore
xcodegen generate --spec ios/project.yml
project=(-project ios/ReadItLater.xcodeproj -scheme ReadItLater)
xcodebuild "${project[@]}" -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" \
  -resultBundlePath "$out/ReaderTests.xcresult" -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- test
check_source
xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$build" archive
check_source
version=$(awk '/^    MARKETING_VERSION:/ { print $2; exit }' ios/project.yml | tr -d "'\"")
apps=("$archive"/Products/Applications/*.app)
extensions=("${apps[0]}"/PlugIns/*.appex)
[[ ${#apps[@]} == 1 && ${#extensions[@]} == 1 ]] || { echo "Unexpected archive layout" >&2; exit 1; }
verify_bundle() {
  local plist="$1/Info.plist"
  if [[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist") != "$2" ||
        $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist") != "$build" ||
        $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist") != "$version" ]]; then
    echo "Unexpected bundle ID or version in $plist" >&2
    exit 1
  fi
}
verify_bundle "${apps[0]}" com.isaiahproctor.readitlater
verify_bundle "${extensions[0]}" com.isaiahproctor.readitlater.share
"$helper" check "$archive"
echo "Checked $version ($build) from $commit. No upload performed."
echo "$archive"
