import Foundation
import AnkiBackend
import AnkiProto

struct ReviewFrame: Sendable {
    let queue: Anki_Scheduler_QueuedCards
    let rendered: Anki_CardRendering_RenderCardResponse?
}

enum ReviewCardAction: Sendable, Equatable {
    case flag, bury, suspend
}

/// Scheduling and template rendering run off the main actor so buttons stay responsive.
actor ReviewEngine {
    let backend: AnkiBackend
    init(backend: AnkiBackend) { self.backend = backend }

    func load(deckId: Int64? = nil) throws -> ReviewFrame {
        if let deckId {
            var deck = Anki_Decks_DeckId()
            deck.did = deckId
            try backend.callVoid(service: AnkiBackend.Service.decks,
                                 method: AnkiBackend.DecksMethod.setCurrentDeck, request: deck)
        }
        var request = Anki_Scheduler_GetQueuedCardsRequest()
        request.fetchLimit = 2
        let queue: Anki_Scheduler_QueuedCards = try backend.invoke(
            service: AnkiBackend.Service.scheduler,
            method: AnkiBackend.SchedulerMethod.getQueuedCards, request: request
        )
        var rendered: Anki_CardRendering_RenderCardResponse?
        if let card = queue.cards.first {
            var render = Anki_CardRendering_RenderExistingCardRequest()
            render.cardID = card.card.id
            rendered = try backend.invoke(service: AnkiBackend.Service.cardRendering,
                method: AnkiBackend.CardRenderingMethod.renderExistingCard, request: render)
        }
        return ReviewFrame(queue: queue, rendered: rendered)
    }

    func answer(_ answer: Anki_Scheduler_CardAnswer) throws {
        try backend.callVoid(service: AnkiBackend.Service.scheduler,
            method: AnkiBackend.SchedulerMethod.answerCard, request: answer)
    }

    func undo() throws {
        try backend.callVoid(service: AnkiBackend.Service.collection,
            method: AnkiBackend.CollectionMethod.undo)
    }

    func change(_ action: ReviewCardAction, card: Anki_Cards_Card) throws {
        switch action {
        case .flag:
            var req = Anki_Cards_SetFlagRequest()
            req.cardIds = [card.id]
            req.flag = card.flags & 7 == 1 ? 0 : 1
            try backend.callVoid(service: AnkiBackend.Service.cards, method: 4, request: req)
        case .bury, .suspend:
            var req = Anki_Scheduler_BuryOrSuspendCardsRequest()
            req.cardIds = [card.id]
            req.mode = action == .bury ? .buryUser : .suspend
            // Three backend methods precede the collection's scheduler methods.
            try backend.callVoid(service: AnkiBackend.Service.scheduler, method: 14, request: req)
        }
    }
}
