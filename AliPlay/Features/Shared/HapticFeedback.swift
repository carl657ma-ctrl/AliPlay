import UIKit

/// Subtle native haptics for discrete player controls per DESIGN.md §6.
/// Never triggered during continuous scrubbing or vertical drags.
@MainActor
public enum HapticFeedback {
    public static func light() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    public static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}
