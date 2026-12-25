import SwiftUI

/// Centralized design tokens from DESIGN.md so spacing, radii, and motion stay consistent across all stages.
public enum AliPlayDesign {
    public enum Spacing {
        public static let xSmall: CGFloat = 4
        public static let small: CGFloat = 8
        public static let medium: CGFloat = 12
        public static let standard: CGFloat = 16
        public static let large: CGFloat = 20
        public static let xLarge: CGFloat = 24
        public static let section: CGFloat = 32
    }

    public enum Radius {
        public static let badge: CGFloat = 8
        public static let card: CGFloat = 14
        public static let banner: CGFloat = 16
        public static let hudCapsule: CGFloat = 24
    }

    public enum TouchTarget {
        public static let minimum: CGFloat = 44
        public static let secondaryTransport: CGFloat = 48
        public static let primaryTransport: CGFloat = 56
    }

    public enum GlassSpacing {
        public static let toolbar: CGFloat = 12
        public static let transportCluster: CGFloat = 24
    }

    public static func standardAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.86)
    }
}
