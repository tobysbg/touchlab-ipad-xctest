#!/usr/bin/env bash
# Offline check with a local source cache, or isolated macOS build. No Apple ID.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
pin=bd053710b614963fe9dfd50862b596ec791bc7f6
tree=34509a9a59f816677b8b3143e7fe0658501b598e
src="${ICTRL_SOURCE:-$here/../research/control/iCTRL}"
out="${RUNNER_OUT:-$here/../build}"
mode=${1:---build}
[[ "$mode" == --build || "$mode" == --check ]] || { echo "Use --build or --check" >&2; exit 2; }
if [[ "$mode" == --build ]]; then
    [[ $(uname -s) == Darwin ]] || { echo "Build requires macOS and Xcode 27." >&2; exit 2; }
    command -v xcodegen >/dev/null
    xcodebuild -version | grep -E '^Xcode 27([.]|$)'
fi

# Work on a private copy. Even an existing modified source checkout is safe.
temp=$(mktemp -d "${TMPDIR:-/tmp}/touchlab.XXXXXXXX")
cleanup() {
    if [[ -d "$temp" && "$temp" == /*/touchlab.???????? ]]; then
        rm -rf -- "$temp"
    fi
}
trap cleanup EXIT
if [[ ! -d "$src/.git" ]]; then
    src=https://github.com/OpenMinis/iCTRL.git
fi
(
    git init -q "$temp/src"
    git -C "$temp/src" -c core.hooksPath=/dev/null fetch --quiet --no-tags --depth=1 "$src" "$pin"
    cd "$temp/src"
    git config core.autocrlf false
    git -c core.hooksPath=/dev/null checkout --quiet --detach "$pin"
    [[ $(git rev-parse HEAD) == "$pin" ]]
    # A Windows checkout may use CRLF for the patch itself.
    tr -d '\r' < "$here/ictrl-local.patch" > "$temp/patch"
    git apply --index --check --whitespace=error "$temp/patch"
    git apply --index --whitespace=error "$temp/patch"
    git diff --cached --check
    [[ $(git write-tree) == "$tree" ]] || { echo "Unexpected patched tree." >&2; exit 1; }
    bash -n Scripts/sign-ipa.sh
    bash -n Scripts/package-release.sh
    echo "Verified source $pin and patched tree $tree"
    if [[ "$mode" == --build ]]; then
        make ipa UNSIGNED=1
        archive=release/iCTRLUITests-Runner.ipa
        unzip -q "$archive" -d "$temp/check"
        app="$temp/check/Payload/iCTRLUITests-Runner.app"
        plugin="$app/PlugIns/iCTRLUITests.xctest"
        codesign --verify --strict "$plugin"
        codesign --verify --deep --strict "$app"
        pb=/usr/libexec/PlistBuddy
        host_id=$("$pb" -c 'Print :CFBundleIdentifier' "$app/Info.plist")
        child_id=$("$pb" -c 'Print :CFBundleIdentifier' "$plugin/Info.plist")
        [[ -n "$host_id" && "$child_id" == "$host_id.tests" ]]
        [[ -z $(find "$app" -name '*.mobileprovision' -print) ]]
        "$pb" -c 'Print :UIDeviceFamily' "$app/Info.plist" | grep -Eq '^[[:space:]]*2[[:space:]]*$'
    fi
)
if [[ "$mode" == --build ]]; then
    mkdir -p "$out"
    dest=TouchLab-Runner.ipa
    [[ ! -e "$out/$dest" ]] || { echo "Refusing to overwrite $out/$dest" >&2; exit 1; }
    cp "$temp/src/release/iCTRLUITests-Runner.ipa" "$out/$dest"
    (cd "$out" && shasum -a 256 "$dest" > "$dest.sha256")
    echo "Ad-hoc package for local signing only: $out/$dest"
fi
