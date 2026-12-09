import SwiftUI

/// How a category's spending is labelled and coloured in the spending chart and list.
extension CategorySpend {
    static let uncategorizedHex = "#8E8E93"

    var color: Color { Color(hex: category?.colorHex ?? Self.uncategorizedHex) }
    var name: String { category?.name ?? "Uncategorized" }
}
