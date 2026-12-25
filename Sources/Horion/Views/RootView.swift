import SwiftUI
import AppKit
import HorionKit

/// The window: the calendar sheet and beside it the one column. In a narrow window the column lies over the sheet.
struct RootView: View {
    @Environment(AppModel.self) private var model

    /// "Increase contrast" of macOS changed: everything is drawn again with the other lines and greys.
    @State private var strong = InkRGB.strongContrast

    var body: some View {
        let narrow = model.chromeState.narrow, open = model.rightColumnVisible
        ZStack(alignment: .trailing) {
            Theme.window
            HStack(spacing: 0) {
                CenterView().padding(ChromeDim.gap)
                if open && !narrow { RightPanelView().transition(.move(edge: .trailing)) }
            }
            if open && narrow {
                RightPanelView()
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous).strokeBorder(Theme.floatEdge, lineWidth: 0.5))
                    .popShadow().padding(ChromeDim.gap)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            OnboardingHost()
            OverlayHost()
        }
        .animation(Motion.column, value: open)
        .onGeometryChange(for: Bool.self) { $0.size.width < ChromeDim.columnBeside } action: { model.setNarrow($0) }
        .onChange(of: model.roomNeed) { model.fitRoom() }
        .overlayPreferenceValue(EditorAnchorKey.self) { anchors in
            GeometryReader { g in PanelMenuLayer(frames: anchors.mapValues { g[$0] }) }
        }
        .ignoresSafeArea()
        .preferredColorScheme(model.isPaper ? .light : .dark)
        .font(.text)
        .id(strong)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification).receive(on: RunLoop.main)) { _ in
            readContrast()
        }
        // also when the window opens again: closed, it hears nothing
        .onAppear { PanelClickAway.shared.install(model: model); if !model.options.isHeadless { readContrast() } }
    }

    private func readContrast() {
        let now = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        InkRGB.strongContrast = now
        guard now != strong else { return }
        model.gridState.scrollTarget = Double(model.gridScrollY)      // the grid that is drawn again starts where this one is
        strong = now
    }
}

/// Shown in place of the calendar when EventKit access has not been granted.
struct AccessEmptyState: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 0) {
            SFIcon(name: "calendar", size: 40, color: Theme.fg3).padding(.bottom, Space.l)
            Text("Horion needs access to your calendars").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
            Text("They come from the Calendar app and stay on this Mac.")
                .font(.text).foregroundStyle(Theme.fg2).padding(.top, 8)
            Group {
                if model.authState == .notDetermined { HButton(title: "Allow access", kind: .primary) { model.requestAccess() } }
                else { HButton(title: "Open Privacy Settings", kind: .primary) { model.openPrivacySettings() } }
            }.padding(.top, Space.l)
            if model.services.google.config.clientID != nil {
                HButton(title: "Continue with Google instead", kind: .ghost) { model.continueWithGoogle() }.padding(.top, Space.s)
            }
            HStack(spacing: 6) {
                PanelIcon(name: .lock)
                Text("System Settings, Privacy & Security, Calendars").font(.small).foregroundStyle(Theme.fg3)
            }.padding(.top, Space.l)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
