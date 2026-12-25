import Testing
import Foundation
import AppKit
import SwiftUI
@testable import Horion

/// One colour table, used by SwiftUI and CoreGraphics alike.
@MainActor
@Suite("design tokens")
struct TokenTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The sRGB components of a SwiftUI colour in an appearance.
    static func rgb(_ c: Color, dark: Bool) -> RGB {
        var out = RGB(0, 0, 0)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            let n = NSColor(c).usingColorSpace(.sRGB)!
            out = RGB(Double(n.redComponent), Double(n.greenComponent), Double(n.blueComponent))
        }
        return out
    }

    static func close(_ a: RGB, _ b: RGB) -> Bool { abs(a.r - b.r) < 0.002 && abs(a.g - b.g) < 0.002 && abs(a.b - b.b) < 0.002 }

    @Test func canvasInkAndPalettesShareTheThemeColours() {
        for dark in [true, false] {
            let cg = EventPainter.Ink.of(dark).bg.components!, t = InkRGB.of(dark)
            #expect(Self.close(RGB(Double(cg[0]), Double(cg[1]), Double(cg[2])), Self.rgb(Theme.sheet, dark: dark)))
            #expect(Self.close(Self.rgb(Theme.fg, dark: dark), t.fg) && Self.close(Self.rgb(Theme.window, dark: dark), t.window) && Self.close(Self.rgb(Theme.raised, dark: dark), t.raised))
        }
    }

    @Test func microLabelIsSentenceCase() {
        #expect(MicroLabel.sentence("SIDE PROJECT") == "Side project")
        #expect(MicroLabel.sentence("work") == "Work")
    }
}
