import Foundation

/// Emby measures time in 100 ns ticks.
public let ticksPerMs = 10_000
let ticksPerSecond = 10_000_000
let secondsPerMinute = 60
let minutesPerHour = 60

func twoDigits(_ number: Int) -> String {
    number < 10 ? "0\(number)" : "\(number)"
}

/// A position, as on a player: 1:04:09.
public func formatTicks(_ ticks: Int) -> String {
    let seconds = ticks / ticksPerSecond
    let minutes = seconds / secondsPerMinute
    return "\(minutes / minutesPerHour):\(twoDigits(minutes % minutesPerHour)):\(twoDigits(seconds % secondsPerMinute))"
}

/// A length, as people say it: 52 min, or 1 h 52 min.
public func formatRuntime(_ ticks: Int) -> String {
    let minutes = max(1, ticks / ticksPerSecond / secondsPerMinute)
    let hours = minutes / minutesPerHour
    return hours > 0 ? "\(hours) h \(minutes % minutesPerHour) min" : "\(minutes) min"
}
