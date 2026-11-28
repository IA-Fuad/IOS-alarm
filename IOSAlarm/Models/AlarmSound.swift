import Foundation

/// A ringtone bundled with the app (see `IOSAlarm/Sounds`).
struct AlarmSound: Identifiable, Hashable {
    let id: String
    let name: String
    /// File in the main bundle, or `nil` for a silent alarm.
    let fileName: String?

    static let all: [AlarmSound] = [
        AlarmSound(id: "chime", name: "Chime", fileName: "chime.wav"),
        AlarmSound(id: "pulse", name: "Pulse", fileName: "pulse.wav"),
        AlarmSound(id: "ripple", name: "Ripple", fileName: "ripple.wav"),
        AlarmSound(id: "beacon", name: "Beacon", fileName: "beacon.wav"),
        AlarmSound(id: "none", name: "None", fileName: nil),
    ]

    static let defaultSound = all[0]

    static func with(id: String) -> AlarmSound {
        all.first { $0.id == id } ?? defaultSound
    }
}
