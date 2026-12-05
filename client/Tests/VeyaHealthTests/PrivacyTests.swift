import Foundation
import LocalAuthentication
import Testing
@testable import VeyaHealth

/// The app lock on an iPhone with no passcode: only a missing passcode means the lock can't work; anything else
/// keeps it on and tries the check.
@MainActor
struct PrivacyTests {
    @Test func readyWhenTheCheckCanRun() {
        #expect(AppLock.availability(canEvaluate: true, error: nil) == .ready)
    }

    @Test func noPasscodeMeansTheLockCantWork() {
        let error = NSError(domain: LAErrorDomain, code: LAError.Code.passcodeNotSet.rawValue)
        #expect(AppLock.availability(canEvaluate: false, error: error) == .noPasscode)
    }

    @Test func otherFailuresKeepTheLock() {
        let lockedOut = NSError(domain: LAErrorDomain, code: LAError.Code.biometryLockout.rawValue)
        #expect(AppLock.availability(canEvaluate: false, error: lockedOut) == .unavailable)
        let elsewhere = NSError(domain: NSCocoaErrorDomain, code: LAError.Code.passcodeNotSet.rawValue)
        #expect(AppLock.availability(canEvaluate: false, error: elsewhere) == .unavailable)
        #expect(AppLock.availability(canEvaluate: false, error: nil) == .unavailable)
    }
}
