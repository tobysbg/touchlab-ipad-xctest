#!/bin/bash
# macOS / Xcode. Does not access signing identities or the developer portal.
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcodebuild -version
mkdir -p dist
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
app="$work/Payload/TouchLab.app"
mkdir -p "$app"
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -module-name TouchLab \
  -target arm64-apple-ios17.0 -sdk "$sdk" -O -Xlinker -no_adhoc_codesign \
  ios/TouchLab.swiftpm/Sources/*.swift -o "$app/TouchLab"
python3 - "$app" <<'PY'
import pathlib, plistlib, sys
app=pathlib.Path(sys.argv[1])
info=dict(CFBundleName="TouchLab", CFBundleDisplayName="TouchLab", CFBundleExecutable="TouchLab",
          CFBundlePackageType="APPL", CFBundleIdentifier="local.touchlab.ipad",
          CFBundleShortVersionString="0.23", CFBundleVersion="23", CFBundleDevelopmentRegion="de",
          CFBundleInfoDictionaryVersion="6.0", MinimumOSVersion="17.0", LSRequiresIPhoneOS=True,
          CFBundleSupportedPlatforms=["iPhoneOS"], UIDeviceFamily=[2], UILaunchScreen={},
          UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes":False},
          UISupportedInterfaceOrientations=["UIInterfaceOrientation"+x for x in
              ("Portrait","LandscapeRight","LandscapeLeft","PortraitUpsideDown")])
(app/"Info.plist").write_bytes(plistlib.dumps(info))
PY
cp licenses/iCTRL-* "$app/"
plutil -lint "$app/Info.plist"
out="$PWD/dist/TouchLab-unsigned.ipa"
(cd "$work" && ditto -c -k --norsrc --keepParent Payload "$work/client.ipa")
cp "$work/client.ipa" "$out"
python3 windows/ipa.py "$out"
(cd dist && shasum -a 256 TouchLab-unsigned.ipa > TouchLab.sha256)
