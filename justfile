root := justfile_directory()
dd := "/tmp/slots-dd-" + file_name(root) + "-release"
app := dd / "Build/Products/Release/Slots.app"
installed := "/Applications/Slots.app"

# Build the signed Release app.
build:
    xcodebuild -project "{{root}}/Slots.xcodeproj" -scheme Slots -configuration Release \
      -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "{{dd}}" build -quiet

# Build Release, quit the running Slots, replace /Applications/Slots.app and relaunch it.
install: build
    #!/usr/bin/env bash
    set -euo pipefail
    if pgrep -x Slots > /dev/null; then
      osascript -e 'tell application id "io.github.vieitesss.Slots" to quit'
      for _ in {1..50}; do pgrep -x Slots > /dev/null || break; sleep 0.1; done
      if pgrep -x Slots > /dev/null; then echo "Slots did not quit" >&2; exit 1; fi
    fi
    rm -rf "{{installed}}"
    ditto "{{app}}" "{{installed}}"
    open "{{installed}}"
    echo "installed {{installed}}"
