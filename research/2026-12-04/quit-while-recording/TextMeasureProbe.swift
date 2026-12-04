import AppKit
setvbuf(stdout, nil, _IONBF, 0)
let mode = CommandLine.arguments[1]
let shared = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
var last = ""
for n in 1...2_000_000 {
    let text: String
    switch mode {
    case "const", "constshared": text = "0:00"
    default: text = "\(n / 60 % 600):" + String(format: "%02d", n % 60)
    }
    let f: NSFont
    switch mode {
    case "shared", "constshared": f = shared
    case "system": f = .systemFont(ofSize: 12, weight: .medium)
    case "digit": f = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    default: f = .monospacedSystemFont(ofSize: 12, weight: .medium)
    }
    if n % 1000 == 0 || mode == "trace" { print(n, text, f.fontName, Unmanaged.passUnretained(f).toOpaque()) }
    autoreleasepool { _ = (text as NSString).size(withAttributes: [.font: f]) }
}
print("no crash", mode)
