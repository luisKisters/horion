import Testing
import AppKit
@testable import Horion

/// Keys pressed while a field is on its way to the keyboard wait for it (HORION-74).
@Suite("Keys wait for their field")
struct KeyWaitTests {
    @Test func onlyAnotherFieldEndsTheWait() {
        let old = NSObject(), new = NSObject()
        let fromNothing = KeyWait(from: nil, until: 10), fromSearch = KeyWait(from: ObjectIdentifier(old), until: 10)
        #expect(!fromNothing.arrived(nil) && fromNothing.arrived(ObjectIdentifier(new)))
        #expect(!fromSearch.arrived(ObjectIdentifier(old)), "the field that had the keyboard must not get the keys")
        #expect(fromSearch.arrived(ObjectIdentifier(new)))
        #expect(!fromNothing.isOver(at: 9.9) && fromNothing.isOver(at: 10))
    }

    @Test func theCommandMenuWaitsForItsOwnField() {
        let title = NSObject(), menu = NSObject()
        var w = KeyWait(from: nil, until: 10, named: true)
        #expect(!w.arrived(ObjectIdentifier(title)), "a field of the open event must not get the command")
        w.to = ObjectIdentifier(menu)
        #expect(!w.arrived(ObjectIdentifier(title)) && w.arrived(ObjectIdentifier(menu)))
    }
}
