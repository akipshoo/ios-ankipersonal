import SwiftUI
import AnkiKit
import AnkiClients
import Dependencies

struct StatsDashboardView: View {
    @Dependency(\.statsClient) var statsClient
    @State private var snapshot = StatsSnapshot()
    @State private var days = 30
    @State private var deckName: String?
    @State private var showDecks = false
    @State private var isLoading = true
    @State private var loadError: String?
    private var period: String { days == 0 ? "All time" : "\(days) days" }
    private var search: String {
        guard let deckName else { return "" }
        let escaped = deckName.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "deck:\"\(escaped)\""
    }
    private var requestID: String { "\(days)|\(search)" }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                Button { showDecks = true } label: {
                    HStack {
                        Label(deckName?.replacingOccurrences(of: "::", with: " › ") ?? "All decks",
                              systemImage: "rectangle.stack")
                        Spacer()
                        Image(systemName: "chevron.down")
                    }
                }
                .buttonStyle(.bordered)
                Picker("History period", selection: $days) {
                    Text("30 days").tag(30)
                    Text("1 year").tag(365)
                    Text("All time").tag(0)
                }
                .pickerStyle(.segmented)
                if isLoading {
                    ProgressView("Loading review history…").padding(.top, 40)
                } else if let loadError {
                    VStack(spacing: 12) {
                        Label("Couldn't load statistics", systemImage: "exclamationmark.triangle")
                        Text(loadError).font(.caption).foregroundStyle(.secondary)
                        Button("Retry") { Task { await loadStats() } }.buttonStyle(.borderedProminent)
                    }.padding()
                } else {
                    summary
                    Text("Today").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    TodayStatsCard(stats: snapshot.today)
                    CardStateChart(breakdown: snapshot.cardStates)
                    RetentionChart(rate: snapshot.retention, period: period)
                    HeatmapChart(data: snapshot.activity)
                    Text("Activity totals follow the selected period. The calendar displays the latest year.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForecastChart(data: snapshot.forecast)
                    HourlyChart(data: snapshot.hours)
                    Text("Study hours use the selected history period. Deck totals include subdecks.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.padding()
        }
        .navigationTitle("Statistics")
        .task(id: requestID) { await loadStats() }
        .refreshable { await loadStats() }
        .sheet(isPresented: $showDecks) {
            StatsDeckPicker { deck in deckName = deck?.name; showDecks = false }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(period).font(.headline)
            HStack {
                metric("Reviews", "\(snapshot.reviewed)")
                metric("Study time", "\(snapshot.timeSpentMs / 60000)m")
                metric("Active days", "\(snapshot.activeDays)")
            }
            if snapshot.activeDays > 0 {
                Text("\(snapshot.reviewed / snapshot.activeDays) reviews per active day on average")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
    private func loadStats() async {
        let id = requestID
        let periodDays = days
        let query = search
        isLoading = true
        loadError = nil
        do {
            let result = try await statsClient.dashboard(periodDays, query)
            try Task.checkCancellation()
            guard id == requestID else { return }
            snapshot = result
            isLoading = false
        } catch is CancellationError {
        } catch {
            guard id == requestID else { return }
            loadError = error.localizedDescription
            isLoading = false
        }
    }
}

private struct StatsDeckPicker: View {
    let select: (DeckInfo?) -> Void
    @Dependency(\.deckClient) private var deckClient
    @State private var decks: [DeckTreeNode] = []
    @State private var query = ""
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Button("All decks") { select(nil) }
                ForEach(decks.filter { query.isEmpty || $0.fullName.localizedStandardContains(query) }) { deck in
                    Button(deck.fullName.replacingOccurrences(of: "::", with: " › ")) {
                        select(DeckInfo(id: deck.id, name: deck.fullName, counts: deck.counts))
                    }
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
            }
            .searchable(text: $query, prompt: "Find a deck")
            .navigationTitle("Statistics for")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task {
                do { decks = DeckPins.flatten(try deckClient.fetchTree()) }
                catch { errorMessage = error.localizedDescription }
            }
        }
    }
}
