import Charts
import SwiftUI

/// Line chart of free spaces over time. Drag across it to see the values at a given time.
struct HistoryChart: View {
    let history: LoadedHistory

    @State private var selectedDate: Date?

    private var yMax: Int {
        max(100, history.series.flatMap(\.points).map(\.value).max() ?? 0)
    }

    var body: some View {
        Chart {
            ForEach(history.series) { series in
                ForEach(series.points) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Free spaces", point.value)
                    )
                    .foregroundStyle(by: .value("Series", series.kind.name))
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }

                // Latest value at the right end of each line, as on starchord.com.
                if let last = series.points.last {
                    PointMark(
                        x: .value("Time", last.date),
                        y: .value("Free spaces", last.value)
                    )
                    .foregroundStyle(by: .value("Series", series.kind.name))
                    .symbolSize(30)
                    .annotation(position: .trailing, alignment: .leading, spacing: 4) {
                        Text("\(last.value)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
            }

            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        SelectionCallout(date: selectedDate, history: history)
                    }
            }
        }
        .chartForegroundStyleScale(
            domain: history.series.map(\.kind.name),
            range: history.series.map(\.kind.color)
        )
        .chartYScale(domain: 0...yMax)
        // Room on the right for the latest-value labels.
        .chartXScale(range: .plotDimension(endPadding: 24))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: axisFormat)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartLegend(position: .top, alignment: .leading)
        .chartXSelection(value: $selectedDate)
    }

    private var axisFormat: Date.FormatStyle {
        switch history.range {
        case .day: .dateTime.hour()
        case .week: .dateTime.weekday(.abbreviated)
        case .month: .dateTime.day().month(.defaultDigits)
        }
    }
}

/// Values of every series at the selected time.
private struct SelectionCallout: View {
    let date: Date
    let history: LoadedHistory

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(date, format: dateFormat)
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(history.series) { series in
                if let point = nearest(in: series.points) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(series.kind.color)
                            .frame(width: 6, height: 6)
                        Text(series.kind.name)
                        Spacer(minLength: 8)
                        Text("\(point.value)")
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    .font(.caption)
                }
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
    }

    private var dateFormat: Date.FormatStyle {
        history.range == .day
            ? .dateTime.hour().minute()
            : .dateTime.weekday(.abbreviated).day().month(.defaultDigits).hour().minute()
    }

    private func nearest(in points: [HistoryPoint]) -> HistoryPoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}
