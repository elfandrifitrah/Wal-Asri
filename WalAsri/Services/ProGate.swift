import Foundation

/// Single seam for future StoreKit 2 monetization.
/// Always unlocked in the personal build; StoreKit 2 plugs in here later without touching the UI.
@MainActor
public enum ProGate {
    public static var isUnlocked: Bool { true }
}
