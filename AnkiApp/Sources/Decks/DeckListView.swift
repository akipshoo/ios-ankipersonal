import SwiftUI
import AnkiKit
import AnkiClients
import Dependencies

struct DeckListView: View {
    @Dependency(\.deckClient) var deckClient
    @State private var tree: [DeckTreeNode] = []
    @State private var isLoading = true
    @AppStorage("deckNavigationFolders") private var useFolders = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if tree.isEmpty {
                ContentUnavailableView(
                    "No Decks",
                    systemImage: "rectangle.stack",
                    description: Text("Sync with AnkiWeb to get your decks.")
                )
            } else {
                VStack(spacing: 0) {
                    Picker("Deck navigation", selection: $useFolders) {
                        Text("Folders").tag(true)
                        Text("Tree").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    if useFolders {
                        DeckBrowser(nodes: tree, showPinned: true)
                    } else {
                        List {
                            PinnedDeckSection(nodes: tree)
                            ForEach(tree) { node in
                                DeckTreeRow(node: node)
                            }
                        }
                    }
                }
                .navigationDestination(for: DeckInfo.self) { deck in
                    DeckDetailView(deck: deck)
                }
                .navigationDestination(for: DeckFolder.self) { folder in
                    if let node = findDeck(folder.id, in: tree) {
                        DeckBrowser(nodes: node.children, parent: node)
                            .navigationTitle(node.name)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
            }
        }
        .navigationTitle("Decks")
        .task {
            await loadDecks()
        }
        .refreshable {
            await loadDecks()
        }
    }

    private func loadDecks() async {
        do {
            tree = try deckClient.fetchTree()
        } catch {
            print("[DeckListView] Error loading decks: \(error)")
            tree = []
        }
        isLoading = false
    }

    private func findDeck(_ id: Int64, in nodes: [DeckTreeNode]) -> DeckTreeNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = findDeck(id, in: node.children) { return found }
        }
        return nil
    }
}

/// The original expandable deck list, available alongside folder navigation.
private struct DeckTreeRow: View {
    let node: DeckTreeNode

    var body: some View {
        Group {
        if node.children.isEmpty {
            NavigationLink(value: deckInfo) { rowContent }
        } else {
            DisclosureGroup {
                ForEach(node.children) { child in
                    DeckTreeRow(node: child)
                }
            } label: {
                NavigationLink(value: deckInfo) { rowContent }
            }
        }
        }
        .modifier(DeckPin(id: node.id))
    }

    private var rowContent: some View {
        HStack {
            Text(node.name)
            Spacer()
            DeckCountsView(counts: node.counts)
        }
    }

    private var deckInfo: DeckInfo {
        DeckInfo(id: node.id, name: node.fullName, counts: node.counts)
    }
}

private struct DeckFolder: Hashable {
    let id: Int64
}

private struct DeckBrowser: View {
    let nodes: [DeckTreeNode]
    var parent: DeckTreeNode? = nil
    var showPinned = false
    @State private var searchText = ""

    private var query: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var visibleNodes: [DeckTreeNode] {
        if query.isEmpty { return nodes }
        return flatten(nodes).filter { $0.fullName.localizedStandardContains(query) }
    }

    private func flatten(_ nodes: [DeckTreeNode]) -> [DeckTreeNode] {
        nodes.flatMap { [$0] + flatten($0.children) }
    }

    var body: some View {
        List {
            if showPinned && query.isEmpty { PinnedDeckSection(nodes: nodes) }
            if let parent, query.isEmpty {
                Section {
                    NavigationLink(value: deckInfo(parent)) {
                        Label("Study this deck", systemImage: "play.circle.fill")
                            .font(.headline)
                    }
                } header: {
                    Text(parent.fullName.replacingOccurrences(of: "::", with: " › "))
                } footer: {
                    Text("Includes cards from its subdecks.")
                }
            }
            Section {
                ForEach(visibleNodes) { node in
                    Group {
                    if node.children.isEmpty {
                        NavigationLink(value: deckInfo(node)) { row(node) }
                    } else {
                        NavigationLink(value: DeckFolder(id: node.id)) { row(node) }
                    }
                    }
                    .modifier(DeckPin(id: node.id))
                }
            }
        }
        .searchable(text: $searchText, prompt: "Find a deck")
        .overlay {
            if !query.isEmpty && visibleNodes.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    private func row(_ node: DeckTreeNode) -> some View {
        HStack(spacing: 12) {
            Image(systemName: node.children.isEmpty ? "rectangle.stack" : "folder")
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(node.name)
                if !query.isEmpty {
                    Text(node.fullName.replacingOccurrences(of: "::", with: " › "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if !node.children.isEmpty {
                    Text("\(node.children.count) subdecks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            DeckCountsView(counts: node.counts)
        }
        .padding(.vertical, 5)
    }

    private func deckInfo(_ node: DeckTreeNode) -> DeckInfo {
        DeckInfo(id: node.id, name: node.fullName, counts: node.counts)
    }
}
