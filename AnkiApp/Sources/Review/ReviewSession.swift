import SwiftUI
import AnkiKit
import AnkiBackend
import AnkiProto
import Dependencies
import Foundation

@Observable @MainActor
final class ReviewSession {
    let deckId: Int64
    @ObservationIgnored @Dependency(\.ankiBackend) var backend
    @ObservationIgnored private lazy var engine = ReviewEngine(backend: backend)
    private(set) var frontHTML = ""
    private(set) var backHTML = ""
    private(set) var showAnswer = false
    private(set) var sessionStats: SessionStats = .init()
    private(set) var remainingCounts: DeckCounts = .zero
    private(set) var isFinished = false
    private(set) var isBusy = false
    private(set) var nextIntervals: [Rating: String] = [:]
    var errorMessage: String?
    private var reviewStartTime: Date = .now
    private var currentQueuedCard: Anki_Scheduler_QueuedCards.QueuedCard?
    private var undoStats: [SessionStats] = []
    private var inputReadyAt = Date.distantPast
    var canUndo: Bool { !undoStats.isEmpty && !isBusy }
    var canAct: Bool { currentQueuedCard != nil && !isBusy && Date() >= inputReadyAt }
    var currentNoteID: Int64? { currentQueuedCard?.card.noteID }
    var isFlagged: Bool { (currentQueuedCard?.card.flags ?? 0) & 7 != 0 }

    init(deckId: Int64) { self.deckId = deckId }

    func start() {
        guard currentQueuedCard == nil && !isBusy && !isFinished else { return }
        isBusy = true
        Task {
            do { apply(try await engine.load(deckId: deckId)) }
            catch { errorMessage = error.localizedDescription }
            isBusy = false
        }
    }

    func revealAnswer() {
        guard canAct else { return }
        showAnswer = true
        inputReadyAt = Date().addingTimeInterval(0.25)
    }

    func answer(rating: Rating) {
        guard canAct, showAnswer, let queued = currentQueuedCard else { return }
        isBusy = true
        let timeSpent = UInt32(min(Double(UInt32.max), max(0, Date().timeIntervalSince(reviewStartTime) * 1000)))
        var answer = Anki_Scheduler_CardAnswer()
        answer.cardID = queued.card.id
        answer.currentState = queued.states.current
        switch rating {
        case .again: answer.newState = queued.states.again; answer.rating = .again
        case .hard: answer.newState = queued.states.hard; answer.rating = .hard
        case .good: answer.newState = queued.states.good; answer.rating = .good
        case .easy: answer.newState = queued.states.easy; answer.rating = .easy
        }
        answer.answeredAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
        answer.millisecondsTaken = timeSpent
        let request = answer
        Task {
            do {
                try await engine.answer(request)
                rememberUndo()
                sessionStats.reviewed += 1
                if rating != .again { sessionStats.correct += 1 }
                sessionStats.totalTimeMs += Int(timeSpent)
                currentQueuedCard = nil
                apply(try await engine.load())
            } catch {
                // Keep a failed answer visible, and never silently skip a card.
                errorMessage = error.localizedDescription
            }
            isBusy = false
        }
    }

    func undoLastAnswer() {
        guard canUndo, let previous = undoStats.last else { return }
        isBusy = true
        Task {
            do {
                try await engine.undo()
                undoStats.removeLast()
                sessionStats = previous
                currentQueuedCard = nil
                apply(try await engine.load())
            } catch { errorMessage = error.localizedDescription }
            isBusy = false
        }
    }

    func changeCard(_ action: ReviewCardAction) {
        guard canAct, let card = currentQueuedCard?.card else { return }
        let wasShowingAnswer = showAnswer
        isBusy = true
        Task {
            do {
                try await engine.change(action, card: card)
                rememberUndo()
                currentQueuedCard = nil
                apply(try await engine.load())
                if action == .flag { showAnswer = wasShowingAnswer }
            } catch { errorMessage = error.localizedDescription }
            isBusy = false
        }
    }

    func reloadAfterEdit() {
        undoStats = []
        reload()
    }

    func reload() {
        guard !isBusy else { return }
        isBusy = true
        Task {
            do { apply(try await engine.load()) }
            catch { errorMessage = error.localizedDescription }
            isBusy = false
        }
    }

    private func rememberUndo() {
        undoStats.append(sessionStats)
        if undoStats.count > 30 { undoStats.removeFirst() }
    }

    private func apply(_ frame: ReviewFrame) {
        let response = frame.queue
        remainingCounts = DeckCounts(newCount: Int(response.newCount),
            learnCount: Int(response.learningCount), reviewCount: Int(response.reviewCount))
        currentQueuedCard = response.cards.first
        isFinished = currentQueuedCard == nil
        showAnswer = false
        reviewStartTime = .now
        inputReadyAt = Date().addingTimeInterval(0.25)
        guard let queued = currentQueuedCard, let rendered = frame.rendered else { return }
        let css = "<style>\(rendered.css)</style>"
        frontHTML = css + renderNodes(rendered.questionNodes)
        backHTML = css + renderNodes(rendered.answerNodes)
        let states = queued.states
        nextIntervals = [
            .again: formatInterval(scheduledSecs(states.again)),
            .hard: formatInterval(scheduledSecs(states.hard)),
            .good: formatInterval(scheduledSecs(states.good)),
            .easy: formatInterval(scheduledSecs(states.easy)),
        ]
    }

    /// Extract the next interval from the scheduling state.
    /// Returns seconds for learning/relearning, days converted to seconds for review.
    private func scheduledSecs(_ state: Anki_Scheduler_SchedulingState) -> UInt32 {
        switch state.kind {
        case .normal(let n):
            return normalScheduledSecs(n)
        case .filtered:
            // Filtered decks — show 0 (can't predict)
            return 0
        case .none:
            return 0
        }
    }

    private func normalScheduledSecs(_ normal: Anki_Scheduler_SchedulingState.Normal) -> UInt32 {
        switch normal.kind {
        case .new: return 0
        case .learning(let s): return s.scheduledSecs
        case .review(let s): return s.scheduledDays * 86400 // days → seconds
        case .relearning(let s): return s.learning.scheduledSecs
        case .none: return 0
        }
    }

    private func formatInterval(_ secs: UInt32) -> String {
        if secs < 60 { return "\(secs)s" }
        let mins = secs / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        if days < 30 { return "\(days)d" }
        let months = days / 30
        if months < 12 { return "\(months)mo" }
        let years = Double(days) / 365.0
        return String(format: "%.1fy", years)
    }

    private func renderNodes(_ nodes: [Anki_CardRendering_RenderedTemplateNode]) -> String {
        nodes.map { node -> String in
            switch node.value {
            case .text(let text): return text
            case .replacement(let r): return r.currentText
            case .none: return ""
            }
        }.joined()
    }
}
