import SwiftUI

struct QuickActionWheel: View {
    let canUndo: Bool
    let flagged: Bool
    let select: (String) -> Void
    private let actions = ["edit", "flag", "bury", "suspend", "undo"]

    var body: some View {
        VStack(spacing: 0) {
            Text("Card actions").font(.headline).padding(.top, 24)
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 1).frame(width: 212, height: 212)
                Button { select("close") } label: {
                    Image(systemName: "xmark").font(.title3)
                        .frame(width: 50, height: 50).background(.quaternary, in: Circle())
                }
                .accessibilityLabel("Close card actions")
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    let angle = Double(index) * 2 * .pi / 5 - .pi / 2
                    Button { select(action) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: icon(action)).font(.title3)
                            Text(title(action)).font(.caption)
                        }
                        .frame(width: 76, height: 66)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .disabled(action == "undo" && !canUndo)
                    .offset(x: cos(angle) * 110, y: sin(angle) * 110)
                }
            }
            .frame(height: 300)
        }
    }
    private func title(_ action: String) -> String {
        if action == "flag" { return flagged ? "Unflag" : "Flag" }
        return action.capitalized
    }
    private func icon(_ action: String) -> String {
        switch action {
        case "edit": "pencil"
        case "flag": flagged ? "flag.fill" : "flag"
        case "bury": "tray.and.arrow.down"
        case "suspend": "pause.circle"
        default: "arrow.uturn.backward"
        }
    }
}
