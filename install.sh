#!/bin/sh
# Builds sp-calendar-export and installs a launchd agent that refreshes the .ics every 5 minutes.
# Usage: ./install.sh [--calendars "Work"] [--days-back 1] [--days-ahead 14]
set -eu
cd "$(dirname "$0")"

BIN="$HOME/.local/bin/sp-calendar-export"
OUT="$HOME/.sp-calendar/calendar.ics" # no spaces, so the file:// URL needs no escaping
LABEL="local.sp-calendar-export"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

mkdir -p "$(dirname "$BIN")" "$(dirname "$PLIST")"
swiftc -O -swift-version 5 export-calendar.swift -o "$BIN" \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist
"$BIN" --self-test

# First run from Terminal so the Calendars permission prompt can appear.
"$BIN" --out "$OUT" "$@"

# shortcut: args are not XML-escaped, avoid & and < in calendar names.
EXTRA=""
for a in "$@"; do EXTRA="$EXTRA<string>$a</string>"; done

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$BIN</string><string>--out</string><string>$OUT</string>$EXTRA</array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>/tmp/sp-calendar-export.log</string>
  <key>StandardErrorPath</key><string>/tmp/sp-calendar-export.log</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo
echo "Installed. In Super Productivity add a Calendar (iCal) provider with URL:"
echo "  file://$OUT"
echo "Check the agent's log: cat /tmp/sp-calendar-export.log"
