import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var snapshot: ParkingSnapshot? = SnapshotCache.load()
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var history: LoadedHistory?
    @State private var historyFailed = false
    @State private var loadingHistoryRange: HistoryRange?
    @AppStorage("historyRange") private var historyRange: HistoryRange = .day
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let snapshot {
                        ForEach(snapshot.areas) { AreaRow(area: $0) }
                    } else if isLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else {
                        ContentUnavailableView("No data yet", systemImage: "parkingsign.circle")
                    }
                } footer: {
                    if let snapshot {
                        Text("Updated \(snapshot.fetchedAt, style: .time)")
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    VStack(spacing: 12) {
                        Picker("Range", selection: $historyRange) {
                            ForEach(HistoryRange.allCases) { range in
                                Text(range.title).tag(range)
                            }
                        }
                        .pickerStyle(.segmented)

                        Group {
                            if let history, history.range == historyRange {
                                HistoryChart(history: history)
                            } else if historyFailed {
                                ContentUnavailableView("Trend unavailable",
                                                       systemImage: "chart.line.downtrend.xyaxis")
                            } else {
                                ProgressView()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 240)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Trend")
                } footer: {
                    Text("Statistics: starchord.com")
                }
                .task(id: historyRange) { await loadHistory() }

                Section {
                    Link(destination: ParkingConfig.pageURL) {
                        Label("Open parkkimaksu.fi", systemImage: "safari")
                    }
                }
            }
            .navigationTitle("Free spaces")
            .refreshable { await refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
            // Refresh when opened and every minute while the app is in the foreground.
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        }
    }

    private func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        // Runs alongside the main fetch; does nothing if the trend is recent enough.
        async let historyDone: Void = loadHistory()

        // The plate may have been changed in the Settings app while we were away.
        let plateChanged = PlateSettings.syncFromSettingsApp()
        if plateChanged {
            snapshot = SnapshotCache.load()
        }

        do {
            let new = try await ParkingService.fetchAndCache()
            let changed = plateChanged || new.areas != snapshot?.areas
            withAnimation { snapshot = new }
            errorMessage = nil
            if changed { WidgetCenter.shared.reloadAllTimelines() }
        } catch let error as URLError where error.code == .cancelled {
            // View went away; ignore.
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
            if plateChanged { WidgetCenter.shared.reloadAllTimelines() }
        }
        await historyDone
    }

    /// Loads the trend from starchord.com when the range has changed or the
    /// loaded data is more than 5 minutes old. A failure here never affects
    /// the live numbers above.
    private func loadHistory() async {
        let range = historyRange
        if let history, history.range == range,
           Date.now.timeIntervalSince(history.loadedAt) < HistoryConfig.minimumReloadInterval {
            return
        }
        guard loadingHistoryRange != range else { return }
        loadingHistoryRange = range
        defer { if loadingHistoryRange == range { loadingHistoryRange = nil } }
        if history?.range != range { historyFailed = false }

        do {
            let loaded = try await HistoryService.fetch(range)
            guard loaded.range == historyRange else { return }  // range changed meanwhile
            history = loaded
            historyFailed = false
        } catch let error as URLError where error.code == .cancelled {
        } catch is CancellationError {
        } catch {
            if history?.range != range { historyFailed = true }
        }
    }
}

private struct AreaRow: View {
    let area: AreaStatus

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(area.title)
                .font(.title3.weight(.medium))
            Spacer()
            Text(area.freeText)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(area.tint)
                .contentTransition(.numericText())
        }
        .padding(.vertical, 6)
    }
}

#Preview {
    ContentView()
}
