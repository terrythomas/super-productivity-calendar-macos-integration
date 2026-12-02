// Exports Apple Calendar events (via EventKit) to an .ics file that
// Super Productivity's "Calendar (iCal)" provider can read as a file:// URL.
//
// Usage:
//   sp-calendar-export --list                       # print calendar names
//   sp-calendar-export --out ~/.sp-calendar/calendar.ics [--calendars "Work,Holidays"]
//                      [--days-back 1] [--days-ahead 14]
//   sp-calendar-export --self-test

import EventKit
import Foundation

// MARK: - iCalendar text helpers (RFC 5545)

func icsEscape(_ s: String) -> String {
    s.replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: ";", with: "\\;")
        .replacingOccurrences(of: ",", with: "\\,")
        .replacingOccurrences(of: "\r\n", with: "\\n")
        .replacingOccurrences(of: "\n", with: "\\n")
}

// Lines longer than 75 octets must be folded; continuation lines start with a space.
func icsFold(_ line: String) -> String {
    var out = "", cur = "", n = 0, limit = 75
    for ch in line {
        let b = String(ch).utf8.count
        if n + b > limit { out += cur + "\r\n "; cur = ""; n = 0; limit = 74 }
        cur.append(ch); n += b
    }
    return out + cur
}

func formatter(_ fmt: String, _ tz: TimeZone) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = fmt
    return f
}
let utcFmt = formatter("yyyyMMdd'T'HHmmss'Z'", TimeZone(identifier: "UTC")!)
let dayFmt = formatter("yyyyMMdd", TimeZone.current)

// MARK: - Which events to export

// TODO(you): decide which events belong in Super Productivity.
// Return false to skip an event. Useful fields:
//   event.isAllDay                      -> holidays, OOO blocks, birthdays
//   event.availability == .free         -> "free" placeholders / FYI events
//   event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined
//   event.calendar.title                -> per-calendar rules
func shouldInclude(_ event: EKEvent) -> Bool {
    if event.isAllDay || event.availability == .free { return false }
    let me = event.attendees?.first(where: { $0.isCurrentUser })
    return me?.participantStatus != .declined
}

// MARK: - Export

func vevent(_ e: EKEvent, now: Date) -> [String] {
    let baseId = e.calendarItemExternalIdentifier ?? e.eventIdentifier ?? UUID().uuidString
    // EventKit expands recurring events into occurrences sharing one id; make each UID unique but stable.
    let uid = "\(baseId)-\(Int(e.startDate.timeIntervalSince1970))"
    var lines = ["BEGIN:VEVENT", "UID:\(icsEscape(uid))", "DTSTAMP:\(utcFmt.string(from: now))"]
    if e.isAllDay {
        // EventKit's all-day endDate is 23:59:59 of the last day; iCal DTEND is exclusive.
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: e.endDate))!
        lines += ["DTSTART;VALUE=DATE:\(dayFmt.string(from: e.startDate))",
                  "DTEND;VALUE=DATE:\(dayFmt.string(from: end))"]
    } else {
        lines += ["DTSTART:\(utcFmt.string(from: e.startDate))",
                  "DTEND:\(utcFmt.string(from: e.endDate))"]
    }
    lines.append("SUMMARY:\(icsEscape(e.title ?? "(no title)"))")
    if let loc = e.location, !loc.isEmpty { lines.append("LOCATION:\(icsEscape(loc))") }
    if let notes = e.notes, !notes.isEmpty { lines.append("DESCRIPTION:\(icsEscape(notes))") }
    if let url = e.url { lines.append("URL:\(url.absoluteString)") }
    lines.append("END:VEVENT")
    return lines
}

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func selfTest() {
    precondition(icsEscape("a,b;c\\d\ne") == "a\\,b\\;c\\\\d\\ne", "escape")
    for input in [String(repeating: "x", count: 200), String(repeating: "é", count: 100), "short"] {
        let folded = icsFold(input)
        precondition(folded.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 }, "fold length")
        precondition(folded.replacingOccurrences(of: "\r\n ", with: "") == input, "fold roundtrip")
    }
    print("self-test ok")
}

// MARK: - Main

var args = Array(CommandLine.arguments.dropFirst())
func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

if args.contains("--self-test") { selfTest(); exit(0) }

let store = EKEventStore()
let sem = DispatchSemaphore(value: 0)
var granted = false
if #available(macOS 14.0, *) {
    store.requestFullAccessToEvents { ok, _ in granted = ok; sem.signal() }
} else {
    store.requestAccess(to: .event) { ok, _ in granted = ok; sem.signal() }
}
sem.wait()
guard granted else {
    fail("No calendar access. Allow it in System Settings > Privacy & Security > Calendars.")
}

let allCalendars = store.calendars(for: .event)
if args.contains("--list") {
    allCalendars.forEach { print("\($0.title)\t(\($0.source.title))") }
    exit(0)
}

guard let outPath = take("--out") else { fail("missing --out <path.ics>") }
let out = URL(fileURLWithPath: (outPath as NSString).expandingTildeInPath)

var calendars: [EKCalendar]? = nil
if let names = take("--calendars") {
    let wanted = Set(names.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    calendars = allCalendars.filter { wanted.contains($0.title) }
    if calendars!.isEmpty { fail("No calendars matched \(wanted). Run with --list to see names.") }
}

let daysBack = Int(take("--days-back") ?? "") ?? 1
let daysAhead = Int(take("--days-ahead") ?? "") ?? 14
let today = Calendar.current.startOfDay(for: Date())
let start = Calendar.current.date(byAdding: .day, value: -daysBack, to: today)!
let end = Calendar.current.date(byAdding: .day, value: daysAhead + 1, to: today)!

let now = Date()
let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
    .filter(shouldInclude)

var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//sp-calendar-export//EN",
             "CALSCALE:GREGORIAN", "X-WR-CALNAME:Apple Calendar export"]
events.forEach { lines += vevent($0, now: now) }
lines.append("END:VCALENDAR")

do {
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Atomic write so Super Productivity never reads a half-written file.
    try (lines.map(icsFold).joined(separator: "\r\n") + "\r\n").write(to: out, atomically: true, encoding: .utf8)
} catch {
    fail("Failed to write \(out.path): \(error)")
}
print("Wrote \(events.count) events to \(out.path)")
