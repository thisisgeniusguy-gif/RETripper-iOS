// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// Scales the riding screen from the smallest iPhone to the largest. Designed at 390 points wide.
struct Metrics: Equatable {
    let scale: CGFloat
    /// Short screens, such as the iPhone SE.
    let compact: Bool

    init(_ size: CGSize = CGSize(width: 390, height: 760)) {
        let short = min(size.width, size.height), long = max(size.width, size.height)
        scale = min(max(short / 390, 0.82), 1.12)
        compact = long < 700
    }

    func f(_ value: CGFloat) -> CGFloat { (value * scale).rounded() }

    /// Never below Apple's 44-point minimum for a touch target.
    var button: CGFloat { max(44, f(compact ? 52 : 60)) }
}
