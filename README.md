# Super Productivity + Apple Calendar (macOS)

If your calendar is in Apple Calendar and you can't use Super Productivity's usual calendar integrations, this is a workaround. It shows your Apple Calendar events in [Super Productivity](https://super-productivity.com/).

A small Swift program reads Apple Calendar through EventKit and writes a local `.ics` file every 5 minutes. Super Productivity's built-in **Calendar (iCal)** provider reads that file through a `file://` URL.

```
Apple Calendar --EventKit--> sp-calendar-export --> ~/.sp-calendar/calendar.ics --file://--> Super Productivity
                              (launchd, every 5 min)
```

Events flow one way only. Tasks you schedule in Super Productivity do not appear in Apple Calendar.

## Requirements

- macOS 13 or later (uses EventKit; macOS 14+ uses the full-access API).
- Swift compiler: `xcode-select --install` (Command Line Tools are enough).
- Super Productivity desktop app from GitHub or Homebrew. The Mac App Store build may be sandboxed and unable to read the file.
- The calendar you want must already be set up in Apple Calendar (System Settings > Internet Accounts).

## Install on a new Mac

1. Install the Swift compiler if `swiftc --version` fails:

   ```sh
   xcode-select --install
   ```

2. Clone this repo:

   ```sh
   mkdir -p ~/code && cd ~/code
   git clone https://github.com/terrythomas/super-productivity-calendar-macos-integration.git
   cd super-productivity-calendar-macos-integration
   ```

3. List your calendar names. macOS asks for Calendars access: click **Allow**.

   ```sh
   swift export-calendar.swift --list
   ```

4. Decide which events to skip. Open `export-calendar.swift` and edit `shouldInclude`. The default skips all-day events, events marked "free", and meetings you declined. Change those lines if you want different rules.

5. Build and install, naming the calendar(s) to export (comma-separated, exact names from step 3):

   ```sh
   ./install.sh --calendars "Work"
   ```

   This builds `~/.local/bin/sp-calendar-export`, runs a self-test, writes `~/.sp-calendar/calendar.ics` once, and installs a launchd agent (`local.sp-calendar-export`) that re-exports every 5 minutes.

   Extra options: `--days-back 1` (default) and `--days-ahead 14` (default). Avoid `&` and `<` in calendar names.

6. In Super Productivity, go to Settings > Issue Providers (or Calendar Integration) and add **Calendar (iCal)**:

   - URL: `file:///Users/<your-username>/.sp-calendar/calendar.ics`
   - Turn on the provider and the option to show events in Schedule/Planner.
   - Restart Super Productivity.

## Keeping it up to date

Each run rebuilds the whole file from Apple Calendar (yesterday through 14 days ahead), so adds, deletes and declines all show up. There is no incremental diff.

Total delay is the sum of:

- Apple Calendar's own sync from Google, Exchange and so on. Calendar > Settings > Accounts > **Refresh Calendars** controls this for polled accounts. Set it to every 1 or 5 minutes for faster updates.
- Up to 5 minutes for the export agent. The Mac must be awake.
- Super Productivity's own refresh interval for the iCal provider.

Force an export now:

```sh
launchctl kickstart gui/$(id -u)/local.sp-calendar-export
```

## Troubleshooting

- Log file: `/tmp/sp-calendar-export.log`
- `No calendar access`: turn on `sp-calendar-export` under System Settings > Privacy & Security > Calendars, then kickstart again.
- Check the agent is loaded: `launchctl print gui/$(id -u)/local.sp-calendar-export`
- Events missing in Super Productivity but present in the `.ics`: check the provider is enabled, restart the app, and confirm the app is not the Mac App Store build.

## Uninstall

```sh
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/local.sp-calendar-export.plist
rm ~/Library/LaunchAgents/local.sp-calendar-export.plist
rm ~/.local/bin/sp-calendar-export
rm -r ~/.sp-calendar
```

## Privacy

The `.ics` file contains your calendar data, including titles, locations, notes and meeting links. It lives in `~/.sp-calendar/`. Do not move it into iCloud Drive, Dropbox or another synced folder. The tool makes no network requests.

## Files

- `export-calendar.swift`: the exporter (also `--list` and `--self-test`).
- `Info.plist`: embedded into the binary so macOS can show the Calendars permission prompt for a command-line tool.
- `install.sh`: build, self-test, first export, launchd agent.
