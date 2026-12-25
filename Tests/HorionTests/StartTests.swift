import Testing
import AppKit
@testable import Horion

/// Which starts show the window. That it then comes, also after Horion ended with its window closed: scripts/ui/checks/start_again.py.
@MainActor
@Suite("Start")
struct StartTests {
    private func event(_ id: Int, _ data: OSType? = nil) -> NSAppleEventDescriptor {
        let e = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(id), targetDescriptor: nil,
                                       returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let data { e.setParam(NSAppleEventDescriptor(enumCode: data), forKeyword: AEKeyword(keyAEPropData)) }
        return e
    }

    @Test func aPersonsStartShowsTheWindowAndLoginDoesNot() {
        #expect(MainWindow.opens(at: nil))
        #expect(MainWindow.opens(at: event(Int(kAEOpenApplication))))
        #expect(!MainWindow.opens(at: event(Int(kAEOpenApplication), OSType(keyAELaunchedAsLogInItem))))
        #expect(!MainWindow.opens(at: event(Int(kAEGetURL))))
    }
}
