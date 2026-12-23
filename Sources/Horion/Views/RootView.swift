import SwiftUI
import AppKit
import HorionKit

/// The window: the calendar sheet and beside it the one column. In a narrow window the column lies over the sheet.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let narrow = model.chromeState.narrow, open = model.rightColumnVisible
        ZStack(alignment: .trailing) {
            Theme.rail
            HStack(spacing: 0) {
                CenterView().padding(ChromeDim.gap)
                if open && !narrow { RightPanelView().transition(.move(edge: .trailing)) }
            }
            if open && narrow {
                RightPanelView()
                    .clipShape(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous).strokeBorder(Theme.hair2, lineWidth: 1))
                    .popShadow().padding(ChromeDim.gap)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            OnboardingHost()
            OverlayHost()
        }
        .animation(Motion.column, value: open)
        .onGeometryChange(for: Bool.self) { $0.size.width < ChromeDim.columnBeside } action: { model.setNarrow($0) }
        .overlayPreferenceValue(EditorAnchorKey.self) { anchors in
            GeometryReader { g in PanelMenuLayer(frames: anchors.mapValues { g[$0] }) }
        }
        .ignoresSafeArea()
        .preferredColorScheme(model.settings.appearance == .dark ? .dark : model.settings.appearance == .light ? .light : nil)
        .font(.text)
        .onChange(of: model.settings.reduceMotion) { _, v in Motion.override = v }
        .onAppear { PanelClickAway.shared.install(model: model) }
    }
}

/// Shown in place of the calendar when EventKit access has not been granted.
struct AccessEmptyState: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 0) {
            EmptyArt(kind: .lock, size: 96).padding(.bottom, 14)
            Text("Horion needs access to your calendars").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.paper)
            Text("Events stay on this Mac. Horion reads them through\nmacOS and never sends them anywhere.")
                .font(.text).foregroundStyle(Theme.haze).multilineTextAlignment(.center).lineSpacing(3).padding(.top, 8)
            HStack(spacing: 8) {
                if model.authState == .notDetermined { PrimaryButton(title: "Allow access") { model.requestAccess() } }
                else { PrimaryButton(title: "Open Privacy Settings") { model.openPrivacySettings() } }
                SecondaryButton(title: "How it works") { model.showToast("Horion reads Google and iCloud calendars through macOS EventKit") }
            }.padding(.top, 16)
            HStack(spacing: 6) {
                SFIcon(name: "lock", size: 11, color: Theme.hazeDim)
                Text("System Settings, Privacy and Security, Calendars").font(.small).foregroundStyle(Theme.hazeDim)
            }.padding(.top, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Theme.actSoft, .clear], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 360))
    }
}
