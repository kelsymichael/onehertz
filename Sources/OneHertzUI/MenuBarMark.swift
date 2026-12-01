import SwiftUI

/// A square-wave h: one raised beat inside a capture frame, drawn at menu-bar size.
private struct HertzMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        path.move(to: point(0.08, 0.78))
        path.addLine(to: point(0.28, 0.78))
        path.addLine(to: point(0.28, 0.15))
        path.addLine(to: point(0.28, 0.43))
        path.addLine(to: point(0.7, 0.43))
        path.addLine(to: point(0.7, 0.78))
        path.addLine(to: point(0.92, 0.78))
        return path
    }
}

package struct MenuBarMark: View {
    let model: RecorderModel

    package init(model: RecorderModel) {
        self.model = model
    }

    private var status: (symbol: String, label: String) {
        switch model.phase {
        case .recording: return ("circle.fill", "Recording")
        case .starting: return ("ellipsis", "Starting")
        case .stopping: return ("square.fill", "Saving")
        case .idle: break
        }
        if model.updater.isRestarting { return ("arrow.clockwise", "Restarting") }
        if model.notice != nil || model.updater.hasError { return ("exclamationmark", "Needs attention") }
        if model.updater.isBuilding { return ("arrow.down", "Building update") }
        if model.updater.readyApp != nil { return ("arrow.up", "Update ready") }
        if model.releaseUpdater.availableVersion != nil { return ("arrow.up", "Update available") }
        if model.hasWorkInFlight { return ("arrow.right", "Making playback copy") }
        return ("circle", "Ready")
    }

    package var body: some View {
        HStack(spacing: 3) {
            HertzMark()
                .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                .frame(width: 17, height: 17)
            Image(systemName: status.symbol)
                .font(.caption2.bold())
                .frame(width: 9)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OneHertz, \(status.label)")
        .help("OneHertz — \(status.label)")
    }
}
