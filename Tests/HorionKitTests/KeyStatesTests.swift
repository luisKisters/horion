import Testing
import Foundation
import HorionKit

/// The key table, cell by cell: the design direction's section 4 written out. A state or key without a line here fails.
@Suite("Key table")
struct KeyStatesTests {
    typealias Cell = (KeyState?, KeyEffect)
    static let arrows: [StateKey] = [.left, .right, .up, .down]
    static let empty = KeyState.cursor(onEvent: false)

    /// The cells of a state that are not `rest`.
    static func row(_ s: KeyState) -> (cells: [StateKey: Cell], rest: Cell) {
        let steps: [StateKey: Cell] = [.tab: (.event, .step(1)), .backTab: (.event, .step(-1))]
        let clicks: [StateKey: Cell] = [.clickEmpty: (empty, .placeCursor), .clickEvent: (.event, .openClicked)]
        func with(_ parts: [StateKey: Cell]...) -> [StateKey: Cell] { parts.reduce(into: [:]) { $0.merge($1) { $1 } } }
        func closes(_ e: KeyEffect) -> [StateKey: Cell] { [.escape: (nil, e), .clickEmpty: (nil, e), .clickEvent: (nil, e)] }
        switch s {
        case .rest:
            let shows = Dictionary(uniqueKeysWithValues: (arrows + [.enter, .shiftUp, .shiftDown]).map { ($0, (KeyState?.some(empty), KeyEffect.showCursor)) })
            return (with(steps, clicks, shows, [.escape: (.rest, .clearAway)]), (s, .nothing))
        case .cursor(let onEvent):
            return (with(steps, clicks, [
                .escape: (.rest, .hideCursor),
                .enter: onEvent ? (.event, .openAtCursor) : (.draft(.line), .newAtCursor),
                .left: (empty, .moveCursor(dx: -1, dy: 0)), .right: (empty, .moveCursor(dx: 1, dy: 0)),
                .up: (empty, .moveCursor(dx: 0, dy: -1)), .down: (empty, .moveCursor(dx: 0, dy: 1)),
                .shiftUp: (empty, .growCursor(-1)), .shiftDown: (empty, .growCursor(1)),
            ]), (s, .nothing))
        case .event:
            return (with(steps, clicks, [
                .escape: (.rest, .closeEvent), .enter: (.field(.line), .editTitle), .commandEnter: (.event, .send),
                .left: (.event, .walk(dx: -1, dy: 0)), .right: (.event, .walk(dx: 1, dy: 0)),
                .up: (.event, .walk(dx: 0, dy: -1)), .down: (.event, .walk(dx: 0, dy: 1)),
                .optionLeft: (.event, .nudge(dx: -1, dy: 0)), .optionRight: (.event, .nudge(dx: 1, dy: 0)),
                .optionUp: (.event, .nudge(dx: 0, dy: -1)), .optionDown: (.event, .nudge(dx: 0, dy: 1)),
            ]), (s, .nothing))
        case .field(let caret):
            var nudges: [StateKey: Cell] = caret == .block ? [:] : [.optionUp: (s, .nudge(dx: 0, dy: -1)), .optionDown: (s, .nudge(dx: 0, dy: 1))]
            if caret == .none { nudges[.optionLeft] = (s, .nudge(dx: -1, dy: 0)); nudges[.optionRight] = (s, .nudge(dx: 1, dy: 0)) }
            return (with(clicks, nudges, caret == .line ? [.enter: (.event, .toControl)] : [:],
                         [.escape: (.event, .leaveField), .commandEnter: (.event, .send)]), (s, .toControl))
        case .draft(let caret):
            var more: [StateKey: Cell] = caret == .block ? [:] : [.optionUp: (s, .nudge(dx: 0, dy: -1)), .optionDown: (s, .nudge(dx: 0, dy: 1))]
            if caret == .line { more[.enter] = (.event, .toControl) }
            if caret == .none {
                more[.enter] = (.event, .saveDraft)
                more[.tab] = (s, .moveField(1)); more[.backTab] = (s, .moveField(-1))
                more[.optionLeft] = (s, .nudge(dx: -1, dy: 0)); more[.optionRight] = (s, .nudge(dx: 1, dy: 0))
            }
            return (with(clicks, more, [.escape: (empty, .discardDraft), .commandEnter: (.event, .send)]), (s, .toControl))
        case .offer:
            return (with(clicks, [
                .enter: (.draft(.line), .takeOffer), .escape: (.draft(.line), .dropOffer), .commandEnter: (.event, .send),
                .optionUp: (s, .nudge(dx: 0, dy: -1)), .optionDown: (s, .nudge(dx: 0, dy: 1)),
            ]), (s, .toControl))
        case .search:
            return (with(clicks, [
                .escape: (.rest, .endSearch), .enter: (.event, .openResult), .commandEnter: (.event, .openResult),
                .down: (.search, .moveResult(1)), .tab: (.search, .moveResult(1)), .up: (.search, .moveResult(-1)), .backTab: (.search, .moveResult(-1)),
            ]), (s, .toControl))
        case .menu: return (with(closes(.closeMenu), [.commandEnter: (.event, .send)]), (s, .toControl))
        case .commandMenu(mode: true): return (with(closes(.closeOverlay), [.escape: (.commandMenu(mode: false), .paletteBack)]), (s, .toControl))
        case .calendars, .commandMenu, .sheet, .dialog: return (closes(.closeOverlay), (s, .toControl))
        case .dragging: return ([.escape: (nil, .cancelDrag)], (s, .nothing))
        }
    }

    @Test(arguments: KeyState.all) func everyKey(_ s: KeyState) {
        let row = Self.row(s)
        for k in StateKey.allCases {
            let want = row.cells[k] ?? row.rest, got = KeyStates.next(s, k)
            #expect(got.state == want.0 && got.effect == want.1, "\(s) × \(k)")
        }
    }

    @Test func keysAreReadFromTheKeyboard() {
        func k(_ code: UInt16, cmd: Bool = false, opt: Bool = false, ctrl: Bool = false, shift: Bool = false) -> StateKey? {
            StateKey(KeyInput(characters: "", keyCode: code, command: cmd, option: opt, control: ctrl, shift: shift))
        }
        #expect(k(53) == .escape && k(36) == .enter && k(76) == .enter && k(36, cmd: true) == .commandEnter)
        #expect(k(48) == .tab && k(48, shift: true) == .backTab)
        #expect([123, 124, 126, 125].map { k($0) } == [.left, .right, .up, .down])
        #expect(k(126, shift: true) == .shiftUp && k(125, shift: true) == .shiftDown && k(123, shift: true) == .left)
        #expect([123, 124, 126, 125].map { k($0, opt: true) } == [.optionLeft, .optionRight, .optionUp, .optionDown])
        #expect(k(123, cmd: true) == nil && k(125, opt: true, shift: true) == nil && k(48, ctrl: true) == nil && k(0) == nil)
    }

    @Test func theCursorStaysInsideItsDay() {
        let day = d(2026, 9, 29, 0)
        #expect(GridCursor.at(day: day, minute: 619) == GridCursor(day: day, start: 600, end: 630))
        #expect(GridCursor.at(day: day, minute: 1440).start == 1410)
        #expect(GridCursor(day: day, start: 0).moved(dx: 0, dy: -1, math: berlin).start == 0)
        #expect(GridCursor(day: day, start: 1410).moved(dx: 0, dy: 1, math: berlin).start == 1410)
        let grown = GridCursor(day: day, start: 600).grown(1).grown(1)
        #expect(grown.end == 690 && grown.isGrown)
        #expect(grown.moved(dx: 0, dy: 1, math: berlin) == GridCursor(day: day, start: 690), "down goes on from the end")
        #expect(grown.grown(-1).grown(-1).grown(-1).end == 630)
        // the night the clocks change
        #expect(GridCursor(day: d(2026, 10, 25, 0), start: 600).moved(dx: 1, dy: 0, math: berlin).day == d(2026, 10, 26, 0))
    }
}
