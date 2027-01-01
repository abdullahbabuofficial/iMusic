import CoreGraphics

/// Columns for album grids, from the width available and never from the device.
enum LibraryGrid {
    /// - Parameter hasFold: on an open iPhone Duo an even count keeps every cover off the fold.
    static func columns(width: CGFloat, hasFold: Bool = false, isLargeText: Bool = false) -> Int {
        guard !isLargeText else { return 1 }
        let fit = max(2, Int(width / 170))
        return hasFold && !fit.isMultiple(of: 2) ? fit - 1 : fit
    }
}
