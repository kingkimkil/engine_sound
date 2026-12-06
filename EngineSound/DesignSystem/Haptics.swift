import SwiftUI

/// Haptic tokens, used with `.sensoryFeedback(_:trigger:)` (iOS 17).
enum Haptics {
    /// Engine start: a hard, full-weight thump.
    static let ignitionOn = SensoryFeedback.impact(weight: .heavy, intensity: 1.0)
    /// Engine stop: softer.
    static let ignitionOff = SensoryFeedback.impact(weight: .medium, intensity: 0.7)
    /// Rev/Drive mode change.
    static let modeChange = SensoryFeedback.selection
    /// Throttle crosses a 25% detent.
    static let detent = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.45)
    /// RPM hits the limiter.
    static let limiter = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.9)
    /// Safety notice confirmed.
    static let confirm = SensoryFeedback.success
}
