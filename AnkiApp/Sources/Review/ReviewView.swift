import SwiftUI
import AnkiKit
import AnkiClients
import Dependencies

struct ReviewView: View {
    let deckId: Int64
    let onDismiss: () -> Void

    @State private var session: ReviewSession
    @State private var showActions = false
    @State private var editingNote: NoteRecord?
    @State private var pendingEditID: Int64?
    @State private var readyCardHTML: String?
    private var displayedHTML: String { session.showAnswer ? session.backHTML : session.frontHTML }
    private var presentationReady: Bool {
        !displayedHTML.contains("image-occlusion-container") || readyCardHTML == displayedHTML
    }
    @Dependency(\.noteClient) private var noteClient

    init(deckId: Int64, onDismiss: @escaping () -> Void) {
        self.deckId = deckId
        self.onDismiss = onDismiss
        self._session = State(initialValue: ReviewSession(deckId: deckId))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    countChip("New", count: session.remainingCounts.newCount, color: .blue)
                    countChip("Learn", count: session.remainingCounts.learnCount, color: .orange)
                    countChip("Review", count: session.remainingCounts.reviewCount, color: .green)
                    Spacer()
                    Text("\(session.sessionStats.reviewed) done")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)

                if session.isFinished {
                    finishedView
                } else {
                    cardView
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !session.isFinished {
                        Button("Done") { onDismiss() }
                            .disabled(session.isBusy)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if session.canUndo {
                        Button {
                            session.undoLastAnswer()
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !session.isFinished {
                        Button { showActions = true } label: {
                            Label("Card actions", systemImage: "circle.grid.cross")
                        }
                        .disabled(session.isBusy)
                    }
                }
            }
        }
        .alert("Review couldn't continue", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("Retry") { session.errorMessage = nil; session.reload() }
            Button("Close", role: .cancel) { session.errorMessage = nil }
        } message: {
            Text(session.errorMessage ?? "Please try again.")
        }
        .sheet(isPresented: $showActions, onDismiss: {
            guard let id = pendingEditID else { return }
            pendingEditID = nil
            do { editingNote = try noteClient.fetch(id) }
            catch { session.errorMessage = error.localizedDescription }
        }) {
            QuickActionWheel(canUndo: session.canUndo, flagged: session.isFlagged) { action in
                showActions = false
                switch action {
                case "undo": session.undoLastAnswer()
                case "flag": session.changeCard(.flag)
                case "bury": session.changeCard(.bury)
                case "suspend": session.changeCard(.suspend)
                case "edit":
                    pendingEditID = session.currentNoteID
                default: break
                }
            }
            .presentationDetents([.height(360)])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingNote) { note in
            NavigationStack {
                NoteEditorView(note: note) {
                    editingNote = nil
                    session.reloadAfterEdit()
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editingNote = nil }
                    }
                }
            }
        }
        .task {
            session.start()
        }
    }

    private func countChip(_ title: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(.secondary)
            Text("\(count)")
                .fontWeight(.semibold)
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .font(.caption)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(color.opacity(0.1), in: Capsule())
    }

    @ViewBuilder
    private var cardView: some View {
        VStack(spacing: 0) {
            CardWebView(html: displayedHTML, onGesture: { gesture in
                guard !showActions && editingNote == nil && presentationReady else { return }
                if !session.showAnswer {
                    session.revealAnswer()
                    return
                }
                switch gesture {
                case "good": session.answer(rating: .good)
                case "again": session.answer(rating: .again)
                default: break
                }
            }, onOcclusionReady: { html in readyCardHTML = html })
            .overlay(alignment: .topTrailing) {
                if session.isBusy { ProgressView().padding(12) }
                else if !presentationReady {
                    ProgressView("Preparing masks…").font(.caption).padding(12)
                }
            }

            if session.showAnswer {
                answerButtons.disabled(!presentationReady)
            } else {
                Button {
                    session.revealAnswer()
                } label: {
                    Text("Show Answer")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.borderedProminent)
                .padding()
                .disabled(session.isBusy || !presentationReady)
            }
        }
    }

    private var answerButtons: some View {
        HStack(spacing: 8) {
            ratingButton(.again, color: .red)
            ratingButton(.hard, color: .orange)
            ratingButton(.good, color: .green)
            ratingButton(.easy, color: .blue)
        }
        .padding()
    }

    private func ratingButton(_ rating: Rating, color: Color) -> some View {
        Button {
            session.answer(rating: rating)
        } label: {
            VStack(spacing: 4) {
                Text(session.nextIntervals[rating] ?? "")
                    .font(.caption2)
                Text(ratingLabel(rating))
                    .font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.bordered)
        .tint(color)
        .disabled(session.isBusy)
    }

    private func ratingLabel(_ rating: Rating) -> String {
        switch rating {
        case .again: "Again"
        case .hard: "Hard"
        case .good: "Good"
        case .easy: "Easy"
        }
    }

    private func formatInterval(_ days: Int) -> String {
        if days == 0 { return "<1d" }
        if days < 30 { return "\(days)d" }
        if days < 365 { return "\(days / 30)mo" }
        return String(format: "%.1fy", Double(days) / 365.0)
    }

    private var finishedView: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("Congratulations!")
                .font(.title2.weight(.semibold))
            Text("You've reviewed \(session.sessionStats.reviewed) cards")
                .foregroundStyle(.secondary)
            if session.sessionStats.reviewed > 0 {
                Text("Accuracy: \(Int(session.sessionStats.accuracy * 100))%")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") { onDismiss() }
                .buttonStyle(.borderedProminent)
                .padding()
        }
    }
}
