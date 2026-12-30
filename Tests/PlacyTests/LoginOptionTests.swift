import ServiceManagement
import Testing

@testable import Placy

@MainActor
private final class TestLoginItem: LoginItem {
    var status: SMAppService.Status = .notRegistered
    var needsApproval = false
    var fails = false

    func register() throws {
        status = needsApproval ? .requiresApproval : .enabled
        if fails || needsApproval { throw CocoaError(.featureUnsupported) }
    }

    func unregister() throws {
        if fails { throw CocoaError(.featureUnsupported) }
        status = .notRegistered
    }
}

@MainActor
struct LoginOptionTests {
    private let item = TestLoginItem()
    private let login: LoginOption

    init() { login = LoginOption(item: item) }

    @Test func followsChangesInPlacyAndSystemSettings() {
        login.refresh()
        #expect(!login.isOn)
        login.turn(on: true)
        #expect(login.isOn && item.status == .enabled)
        login.turn(on: false)
        #expect(!login.isOn && item.status == .notRegistered)
        item.status = .enabled
        login.refresh()
        #expect(login.isOn && !login.needsApproval)
    }

    @Test func pendingLoginAsksForApprovalAndCanBeCancelled() {
        item.needsApproval = true
        login.turn(on: true)
        // macOS reports this as an error, but there's nothing wrong.
        #expect(login.isOn && login.needsApproval && login.problem == nil)
        item.status = .enabled
        login.refresh()
        #expect(login.isOn && !login.needsApproval)
        item.status = .requiresApproval
        login.turn(on: false)
        #expect(!login.isOn && !login.needsApproval)
    }

    @Test func failuresAreShownUntilTheNextTry() {
        item.status = .enabled
        item.fails = true
        login.turn(on: false)
        #expect(login.isOn && login.problem != nil)
        item.fails = false
        login.turn(on: false)
        #expect(!login.isOn && login.problem == nil)
    }
}
