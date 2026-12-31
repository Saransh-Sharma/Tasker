import XCTest
@testable import LifeBoard

/// The sun and moon rest clear of the Eva and More buttons and stay in view.
final class CelestialHeaderClearanceTests: XCTestCase {
    private let scenes = [
        CGSize(width: 375, height: 667),
        CGSize(width: 375, height: 812),
        CGSize(width: 393, height: 852),
        CGSize(width: 430, height: 932)
    ]
    /// Bottom of the controls at the default size, at a grown header, and at
    /// the tallest accessibility header, where they take their own row.
    private let controls: [CGFloat] = [80, 126, 210, 330]
    /// Playful's idle motion at its highest point.
    private let drift: CGFloat = 4 * 0.72

    func testSunClearsHeaderControls() {
        for scene in scenes {
            for maxY in controls {
                for daypart in CelestialPhase.allCases {
                    let centre = CelestialPlacement.sunCentre(
                        sceneSize: scene, controlsMaxY: maxY, daypart: daypart, drift: drift
                    )
                    let top = centre.y - drift
                        - CelestialPlacement.discRadius(sceneWidth: scene.width, daypart: daypart)
                    XCTAssertGreaterThanOrEqual(top - maxY, 8 - 0.001, "\(daypart) \(scene) controls end at \(maxY)")
                }
            }
        }
    }

    /// Midday stands highest; dawn, dusk and night keep their lower places.
    func testTheDaypartArcSurvives() {
        for scene in scenes {
            func y(_ daypart: CelestialPhase) -> CGFloat {
                CelestialPlacement.sunCentre(sceneSize: scene, controlsMaxY: 126, daypart: daypart).y
            }
            XCTAssertLessThan(y(.midday), y(.morning))
            XCTAssertLessThan(y(.morning), y(.dawn))
            XCTAssertLessThan(y(.midday), y(.goldenHour))
            XCTAssertLessThan(y(.goldenHour), scene.height / 2, "The sun stays above the water")
        }
    }

    func testReflectionSharesTheSunsX() {
        for scene in scenes {
            for daypart in CelestialPhase.allCases {
                let columns = controls.map { maxY -> CGFloat in
                    let sun = CelestialPlacement.sunCentre(sceneSize: scene, controlsMaxY: maxY, daypart: daypart)
                    let light = CelestialPlacement.lightSource(for: sun, sceneSize: scene, translation: -6)
                    XCTAssertEqual(light.x * scene.width, sun.x, accuracy: 0.001)
                    return sun.x
                }
                XCTAssertEqual(Set(columns).count, 1, "Under the controls, only the height follows the header")
            }
        }
    }

    /// Screens without a root header keep the painted position.
    func testASceneWithoutAHeaderKeepsItsAnchor() {
        let scene = CGSize(width: 393, height: 852)
        let descriptor = AtmosphereDescriptor.descriptor(for: .midday)
        let centre = CelestialPlacement.sunCentre(sceneSize: scene, controlsMaxY: nil, daypart: .midday)
        XCTAssertEqual(centre.y, scene.height * descriptor.celestialAnchorY, accuracy: 0.001)
    }

    // MARK: Beside the controls

    private typealias Header = CelestialPlacement.HeaderSpace

    /// Measured on a 402 × 874 phone: what each header leaves free, and where
    /// the first card or lens rail below it starts.
    private let tabs: [(name: String, header: Header, firstContentY: CGFloat)] = [
        ("Home", Header(controls: CGRect(x: 286, y: 84, width: 96, height: 44), wordsMaxX: 176, minY: 62, contentMinY: 154), 163),
        ("Plan", Header(controls: CGRect(x: 286, y: 74, width: 96, height: 44), wordsMaxX: 64, minY: 62, contentMinY: 130), 130),
        ("Track", Header(controls: CGRect(x: 286, y: 84, width: 96, height: 44), wordsMaxX: 183, minY: 62, contentMinY: 154), 189),
        ("Journal", Header(controls: CGRect(x: 286, y: 74, width: 96, height: 44), wordsMaxX: 97, minY: 62, contentMinY: 130), 141)
    ]
    private let phone = CGSize(width: 402, height: 874)
    private let sway = CGSize(width: 4, height: 4 * 0.72)

    private func gap(from rest: CelestialPlacement.Rest, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - rest.centre.x, 0, rest.centre.x - rect.maxX)
        let dy = max(rect.minY - rest.centre.y, 0, rest.centre.y - rect.maxY)
        return hypot(dx, dy) - rest.radius
    }

    func testSunStaysMostlyVisibleAboveTheFirstCard() {
        for tab in tabs {
            for daypart in CelestialPhase.allCases {
                let rest = CelestialPlacement.rest(sceneSize: phone, header: tab.header, daypart: daypart, drift: sway)
                let label = "\(tab.name) \(daypart)"
                XCTAssertGreaterThanOrEqual(
                    CelestialPlacement.visibleShare(of: rest, above: tab.firstContentY), 0.75, label
                )
                XCTAssertGreaterThanOrEqual(gap(from: rest, to: tab.header.controls), 8 - 0.001, label)
                XCTAssertGreaterThanOrEqual(rest.centre.x - rest.radius - tab.header.wordsMaxX, 8 - 0.001, label)
                XCTAssertGreaterThanOrEqual(rest.centre.y - rest.radius, tab.header.minY - 0.001, label)
                XCTAssertGreaterThanOrEqual(rest.radius, CelestialPlacement.minimumRadius, label)
            }
        }
    }

    func testTheArcSurvivesBesideTheControls() {
        for tab in tabs {
            func y(_ daypart: CelestialPhase) -> CGFloat {
                CelestialPlacement.rest(sceneSize: phone, header: tab.header, daypart: daypart, drift: sway).centre.y
            }
            XCTAssertLessThan(y(.midday), y(.dawn), tab.name)
            XCTAssertLessThan(y(.dawn), y(.goldenHour), tab.name)
        }
    }

    /// Long words leave no gap: the smallest disc waits under the controls.
    func testAFullHeaderShrinksTheSunUnderTheControls() {
        var header = tabs[0].header
        header.wordsMaxX = 280
        for daypart in CelestialPhase.allCases {
            let rest = CelestialPlacement.rest(sceneSize: phone, header: header, daypart: daypart, drift: sway)
            XCTAssertEqual(rest.radius, CelestialPlacement.minimumRadius)
            XCTAssertGreaterThanOrEqual(gap(from: rest, to: header.controls) - sway.height, 8 - 0.001)
        }
    }

    /// With open sky under the controls the disc keeps its full size there.
    func testOpenSkyKeepsTheFullSun() {
        var header = tabs[0].header
        header.contentMinY = 500
        let rest = CelestialPlacement.rest(sceneSize: phone, header: header, daypart: .midday)
        XCTAssertEqual(rest.radius, CelestialPlacement.discRadius(sceneWidth: phone.width, daypart: .midday), accuracy: 0.001)
        XCTAssertGreaterThan(rest.centre.y, header.controls.maxY)
    }
}
