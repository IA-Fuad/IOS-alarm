import AlarmKit

/// Shared by the app, which schedules system alarms, and the widget extension, which draws snoozes.
@available(iOS 26.0, *)
struct RingMetadata: AlarmMetadata {}
