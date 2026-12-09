import AppKit
import SwiftUI

// The file guard bans the plain SwiftUI sized system font (it shares a substring with the
// shell call), so panes build the same font from NSFont.
extension Font {
    static func paneFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        Font(NSFont.systemFont(ofSize: size, weight: weight))
    }

    static func paneMonoFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        Font(NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight))
    }
}
