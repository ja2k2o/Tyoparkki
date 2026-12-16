import Foundation
import SwiftUI

// MARK: - Configuration

/// Long-term statistics collected by starchord.com (a colleague's service).
/// Returns one data point every 5 minutes per series:
/// { "interval": 300, "series": { "<name>": [[unixTime, value], ...], ... }, "partner": "..." }
enum HistoryConfig {
    static let baseURL = URL(string: "https://starchord.com/parking/history")!

    /// Charts draw at most this many points per series; longer ranges are averaged.
    static let maxPointsPerSeries = 400

    /// starchord.com records every 5 minutes, so there's no point fetching more often.
    static let minimumReloadInterval: TimeInterval = 5 * 60
}

// MARK: - Models

enum HistoryRange: Int, CaseIterable, Identifiable {
    case day = 24
    case week = 168
    case month = 720

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .day: "24 h"
        case .week: "7 days"
        case .month: "30 days"
        }
    }
}

struct HistoryPoint: Identifiable, Sendable {
    let date: Date
    let value: Int
    var id: Date { date }
}

struct HistorySeries: Identifiable, Sendable {
    let kind: Kind
    let points: [HistoryPoint]
    var id: Kind { kind }

    /// The series shown, in legend order. Series in the response that aren't
    /// listed here are ignored.
    enum Kind: String, CaseIterable, Sendable {
        case hiekka
        case cscQuota
        case free

        /// Series name in the starchord.com response.
        var sourceName: String {
            switch self {
            case .hiekka: "Hiekkaparkki Keilaniemi"
            case .cscQuota: "K1/K2"
            case .free: "K1/K2 overall"
            }
        }

        /// Name shown in the legend.
        var name: String {
            switch self {
            case .hiekka: "Hiekkaparkki"
            case .cscQuota: String(localized: "CSC quota")
            case .free: String(localized: "Free")
            }
        }

        var color: Color {
            switch self {
            case .hiekka: .blue
            case .cscQuota: .orange
            case .free: .green
            }
        }
    }
}

struct LoadedHistory: Sendable {
    let range: HistoryRange
    let series: [HistorySeries]
    let loadedAt: Date
}

enum HistoryError: Error {
    case badResponse(Int)
    case noSeries
}

// MARK: - Service

enum HistoryService {

    static func fetch(_ range: HistoryRange) async throws -> LoadedHistory {
        var components = URLComponents(url: HistoryConfig.baseURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "hours", value: String(range.rawValue))]

        var request = URLRequest(url: components.url!,
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw HistoryError.badResponse(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(HistoryResponse.self, from: data)
        let series = HistorySeries.Kind.allCases.compactMap { kind -> HistorySeries? in
            guard let raw = decoded.series[kind.sourceName] else { return nil }
            let points = raw
                .compactMap { pair -> HistoryPoint? in
                    guard pair.count >= 2, let time = pair[0], let value = pair[1] else { return nil }
                    return HistoryPoint(date: Date(timeIntervalSince1970: time), value: Int(value.rounded()))
                }
                .sorted { $0.date < $1.date }
            guard !points.isEmpty else { return nil }
            return HistorySeries(kind: kind, points: downsample(points))
        }
        guard !series.isEmpty else { throw HistoryError.noSeries }
        return LoadedHistory(range: range, series: series, loadedAt: .now)
    }

    /// Averages neighbouring points so a series has at most `maxPointsPerSeries`
    /// points (30 days at 5-minute intervals would otherwise be 8,640).
    /// The last point is kept exact, so the chart ends at the latest value.
    static func downsample(_ points: [HistoryPoint],
                           maxCount: Int = HistoryConfig.maxPointsPerSeries) -> [HistoryPoint] {
        guard points.count > maxCount, let last = points.last else { return points }
        let size = Int((Double(points.count) / Double(maxCount)).rounded(.up))
        var result = stride(from: 0, to: points.count, by: size).map { start -> HistoryPoint in
            let bucket = points[start..<min(start + size, points.count)]
            let average = Double(bucket.reduce(0) { $0 + $1.value }) / Double(bucket.count)
            return HistoryPoint(date: bucket[bucket.startIndex + bucket.count / 2].date,
                                value: Int(average.rounded()))
        }
        result[result.count - 1] = last
        return result
    }
}

private struct HistoryResponse: Decodable {
    /// Values are decoded as optional so a single missing reading doesn't fail the whole response.
    let series: [String: [[Double?]]]
}
