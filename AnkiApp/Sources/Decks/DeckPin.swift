import SwiftUI
import AnkiKit
import AnkiSync

enum DeckPins {
    static func key(_ id: Int64) -> String { "\(ProfileStore.active.id):\(id)" }
    static func contains(_ value: String, id: Int64) -> Bool {
        value.split(separator: "|").contains(Substring(key(id)))
    }
    static func toggled(_ value: String, id: Int64) -> String {
        var keys = Set(value.split(separator: "|").map(String.init))
        let key = key(id)
        if keys.contains(key) { keys.remove(key) } else { keys.insert(key) }
        return keys.sorted().joined(separator: "|")
    }
    static func flatten(_ nodes: [DeckTreeNode]) -> [DeckTreeNode] {
        nodes.flatMap { [$0] + flatten($0.children) }
    }
}

struct DeckPin: ViewModifier {
    let id: Int64
    @AppStorage("pinnedDeckIDs") private var pins = ""
    private var pinned: Bool { DeckPins.contains(pins, id: id) }
    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) { button }
            .contextMenu { button }
    }
    private var button: some View {
        Button {
            pins = DeckPins.toggled(pins, id: id)
        } label: {
            Label(pinned ? "Unpin deck" : "Pin deck", systemImage: pinned ? "pin.slash" : "pin")
        }
        .tint(.orange)
    }
}

struct PinnedDeckSection: View {
    let nodes: [DeckTreeNode]
    @AppStorage("pinnedDeckIDs") private var pins = ""
    private var pinned: [DeckTreeNode] {
        DeckPins.flatten(nodes).filter { DeckPins.contains(pins, id: $0.id) }
    }
    var body: some View {
        if !pinned.isEmpty {
            Section("Pinned") {
                ForEach(pinned) { node in
                    NavigationLink(value: DeckInfo(id: node.id, name: node.fullName, counts: node.counts)) {
                        HStack {
                            Image(systemName: "pin.fill").foregroundStyle(.orange)
                            Text(node.fullName.replacingOccurrences(of: "::", with: " › "))
                            Spacer()
                            DeckCountsView(counts: node.counts)
                        }
                    }
                    .modifier(DeckPin(id: node.id))
                }
            }
        }
    }
}
