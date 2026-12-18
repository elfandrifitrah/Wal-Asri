import AppKit
import SwiftUI

/// Shared dark-glass styling tokens for Waqtu's on-demand SwiftUI windows (Settings, Onboarding, About),
/// matching the floating pill & expanded card 1:1.
enum WaqtuStyle {
    static let windowBackgroundNS = NSColor(srgbRed: 0.059, green: 0.086, blue: 0.149, alpha: 1.0) // #0F1626

    static let canvasTop = Color(red: 0.059, green: 0.090, blue: 0.165)     // #0F172A
    static let canvasBottom = Color(red: 0.075, green: 0.110, blue: 0.192)  // #131C31
    static let cardFill = Color(red: 0.098, green: 0.133, blue: 0.212)      // #192236
    static let cardFillSubtle = Color.white.opacity(0.06)
    static let borderStroke = Color.white.opacity(0.14)
    static let primaryText = Color(red: 0.973, green: 0.980, blue: 0.988)   // #F8FAFC
    static let secondaryText = Color(red: 0.580, green: 0.639, blue: 0.722) // #94A3B8
    static let accent = Color(red: 0.984, green: 0.573, blue: 0.235)        // #FB923C
    static let emerald = Color(red: 0.204, green: 0.827, blue: 0.600)       // #34D399

    static var canvasGradient: LinearGradient {
        LinearGradient(
            colors: [canvasTop, canvasBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @MainActor
    static func applyWindowChrome(_ window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = windowBackgroundNS
        window.isMovableByWindowBackground = true
    }
}

/// Reusable dark-glass card modifier matching ExpandedCardView.
struct DarkGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var padding: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(WaqtuStyle.cardFill.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(WaqtuStyle.borderStroke, lineWidth: 1)
            )
    }
}

extension View {
    func darkGlassCard(cornerRadius: CGFloat = 14, padding: CGFloat = 14) -> some View {
        modifier(DarkGlassCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
