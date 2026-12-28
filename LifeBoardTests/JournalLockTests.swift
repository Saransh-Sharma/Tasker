import XCTest
@testable import LifeBoard

@MainActor
final class JournalLockTests: XCTestCase {
    private struct Authenticator: JournalLockAuthenticating {
        var canAuthenticate = true
        var succeeds = false
        func authenticate(reason: String) async throws {
            if succeeds == false { throw CocoaError(.userCancelled) }
        }
    }

    /// The settings can turn the lock off, so they were a way around it.
    func testLockedJournalDoesNotOpenItsSettings() async throws {
        let defaults = try lockedDefaults()
        let refused = JournalPrivacyController(defaults: defaults, authenticator: Authenticator())
        let opens = await refused.canOpenSettings()
        XCTAssertFalse(opens)
        await refused.setLock(false)
        XCTAssertTrue(JournalPrivacyPolicyPersistence.load(from: defaults).requiresAuthentication)

        let allowed = JournalPrivacyController(defaults: defaults, authenticator: Authenticator(succeeds: true))
        await allowed.setLock(false)
        XCTAssertFalse(JournalPrivacyPolicyPersistence.load(from: defaults).requiresAuthentication)
    }

    /// No passcode on the device means no lock can ever open. The settings are
    /// then the only way back to one's own words.
    func testDeviceWithoutAPasscodeCanStillReachTheSettings() async throws {
        let controller = JournalPrivacyController(defaults: try lockedDefaults(), authenticator: Authenticator(canAuthenticate: false))
        let opens = await controller.canOpenSettings()
        XCTAssertTrue(opens)
    }

    /// The tab and a pushed journal each have a controller. Turning the lock
    /// on in one must hold in the other, and survive a setting changed there.
    func testLockTurnedOnElsewhereHoldsHere() throws {
        let defaults = try testDefaults()
        let tab = JournalPrivacyController(defaults: defaults, authenticator: Authenticator())
        let pushed = JournalPrivacyController(defaults: defaults, authenticator: Authenticator())
        XCTAssertEqual(tab.state, .unlocked)

        pushed.updateAuthenticationRequirement(true)
        tab.change { $0.shieldsAppSwitcher = false }
        XCTAssertTrue(JournalPrivacyPolicyPersistence.load(from: defaults).requiresAuthentication, "A stale copy must not turn the lock off")

        tab.refresh(isUnlocked: false)
        XCTAssertEqual(tab.state, .locked)
        XCTAssertFalse(tab.policy.sharesWithEva)
    }

    private func lockedDefaults() throws -> UserDefaults {
        let defaults = try testDefaults()
        try JournalPrivacyPolicyPersistence.save(.init(requiresAuthentication: true), to: defaults)
        return defaults
    }

    private func testDefaults() throws -> UserDefaults {
        let suite = "JournalLockTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }
}
