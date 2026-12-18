import Foundation
import os
import ServiceManagement

/// Manages opt-in "Open at Login" via SMAppService (off by default per App Store Guideline 2.4.5).
@MainActor
final class LoginItemService {
    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "LoginItem")

    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            return isEnabled
        } catch {
            logger.error("Login item update failed: \(error.localizedDescription, privacy: .public)")
            return isEnabled
        }
    }
}
