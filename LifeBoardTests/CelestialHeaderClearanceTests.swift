import XCTest
@testable import LifeBoard

/// The sun and moon rest below the Eva and More buttons, never behind them.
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
                XCTAssertEqual(Set(columns).count, 1, "The sun moves down, never sideways")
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
}
