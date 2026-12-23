import SwiftUI
import AppKit
import HorionKit

/// The call: its link (click to edit) with Remove and Copy at the end, and the wide Join under it. A web address that is no call shows
/// without Join. A Google Meet of a new event says when its link comes. "Paste a link…" shows an empty field.
struct PanelCallRow: View {
    @Environment(AppModel.self) private var model
    let e: CalendarEvent
    let canEdit: Bool
    var focus: FocusState<PanelFocus?>.Binding

    var body: some View {
        let call = CallLink.parse(e)
        let base = model.edits.unsent[e.id]?.base
        let gone = base.flatMap { CallLink.parse($0) }
        VStack(alignment: .leading, spacing: 8) {
            if model.edits.newMeet.contains(e.id) {
                line { Text("Google Meet, link comes on save").foregroundStyle(Theme.fg2).lineLimit(1) } end: { remove.panelStop(.callButton, radius: Radius.small, inset: 0) }
            } else if let link = call?.display ?? model.callLinkText(e) {
                line {
                    LinkField(value: link, editable: canEdit, focus: focus) { model.setCallLink($0) }
                } end: {
                    if base != nil && gone == nil && call != nil { UnsentDot(removed: false) }
                    if canEdit { remove }
                    CopyLinkButton { model.copyCallLink(e) }
                }
                if let call {
                    JoinBigButton(call: call) { model.joinCall(e) }.panelStop(.join, radius: Radius.control, inset: -2)
                }
            } else if let gone, model.panelMenus.opened != .call {
                line {
                    Text(gone.kind == .meet ? "Google Meet \(gone.code ?? "")" : gone.display).strikethrough().foregroundStyle(Theme.fg3).lineLimit(1)
                } end: {
                    UnsentDot(removed: true)
                    PanelIconButton(icon: .history, size: Dim.iconButtonSmall, glyph: Dim.iconGlyphSmall) { model.restoreCall() }.help("Keep the call").accessibilityLabel("Keep the call")
                        .panelStop(.callButton, radius: Radius.small, inset: 0)
                }
            } else {
                LinkField(value: "", placeholder: "Paste a Zoom, Teams or other link", editable: true, focus: focus) { model.setCallLink($0) }
            }
        }
    }

    private var remove: some View {
        PanelIconButton(icon: .x, size: Dim.iconButtonSmall, glyph: Dim.iconGlyphSmall) { model.removeCall() }.help("Remove call").accessibilityLabel("Remove call")
    }

    private func line<A: View, B: View>(@ViewBuilder _ text: () -> A, @ViewBuilder end: () -> B) -> some View {
        HStack(spacing: 10) {
            text().frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) { end() }.padding(.trailing, PanelMetrics.smallIconBleed)
        }
        .frame(height: 20)
    }
}

/// `.joinbig`: the whole width, a Primary button (`Dim.button`). design/call-link round 3: the filled ink Join (act fill, onAct 600 text, the call
/// logo, "Join Google Meet") with the ⌘ J keycaps tinted into the fill.
struct JoinBigButton: View {
    let call: CallLink
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            JoinFillLabel(call: call, hot: hover)
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help("Join \(call.name)  \u{2318}J")
    }
}

/// The filled ink Join's face, shared by the event's Join and the right column's (design/call-link `.btn--fill.jw`).
struct JoinFillLabel: View {
    let call: CallLink
    var height: CGFloat?
    var hot = false
    var body: some View {
        HStack(spacing: 7) {
            CallLogo(kind: call.kind, size: 15, glyphColor: Theme.onKey)
            Text(call.kind == .other ? "Join call" : "Join \(call.name)").font(.textSemibold).tracking(TypeTrack.text)
            Keycap(text: "\u{2318}J", onAct: true)
        }
        .buttonFace(.primary, hot: hot, fullWidth: true, height: height)
    }
}

/// The meeting link, click to edit. A refused text goes back to the link.
struct LinkField: View {
    @Environment(AppModel.self) private var model
    let value: String
    var placeholder = "Meeting link"
    let editable: Bool
    var focus: FocusState<PanelFocus?>.Binding
    let commit: (String) -> Bool
    @State private var text = ""

    var body: some View {
        let focused = focus.wrappedValue == .video
        TextField("", text: $text, prompt: nil)
            .textFieldStyle(.plain).font(.text).foregroundStyle(Theme.fg).lineLimit(1).accessibilityLabel("Meeting link")
            .focused(focus, equals: .video).disabled(!editable)
            .onSubmit { apply(); model.movePanelStop(1) }
            .panelPlaceholder(placeholder, when: text.isEmpty)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .editorField(focused: focused, editable: editable)
            .panelStop(.link)
            .onAppear { text = value }
            .onChange(of: value) { _, v in if !focused { text = v } }
            .onChange(of: text) { _, t in if focused && t != value { model.panelMenus.pending = apply } }
            .onChange(of: focused) { _, f in if !f { apply() } }
    }

    private func apply() {
        model.panelMenus.pending = nil
        if text != value && !commit(text) { text = value }
    }
}

/// `.dot`: a change that is not sent yet (a guest or a call added or removed).
struct UnsentDot: View {
    let removed: Bool
    var body: some View {
        Circle().fill(Theme.fg2).frame(width: 6, height: 6).padding(.horizontal, 4)
            .help(removed ? "Removed, not sent yet" : "Added, not sent yet")
    }
}
