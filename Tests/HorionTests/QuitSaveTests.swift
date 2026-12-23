import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-22: quit saves what was typed, and a failed save does not throw it away.
@MainActor
@Suite("Quit and failed saves keep what you typed")
struct QuitSaveTests {
    func model(coalescing: Bool = false) -> (AppModel, DemoStore) {
        let store = DemoStore()
        store.coalescesTextEdits = coalescing
        return (AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false), store)
    }
    func draft(_ m: AppModel) -> CalendarEvent {
        let s = m.math.date(on: DemoDataV4.day(10, 1), minutes: 12 * 60)
        return m.createEvent(start: s, end: s.addingTimeInterval(3600))!
    }
    func stored(_ s: DemoStore, _ id: String) -> CalendarEvent? {
        s.events(in: DateInterval(start: DemoDataV4.day(1, 1), end: DemoDataV4.day(1, 1, year: 2028))).first { $0.id == id }
    }

    @Test func quitSavesTheLastTypedText() {
        let (m, store) = model(coalescing: true)
        let e = m.layout.timed[1].first { $0.event.title == "Standup" }!.event
        m.select(eventID: e.id)
        m.updateSelected { $0.title = "Span" }
        #expect(stored(store, e.id)?.title == "Standup")       // still waiting for the 0.6 s timer
        #expect(m.prepareForQuit())
        #expect(stored(store, e.id)?.title == "Span")
    }

    @Test func quitSavesANewEventWithATitle() {
        let (m, store) = model()
        let e = draft(m)
        m.updateSelected { $0.title = "Lunch" }
        #expect(m.prepareForQuit())
        #expect(stored(store, e.id)?.title == "Lunch" && m.draft == nil)
    }

    @Test func aFailedDraftSaveKeepsTheDraft() {
        let (m, store) = model()
        let e = draft(m)
        m.updateSelected { $0.title = "Lunch"; $0.notes = "Bring the plans" }
        store.failWrites = true
        m.saveDraft(notify: false)
        #expect(m.isDraftOpen && m.draft?.title == "Lunch" && m.draft?.notes == "Bring the plans")
        #expect(m.toast?.text.contains("Could not save") == true)
        #expect(stored(store, e.id) == nil)
        #expect(!m.prepareForQuit())          // quit stays: the app would close with the draft unsaved
        #expect(m.isDraftOpen)
        store.failWrites = false
        m.saveDraft(notify: false)
        #expect(stored(store, e.id)?.title == "Lunch" && m.draft == nil)
    }

    @Test func aFailedTextSaveShowsWhatIsStored() {
        let (m, store) = model(coalescing: true)
        let e = m.layout.timed[1].first { $0.event.title == "Standup" }!.event
        m.select(eventID: e.id)
        m.updateSelected { $0.title = "Span" }
        store.failWrites = true
        m.flushPendingEdit()
        #expect(m.layout.timed[1].contains { $0.event.id == e.id && $0.event.title == "Standup" })
        #expect(m.selectedEvent?.title == "Standup")
    }

    @Test func aRefusedNewEventOpensAgainAsTheDraft() {
        let (m, store) = model()
        let e = draft(m)
        m.updateSelected { $0.title = "Lunch" }
        m.saveDraft(notify: false)
        let saved = stored(store, e.id)!
        m.restoreDraft(saved, was: saved.id)  // what Google's refusal does, after the draft was closed
        #expect(m.isDraftOpen && m.draft?.title == "Lunch")
        let other = draft(m)                  // another draft open: the refused one does not replace it
        m.restoreDraft(saved, was: saved.id)
        #expect(m.draft?.id == other.id)
    }

    @Test func aRefusedNewEventKeepsTheTextTypedJustBefore() {
        let (m, store) = model(coalescing: true)
        let e = draft(m)
        m.updateSelected { $0.title = "Lunch" }
        m.saveDraft(notify: false)
        let saved = stored(store, e.id)!
        m.select(eventID: saved.id)
        m.updateSelected { $0.title = "Lunch with Sam" }   // waits 0.6 s to be saved when the refusal comes
        m.restoreDraft(saved, was: saved.id)
        #expect(m.isDraftOpen && m.draft?.title == "Lunch with Sam" && m.edits.pendingEdit == nil)
    }

    @Test func aRefusedWriteKeepsTheAppOpenAlsoAfterTheWait() {
        #expect(!AppDelegate.mayQuit(refused: true, late: true, unsent: false))
        #expect(!AppDelegate.mayQuit(refused: false, late: false, unsent: true))
        #expect(AppDelegate.mayQuit(refused: false, late: true, unsent: true))
    }

    @Test func aNewEventDoesNotReplaceADraftThatCouldNotBeSaved() {
        let (m, store) = model()
        let e = draft(m)
        m.updateSelected { $0.title = "Lunch" }
        store.failWrites = true
        let s = m.math.date(on: DemoDataV4.day(10, 2), minutes: 9 * 60)
        #expect(m.createEvent(start: s, end: s.addingTimeInterval(3600)) == nil)
        #expect(m.isDraftOpen && m.draft?.id == e.id && m.draft?.title == "Lunch")
    }
}
