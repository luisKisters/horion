import SwiftUI
import HorionKit

/// Settings: three pages behind one switch, each a short list of rows (`AppModel.settingsForm`). A row has its name on the left and
/// its controls on the right. The keyboard's control has the focus ring and scrolls into view.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var model
    /// The height is the most it takes: a short page makes a short dialog, and its top edge stays where it is.
    static let size = CGSize(width: 600, height: 600)

    var body: some View {
        GeometryReader { geo in
            let most = min(Self.size.height, geo.size.height - 48)
            VStack(spacing: 0) {
                ZStack {
                    SettingsControlView(control: model.settingsPages)
                    HStack {
                        Text("Settings").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
                        Spacer()
                        IconButton(name: "xmark", help: "Close  esc") { model.closeOverlay() }
                    }
                }
                .padding(.leading, Space.xl).padding(.trailing, Space.l).padding(.vertical, Space.l)
                ScrollViewReader { proxy in
                    ViewThatFits(in: .vertical) {
                        page
                        ScrollView(.vertical) { page }
                    }
                    .id(model.services.settingsPage)
                    .onChange(of: model.settingsFocus.at) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }
            .frame(width: min(Self.size.width, geo.size.width - 48))
            .surface()
            .simultaneousGesture(TapGesture().onEnded { model.settingsFocus.at = nil })
            .frame(maxWidth: .infinity, maxHeight: most, alignment: .top)
            .frame(maxHeight: .infinity)
        }
        .onAppear { model.settingsFocus.opensAtLogin = LoginItem.isOn }
        .onDisappear { model.settingsFocus.at = nil }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            ForEach(model.settingsForm(model.services.settingsPage)) { SettingsGroup(group: $0) }
        }
        .padding(.horizontal, Space.xl).padding(.bottom, Space.xl).padding(.top, Space.xs)
    }
}

private struct SettingsGroup: View {
    let group: SettingsGroupData
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let t = group.title { Text(t).font(.label).foregroundStyle(Theme.fg2).padding(.horizontal, Space.m) }
            VStack(spacing: 0) { ForEach(group.rows) { SettingsRow(row: $0) } }
                .padding(.vertical, Space.xs)
                .background(RoundedRectangle(cornerRadius: Radius.card).fill(Theme.groupFill))
        }
    }
}

private struct SettingsRow: View {
    let row: SettingsRowData
    var body: some View {
        HStack(spacing: Space.s) {
            if let hex = row.dot { Circle().fill(Theme.calendarMark(hex)).frame(width: Dim.dot, height: Dim.dot) }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.text).foregroundStyle(Theme.fg)
                if let d = row.detail { Text(d).font(.small).foregroundStyle(Theme.fg3) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(row.controls) { SettingsControlView(control: $0, name: row.title) }
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.xs)
        .frame(minHeight: row.dot == nil ? Dim.settingsRow : Dim.field)
    }
}

private struct SettingsControlView: View {
    @Environment(AppModel.self) private var model
    let control: SettingsControl
    var name = "Page"
    var body: some View {
        let focused = model.settingsFocus.at == control.id
        Group {
            switch control.kind {
            case .toggle(let on, let flip): PanelSwitch(label: "", isOn: on, focused: focused, action: flip).accessibilityLabel(name)
            case .choice(let titles, let on, let set) where control.opens:
                Menu {
                    ForEach(Array(titles.enumerated()), id: \.offset) { i, t in Toggle(t, isOn: Binding(get: { i == on }, set: { _ in set(i) })) }
                } label: {
                    HStack(spacing: 6) {
                        Text(on.map { titles[$0] } ?? "").lineLimit(1).truncationMode(.tail).frame(maxWidth: 220)
                        ChromeIcon(name: .down, size: 12)
                    }
                    .buttonFace(.secondary)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(name)
            case .choice(let titles, let on, let set): Segmented(options: titles.enumerated().map { ($0.offset, $0.element) }, selection: on ?? -1, enabled: control.enabled, onSelect: set)
            case .button(let title, let kind, let press): HButton(title: title, kind: kind, action: press)
            case .recorder(let s, let others, let fallback, let set):
                ShortcutRecorder(shortcut: s, others: others, fallback: fallback, recording: Binding(get: { model.settingsFocus.recording == control.id }, set: { model.settingsFocus.recording = $0 ? control.id : nil }), onChange: set)
            }
        }
        .fixedSize().accessibilityHint(name)
        .disabled(!control.enabled).opacity(control.enabled ? 1 : 0.4)
        .overlay {
            if focused, !isToggle { RoundedRectangle(cornerRadius: Radius.control + 3).strokeBorder(Theme.focus, lineWidth: 2).padding(-3).allowsHitTesting(false) }
        }
        .id(control.id)
    }
    private var isToggle: Bool { if case .toggle = control.kind { true } else { false } }
}
