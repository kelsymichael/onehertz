import AppKit
import ApplicationServices
import CoreGraphics
import IOKit.ps

let app = NSWorkspace.shared.frontmostApplication
print("frontmost:", app?.localizedName ?? "?", app?.bundleIdentifier ?? "?")
let wins = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
let normal = wins.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
print("on-screen layer-0 windows:", normal.count, "| with titles:", normal.filter { ($0[kCGWindowName as String] as? String)?.isEmpty == false }.count)
var seen = Set<String>()
for w in normal { if let o = w[kCGWindowOwnerName as String] as? String, seen.insert(o).inserted { print("  app:", o) } }
print("accessibility trusted:", AXIsProcessTrusted())
print("idle seconds:", CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!))
for (n, t) in [("keyDown", CGEventType.keyDown), ("leftMouseDown", .leftMouseDown), ("scrollWheel", .scrollWheel), ("mouseMoved", .mouseMoved)] {
    print("counter \(n):", CGEventSource.counterForEventType(.combinedSessionState, eventType: t))
}
print("thermal:", ProcessInfo.processInfo.thermalState.rawValue, "lowPower:", ProcessInfo.processInfo.isLowPowerModeEnabled)
for s in NSScreen.screens { print("screen:", s.localizedName, s.frame.size, "scale", s.backingScaleFactor, "maxFPS", s.maximumFramesPerSecond, "colorspace:", s.colorSpace?.localizedName ?? "?") }
if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
    for ps in list { if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] { print("power:", d[kIOPSPowerSourceStateKey] ?? "?", d[kIOPSCurrentCapacityKey] ?? "?", "%") } }
}
