import SwiftUI

/// Spacing scale (4-pt grid).
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// Screen side gutter.
    static let gutter: CGFloat = 16
}

/// Corner radii and the house slant.
enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 12
    static let l: CGFloat = 20
}

enum Geometry {
    /// Horizontal offset of the slanted panel edges, in points. Panels lean forward ~12°.
    static let slant: CGFloat = 10
    /// Minimum touch target (HIG 44, we go bigger for in-car use).
    static let minTouch: CGFloat = 52
    /// Throttle track height — deliberately large and forgiving.
    static let throttleHeight: CGFloat = 76
    /// Ignition button diameter.
    static let ignition: CGFloat = 104
}
