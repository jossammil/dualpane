import Foundation

enum SplitFraction {
    static let absoluteMinimum = 0.15
    static let absoluteMaximum = 0.85

    static func clamped(
        _ value: Double,
        availableLength: CGFloat? = nil,
        minimumPaneLength: CGFloat = 120
    ) -> Double {
        guard let availableLength, availableLength > 0 else {
            return min(max(value, absoluteMinimum), absoluteMaximum)
        }

        let dynamicMinimum = min(0.5, max(absoluteMinimum, minimumPaneLength / availableLength))
        return min(max(value, dynamicMinimum), 1 - dynamicMinimum)
    }
}
