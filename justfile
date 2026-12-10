root := justfile_directory()
dd := "/tmp/slots-dd-" + file_name(root) + "-release"
app := dd / "Build/Products/Release/Slots.app"
installed := "/Applications/Slots.app"
# The installed copy's executable. A Debug run carries the same bundle id but runs from another
# DerivedData folder under its own `-SlotsRoot`, so only this path is the installed app.
installed_bin := installed + "/Contents/MacOS/Slots"
# `pgrep -f` matches the whole command line as a regex: `.app`'s dot is escaped, and the pattern
# ends at a path boundary so a clone under another folder never matches.
installed_pattern := "^" + replace(installed_bin, ".", "[.]") + "( |$)"

# Build the signed Release app.
build:
    xcodebuild -project "{{root}}/Slots.xcodeproj" -scheme Slots -configuration Release \
      -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "{{dd}}" build -quiet

# Build Release, quit the running Slots, replace /Applications/Slots.app and relaunch it.
install: build
    #!/usr/bin/env bash
    set -euo pipefail
    if pgrep -f "{{installed_pattern}}" > /dev/null; then
      # A terminate Apple Event, not a signal: the app's pending Comment and its flush run in
      # `applicationShouldTerminate`, and SIGTERM kills it without ever calling it. The path
      # names this bundle, so a Debug run of the same bundle id is not the one that quits.
      osascript -e 'tell application "{{installed}}" to quit'
      for _ in {1..50}; do pgrep -f "{{installed_pattern}}" > /dev/null || break; sleep 0.1; done
      if pgrep -f "{{installed_pattern}}" > /dev/null; then echo "Slots did not quit" >&2; exit 1; fi
    fi
    rm -rf "{{installed}}"
    ditto "{{app}}" "{{installed}}"
    open "{{installed}}"
    echo "installed {{installed}}"

release_dd := "/tmp/slots-dd-" + file_name(root) + "-universal"
release_app := release_dd / "Build/Products/Release/Slots.app"
tap := "vieitesss/homebrew-tap"

# Runs from a clean main that matches origin/main. The tap's Casks/slots.rb must already exist.
# Publish MARKETING_VERSION as a universal zip on a GitHub release, and bump the tap's cask.
release:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{root}}"
    version=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' Slots.xcodeproj/project.pbxproj | sort -u)
    if [ "$(wc -l <<< "$version")" -ne 1 ]; then echo "MARKETING_VERSION differs between configurations" >&2; exit 1; fi
    tag="v$version"
    if [ "$(git branch --show-current)" != main ]; then echo "release from main" >&2; exit 1; fi
    if [ -n "$(git status --porcelain --untracked-files=no)" ]; then echo "commit your changes first" >&2; exit 1; fi
    git fetch --quiet origin main
    if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then echo "main differs from origin/main" >&2; exit 1; fi
    if git rev-parse -q --verify "refs/tags/$tag" > /dev/null; then echo "$tag already exists" >&2; exit 1; fi

    rm -rf "{{release_dd}}"
    xcodebuild -project Slots.xcodeproj -scheme Slots -configuration Release \
      -destination "generic/platform=macOS" -derivedDataPath "{{release_dd}}" build -quiet
    archs=$(lipo -archs "{{release_app}}/Contents/MacOS/Slots")
    if [[ "$archs" != *arm64* || "$archs" != *x86_64* ]]; then echo "not universal: $archs" >&2; exit 1; fi
    codesign --verify --deep --strict "{{release_app}}"
    built=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "{{release_app}}/Contents/Info.plist")
    if [ "$built" != "$version" ]; then echo "built $built, expected $version" >&2; exit 1; fi

    zip="{{release_dd}}/Slots-$version.zip"
    ditto -c -k --keepParent "{{release_app}}" "$zip"
    sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)

    git tag -a "$tag" -m "Slots $version"
    git push origin "$tag"
    gh release create "$tag" "$zip" --title "Slots $version" --generate-notes

    # The cask lives in the tap; only its version and checksum change per release.
    tapdir=$(mktemp -d)
    trap 'rm -rf "$tapdir"' EXIT
    gh repo clone "{{tap}}" "$tapdir" -- --quiet
    sed -i '' -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" "$tapdir/Casks/slots.rb"
    git -C "$tapdir" commit --quiet -am "slots $version"
    git -C "$tapdir" push --quiet
    echo "released $tag ($sha)"
