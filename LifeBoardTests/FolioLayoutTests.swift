import XCTest
import SwiftUI
@testable import LifeBoard

@MainActor
final class FolioLayoutTests: XCTestCase {
    func testHomeUsesEachWindowWidthAndNeverSqueezesNowOrSignals() {
        let layout = FolioHomeLayout(
            regular: true, editing: false, voiceOver: false, typeSize: .large,
            hasSignals: true, signalsFirst: false
        )
        let narrow = layout.columns(for: 723)
        XCTAssertFalse(narrow.isSplit)
        XCTAssertEqual(narrow.activityWidth, 723)
        let portrait = layout.columns(for: 724)
        XCTAssertEqual(portrait.activityWidth, 380)
        XCTAssertEqual(portrait.signalsWidth, 320)
        XCTAssertEqual(portrait.signalsX, 404)
        let desktop = layout.columns(for: 1500)
        XCTAssertEqual(desktop.width, 1080)
        XCTAssertEqual(desktop.activityX, 0)
        XCTAssertEqual(desktop.signalsX + desktop.signalsWidth, 1080)
        XCTAssertEqual(desktop.signalsX - desktop.activityWidth, 24)
        XCTAssertGreaterThan(desktop.activityWidth, desktop.signalsWidth)
        XCTAssertEqual(layout.columns(for: 723), narrow)
    }

    func testWideHomeFollowsSavedOrderWithoutChangingTheSharedGrid() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pins = FolioPins(defaults: defaults, isolated: true)
        let original = pins.visible("shared")
        let sharedOrder = pins.stackFirst("shared")
        pins.toggleStack("H01")
        func columns(_ context: String) -> FolioHomeLayout.Columns {
            FolioHomeLayout(
                regular: true, editing: false, voiceOver: false, typeSize: .large,
                hasSignals: true, signalsFirst: !pins.stackFirst(context)
            ).columns(for: 960)
        }
        let shared = columns("shared")
        let morning = columns("H01")
        XCTAssertEqual(shared.activityX == 0, sharedOrder)
        XCTAssertEqual(morning.signalsX == 0, sharedOrder)
        XCTAssertEqual(morning.activityWidth, shared.activityWidth)
        XCTAssertEqual(morning.signalsWidth, shared.signalsWidth)
        XCTAssertEqual(pins.visible("shared"), original)
        XCTAssertEqual(pins.stackFirst("shared"), sharedOrder)
    }

    func testHomeFallsBackToReadingOrderDuringEditsAndAccessibility() {
        func isSplit(
            regular: Bool = true, editing: Bool = false, voiceOver: Bool = false,
            type: DynamicTypeSize = .large, hasSignals: Bool = true
        ) -> Bool {
            FolioHomeLayout(
                regular: regular, editing: editing, voiceOver: voiceOver, typeSize: type,
                hasSignals: hasSignals, signalsFirst: true
            ).columns(for: 1000).isSplit
        }
        XCTAssertTrue(isSplit())
        XCTAssertFalse(isSplit(regular: false))
        XCTAssertFalse(isSplit(editing: true))
        XCTAssertFalse(isSplit(voiceOver: true))
        XCTAssertFalse(isSplit(type: .xLarge))
        XCTAssertFalse(isSplit(type: .accessibility3))
        XCTAssertFalse(isSplit(hasSignals: false))
    }

    func testFirstVisitExplicitWaterPinPersistsAndUndoRestoresQuietHome() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pins = FolioPins(defaults: defaults, isolated: true)
        let shared = pins.visible("shared")
        let water = try XCTUnwrap(shared.first { $0.id == "water" })
        let original = pins.visible("H10")
        XCTAssertEqual(original.map(\.id), ["sidekick"])

        // Pin with the inherited values unchanged, so visibility is the only preference.
        pins.update(water, in: "H10")
        XCTAssertEqual(pins.visible("H10"), original + [water])
        XCTAssertEqual(pins.visible("shared"), shared)
        XCTAssertEqual(FolioPins(defaults: defaults, isolated: true).visible("H10"), original + [water])

        pins.restore()
        XCTAssertEqual(pins.visible("H10"), original)
        let restored = FolioPins(defaults: defaults, isolated: true)
        XCTAssertEqual(restored.visible("H10"), original)
        XCTAssertEqual(restored.visible("shared"), shared)
    }

    func testAccountRefreshSeparatesLayoutsAndClearsUndo() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("A", forKey: "testAccount")
        let pins = FolioPins(defaults: defaults, isolated: true, accountProvider: {
            UserDefaults(suiteName: suite)?.string(forKey: "testAccount")
        })
        let original = pins.visible("shared")
        pins.resize("water", to: "wide", in: "shared")
        pins.pin("energy", size: "wide", form: "bars", days: 14)
        let first = pins.visible("shared")
        XCTAssertNotNil(pins.receipt)
        XCTAssertFalse(pins.refreshAccount())

        defaults.set("B", forKey: "testAccount")
        XCTAssertTrue(pins.refreshAccount())
        XCTAssertNil(pins.receipt)
        XCTAssertEqual(pins.visible("shared"), original)
        pins.restore()
        XCTAssertEqual(pins.visible("shared"), original)
        pins.unpin("sleep")

        defaults.set("A", forKey: "testAccount")
        XCTAssertTrue(pins.refreshAccount())
        XCTAssertEqual(pins.visible("shared"), first)
        pins.restore()
        XCTAssertEqual(pins.visible("shared"), first)
        defaults.set("B", forKey: "testAccount")
        XCTAssertTrue(pins.refreshAccount())
        XCTAssertEqual(pins.visible("shared"), original.filter { $0.id != "sleep" })
    }

    func testMutationBeforeAccountNotificationIsDiscardedForBothAccounts() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("A", forKey: "testAccount")
        let pins = FolioPins(defaults: defaults, isolated: true, accountProvider: {
            UserDefaults(suiteName: suite)?.string(forKey: "testAccount")
        })
        let original = pins.visible("shared")
        pins.unpin("focus")
        defaults.set("B", forKey: "testAccount")
        pins.unpin("water")
        XCTAssertFalse(pins.refreshAccount())
        XCTAssertEqual(pins.visible("shared"), original)
        XCTAssertNil(pins.receipt)
        defaults.set("A", forKey: "testAccount")
        XCTAssertTrue(pins.refreshAccount())
        XCTAssertEqual(pins.visible("shared"), original.filter { $0.id != "focus" })
        defaults.set("B", forKey: "testAccount")
        XCTAssertTrue(pins.refreshAccount())
        XCTAssertEqual(pins.visible("shared"), original)
    }

    func testFirstVisitStaysQuietUntilSomeoneChoosesSignals() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pins = FolioPins(defaults: defaults, isolated: true)
        XCTAssertEqual(pins.visible("H10").map(\.id), ["sidekick"])
        pins.pin("energy", size: "wide", form: "bars", days: 7)
        XCTAssertTrue(pins.visible("H10").contains { $0.id == "energy" })
        pins.restore()
        XCTAssertEqual(pins.visible("H10").map(\.id), ["sidekick"])
        let hello = try XCTUnwrap(FolioCatalog.presets.first { $0.id == "hello" })
        pins.apply(hello, to: "H10")
        XCTAssertEqual(pins.visible("H10").map(\.id), ["sidekick"])
    }

    func testEveryLayoutFitsAndKeepsItsOrderAtEveryWidth() {
        XCTAssertEqual(FolioCatalog.presets.count,12)
        XCTAssertEqual(Set(FolioCatalog.presets.map(\.id)).count,12)
        for preset in FolioCatalog.presets {
            for n in 1...6 {
                let cells = FolioPlacement.pack(preset.tiles,columns:n)
                XCTAssertEqual(cells.map(\.tile.id),preset.tiles.map(\.id))
                var claimed = Set<Int>()
                for seat in cells {
                    XCTAssertLessThanOrEqual(seat.x+seat.w,n)
                    for y in seat.y..<(seat.y+seat.h) {
                        for x in seat.x..<(seat.x+seat.w) { XCTAssertTrue(claimed.insert(y*n+x).inserted) }
                    }
                }
            }
        }
    }

    func testLocalGeometryInheritsAndResetRelinksWithoutLosingSharedPins() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { defaults.removePersistentDomain(forName:suite) }
        let pins = FolioPins(defaults:defaults,isolated:true)
        pins.resize("focus",to:"large",in:"H09")
        pins.resize("focus",to:"wide",in:"shared")
        pins.pin("energy",size:"wide",form:"bars",days:14)
        XCTAssertEqual(pins.visible("H05").first { $0.id == "focus" }?.size,"wide")
        XCTAssertEqual(pins.visible("H09").first { $0.id == "focus" }?.size,"large")
        XCTAssertEqual(pins.visible("H09").first { $0.id == "energy" }?.days,14)
        pins.remove("energy",in:"H09")
        XCTAssertTrue(pins.contains("energy"))
        XCTAssertFalse(pins.visible("H09").contains { $0.id == "energy" })
        pins.restore()
        XCTAssertTrue(pins.visible("H09").contains { $0.id == "energy" })
        pins.reset("H09",geometryOnly:false)
        XCTAssertEqual(pins.visible("H09"),pins.visible("shared"))
        let restored = FolioPins(defaults:defaults,isolated:true)
        XCTAssertEqual(restored.visible("H09"),pins.visible("H09"))
    }

    func testUndoInstallPreservesPriorCustomTrackerAndGeometry() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { defaults.removePersistentDomain(forName:suite) }
        let pins = FolioPins(defaults:defaults,isolated:true)
        let id = "tracker."+UUID().uuidString
        pins.pin(id,size:"tile",form:"line",days:14)
        pins.move(id,to:0,in:"shared")
        let original = pins.visible("shared")
        XCTAssertEqual(original.first?.id,id)
        for preset in FolioCatalog.presets {
            pins.apply(preset,to:"shared")
            XCTAssertTrue(pins.contains(id))
            pins.restore()
            XCTAssertEqual(pins.visible("shared"),original)
        }
    }
}
