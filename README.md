# Alarms (iOS)

A SwiftUI alarm app for iPhone that looks and behaves like the built-in Clock → Alarms
screen, plus one extra feature: **skip the next N alarms**. The alarm stays on, the
next N scheduled times are silenced, and then it carries on as scheduled by itself.

## Features

- Clock-style alarm list: large time with small AM/PM, "Label, weekdays" subtitle, green toggle,
  Edit / + buttons, swipe to delete, "No Alarms" empty state.
- Add / Edit sheet: time wheel, Repeat (per weekday), Label, Sound, Snooze, Delete Alarm.
- One-time alarms switch themselves off after ringing, like the Clock app.
- Snooze (9 minutes) from the notification or from the in-app ringing screen.
- Full-screen ringing screen with looping sound and vibration when the app is open.
- Four original ringtones (Chime, Pulse, Ripple, Beacon) plus None.

### Skip next N alarms

| Where | What it does |
| --- | --- |
| Swipe left on an alarm → **Skip Next** | Skips the next 1 alarm (the default). |
| Long-press an alarm → **Skip Next Alarm** / **Skip Multiple…** | Skip 1, or choose N with a stepper (starts at 1) and see exactly which dates are silenced and when it rings again. |
| Edit sheet → **Skip Next** stepper | Set or change N while editing. |
| Swipe → **Resume** / long-press → **Resume Now** | Cancel the skip early. |

While skipping, the row shows *"Skipping next 2 alarms · resumes Wed, Dec 2"* in orange.

How it works: skipping stores a single `resumeDate`, the first scheduled time that should
ring again. Weekdays whose next time is not skipped keep their normal repeating weekly
notification. Weekdays whose next time *is* skipped get dated one-off notifications starting
at the resume date (six weeks' worth), so the alarm comes back on even if the app is never
opened. The next time the app runs after the skip has ended, everything goes back to plain
weekly notifications. One-time alarms count days, so skipping a one-time alarm twice makes it
ring once, two days later.

## Requirements

- Xcode 16 or later (the project uses folder-synchronised groups)
- iOS 17.0+ (iPhone)

## Run it

1. Open `IOSAlarm.xcodeproj` in Xcode.
2. Select the **IOSAlarm** target → *Signing & Capabilities* → choose your Team. Change the
   bundle identifier (`com.example.IOSAlarm`) to something unique if Xcode asks.
3. Pick your iPhone or a simulator and press **Run**. Allow notifications when asked.

Run the unit tests for the skip/scheduling logic with **⌘U**.

## Project layout

```
IOSAlarm/
  IOSAlarmApp.swift              App entry, app delegate, notification delegate
  Models/                        Alarm, Weekday, AlarmSound, time formatting
  Logic/AlarmScheduleCalculator  Next ring times, skip math, notification planning (pure, tested)
  Services/                      AlarmStore (state + persistence), NotificationScheduler, AlarmPlayer
  Views/                         List, row, edit sheet, repeat/label/sound pickers, skip sheet, ringing screen
  Sounds/                        Generated .wav ringtones (< 30 s, as iOS requires)
IOSAlarmTests/                   XCTest cases for the scheduling logic
tools/generate_assets.py         Regenerates the ringtones and app icon
```

## Limitations

Third-party apps on iOS ring through **local notifications**, not the system alarm engine:

- Turn on notifications for the app. The sound plays for up to 30 seconds and follows the
  ring/silent switch and Focus modes. Allow the app in Focus settings so alarms get through.
- If the app is closed, the alarm appears as a notification with Snooze / Stop actions
  rather than the full-screen alarm UI.

On iOS 26 and later, Apple's **AlarmKit** framework lets third-party apps schedule real alarms
that ring in silent mode and show the system alarm UI. Moving `NotificationScheduler` over to
AlarmKit is the natural next step; the skip logic in `AlarmScheduleCalculator` works as it is.
