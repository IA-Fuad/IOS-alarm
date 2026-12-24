# Alarms (iOS)

A SwiftUI alarm app for iPhone that looks and behaves like the built-in Clock → Alarms
screen, plus one extra feature: **skip the next N alarms**. The alarm stays on, the
next N scheduled times are silenced, and then it carries on as scheduled by itself.

## Features

- Clock-style alarm list: large time with small AM/PM, "Label, weekdays" subtitle, green toggle,
  Edit / + buttons, swipe to delete, "No Alarms" empty state.
- Add / Edit sheet: time wheel, Repeat (per weekday), Label, Sound, Snooze, Delete Alarm.
- One-time alarms switch themselves off after ringing, like the Clock app.
- On iOS 26 and later, alarms are **system alarms** (AlarmKit): they ring in silent mode and
  Focus, with the system's own alarm screen, even if the app is closed.
- Snooze (9 minutes), with a countdown on the Lock Screen and in the Dynamic Island.
- **Backup Ring** (off by default): rings once more, however the alarm was stopped.
- On iOS 17–25, alarms ring as notifications, with a full-screen ringing screen while the app is open.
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
alarm. Weekdays whose next time *is* skipped get dated one-off alarms starting
at the resume date (six weeks' worth), so the alarm comes back on even if the app is never
opened. The next time the app runs after the skip has ended, everything goes back to plain
weekly alarms. One-time alarms count days, so skipping a one-time alarm twice makes it
ring once, two days later.

### Backup ring

Turn on **Backup Ring** in the edit sheet and the alarm rings again 5 minutes after it first rang,
unless you open the app and tap **I'm Awake**. Snoozing moves it to 5 minutes after the snooze ends.
It rings once and has no Snooze button.

The backup is scheduled in advance, together with the alarm, instead of when you press Stop. iOS
doesn't reliably tell an app how or when an alarm was stopped, so this way it also works if you
silence the alarm with a side button and never open the app.

## Requirements

- Xcode 16 or later (the project uses folder-synchronised groups)
- iOS 17.0+ (iPhone)

## Run it

1. Open `IOSAlarm.xcodeproj` in Xcode.
2. Select the **IOSAlarm** target → *Signing & Capabilities* → choose your Team. Do the same for
   **IOSAlarmWidget**. If Xcode asks for a unique bundle identifier, change both: the widget's must
   be the app's plus `.Widget` (`com.example.IOSAlarm` and `com.example.IOSAlarm.Widget`).
3. Pick your iPhone or a simulator and press **Run**. Allow alarms when asked (notifications on
   iOS 17–25).

Run the unit tests for the skip/scheduling logic with **⌘U**.

## Project layout

```
IOSAlarm/
  IOSAlarmApp.swift              App entry, app delegate, notification delegate
  Models/                        Alarm, Weekday, AlarmSound, time formatting
  Logic/AlarmScheduleCalculator  Next ring times, skip math, notification planning (pure, tested)
  Services/                      AlarmStore (state + persistence), AlarmPlayer, and AlarmScheduler, which
                                 picks AlarmKitScheduler (iOS 26+) or NotificationScheduler
  Views/                         List, row, edit sheet, repeat/label/sound pickers, skip sheet, ringing screen
  Sounds/                        Generated .wav ringtones (< 30 s, as iOS requires)
IOSAlarmWidget/                  Snooze countdown. AlarmKit requires it for alarms that can be snoozed
Shared/                          Code used by both the app and the widget
IOSAlarmTests/                   XCTest cases for the scheduling logic
tools/generate_assets.py         Regenerates the ringtones and app icon
```

## Limitations

- On iOS 26 and later, the system decides what the side and volume buttons do to a ringing alarm,
  and an app can't change that. Use Backup Ring if you tend to stop alarms half asleep.
- If you don't allow alarms, or on iOS 17–25, alarms ring through **local notifications**: the sound
  plays for up to 30 seconds and follows the ring/silent switch and Focus modes. Allow the app in
  Focus settings so alarms get through.
- In the iOS 26.5 simulator, a system alarm with a custom sound crashes the simulator's home screen
  (`AVAudioSession reporterID`, in Apple's ToneLibrary). Test the ringtones on an iPhone.
