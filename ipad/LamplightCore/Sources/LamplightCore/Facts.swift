import Foundation

private let dayLength = 10
private let yearLength = 4
private let genresShown = 3
private let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
private let longestMonth = 31
private let ended = ["ended", "canceled", "cancelled"]
private let running = ["continuing", "returning series", "in production"]

/// A date as people write it: Mar 5, 2021. Servers send a full moment, such as 2021-03-05T00:00:00Z.
/// Only the day is read, so the date does not move with the time zone. Nil when there is no date.
public func formatDay(_ date: String?) -> String? {
    let parts = (date ?? "").prefix(dayLength).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
    guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else { return nil }
    guard month >= 1, month <= months.count, day >= 1, day <= longestMonth else { return nil }
    return "\(months[month - 1]) \(day), \(year)"
}

private func yearOf(_ date: String?) -> Int? {
    Int((date ?? "").prefix(yearLength))
}

/// The years a series ran: "2011 to 2019" once it has ended, "2011 to present" while it is still
/// being made, and the first year alone when the server does not say which.
public func seriesYears(first: Int?, status: String?, endDate: String?) -> String? {
    guard let first else { return nil }
    let state = (status ?? "").lowercased()
    if ended.contains(state), let last = yearOf(endDate), last > first {
        return "\(first) to \(last)"
    }
    if running.contains(state) {
        return "\(first) to present"
    }
    return "\(first)"
}

extension Item {
    /// When a title came out. A series gives its years. Anything else gives the day it was released or aired, or the year alone.
    var released: String? {
        if type == "Series" {
            return seriesYears(first: productionYear, status: status, endDate: endDate)
        }
        return formatDay(premiereDate) ?? productionYear.map { "\($0)" }
    }

    /// The audience score out of ten, to one decimal place. A score of nothing means the server has none.
    var score: String? {
        guard let rating = communityRating, rating > 0 else { return nil }
        return String(format: "★ %.1f", rating)
    }

    var genreLine: String? {
        let shown = genres.prefix(genresShown).joined(separator: ", ")
        return shown.isEmpty ? nil : shown
    }

    /// The network a series is shown on. A film's studio says less, and is left out.
    var network: String? {
        guard type == "Series", let first = studios.first, !first.isEmpty else { return nil }
        return first
    }

}

public extension Item {
    /// The line under an episode: when it aired, how long is left or how long it runs, and how it scored.
    var episodeFacts: String {
        [formatDay(premiereDate), timeLeft.isEmpty ? nil : timeLeft, score]
            .compactMap { $0 }
            .joined(separator: factGap)
    }

    /// Release or air date, rating, length, score, genres and network on one line, for under a title.
    var facts: String {
        [released, officialRating, runTimeTicks.map(formatRuntime), score, genreLine, network]
            .compactMap { $0 }
            .joined(separator: factGap)
    }
}
