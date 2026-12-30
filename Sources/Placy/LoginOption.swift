import Observation
import ServiceManagement

@MainActor
protocol LoginItem: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

/// Open at Login. People can also change it in System Settings, so macOS keeps the only copy.
@MainActor
@Observable
final class LoginOption {
    private(set) var isOn = false
    private(set) var needsApproval = false
    private(set) var problem: String?
    @ObservationIgnored private let item: any LoginItem

    init(item: any LoginItem = SMAppService.mainApp) {
        self.item = item
    }

    func refresh() {
        let status = item.status
        needsApproval = status == .requiresApproval
        isOn = status == .enabled || needsApproval
    }

    func turn(on: Bool) {
        problem = nil
        do {
            if on { try item.register() } else { try item.unregister() }
        } catch {
            // Registering can also fail just because macOS wants approval first.
            if !on || item.status != .requiresApproval { problem = error.localizedDescription }
        }
        refresh()
    }
}
