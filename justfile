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
