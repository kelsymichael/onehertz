import AppKit
import Darwin
import Observation
import OneHertzCore
import SwiftUI

/// Builds into a new dated bundle. The running bundle and recording library are untouched.
///
/// Only dev builds can do this: script/build_app.sh records their checkout in
/// source-root.txt. A public build carries no local path, so it has no local updater.
@MainActor
@Observable
final class AppUpdater {
    /// True in a dev build that knows which checkout it was built from.
    let isAvailable = Bundle.main.url(forResource: "source-root", withExtension: "txt") != nil
    private(set) var isBuilding = false
    private(set) var isRestarting = false
    private(set) var hasError = false
    private(set) var readyApp: URL?
    private(set) var message: String?
    private(set) var logURL: URL?
    private var process: Process?
    /// Finishes the model's recordings and copies before the relaunch. Set by the model that owns this updater.
    @ObservationIgnored var finishWork: @MainActor () async -> Void = {}

    init() {
        if isAvailable { checkForChanges() }
    }

    private func checkForChanges() {
        guard let rootFile = Bundle.main.url(forResource: "source-root", withExtension: "txt"),
              let versionFile = Bundle.main.url(forResource: "source-version", withExtension: "txt"),
              let root = try? String(contentsOf: rootFile, encoding: .utf8),
              let built = try? String(contentsOf: versionFile, encoding: .utf8),
              let current = try? SourceVersion.fingerprint(at: URL(fileURLWithPath: root)),
              built == current else { return }
        message = "Up to date with local source."
    }

    func build() {
        guard isAvailable, !isBuilding, !isRestarting else { return }
        message = nil
        hasError = false
        logURL = nil
        readyApp = nil
        do {
            guard let resource = Bundle.main.url(forResource: "source-root", withExtension: "txt") else {
                throw UpdateError.unavailable
            }
            let root = URL(fileURLWithPath: try String(contentsOf: resource, encoding: .utf8))
            let script = root.appendingPathComponent("script/build_app.sh")
            guard FileManager.default.fileExists(atPath: script.path) else { throw UpdateError.unavailable }
            let current = try SourceVersion.fingerprint(at: root)
            if let version = Bundle.main.url(forResource: "source-version", withExtension: "txt"),
               try String(contentsOf: version, encoding: .utf8) == current {
                message = "Up to date with local source."
                return
            }
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("OneHertz-update-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
            let log = work.appendingPathComponent("build.log")
            let result = work.appendingPathComponent("result.txt")
            let descriptor = open(log.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path]
            process.currentDirectoryURL = root
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
            environment["ONEHERTZ_BUILD_RESULT"] = result.path
            process.environment = environment
            process.standardOutput = output
            process.standardError = output
            process.standardInput = FileHandle.nullDevice
            process.terminationHandler = { [weak self] finished in
                try? output.close()
                let succeeded = finished.terminationStatus == 0
                Task { @MainActor in
                    guard let self else { return }
                    self.isBuilding = false
                    self.process = nil
                    if succeeded,
                       let path = try? String(contentsOf: result, encoding: .utf8),
                       FileManager.default.fileExists(atPath: path + "/Contents/MacOS/OneHertz") {
                        self.readyApp = URL(fileURLWithPath: path)
                        self.message = "Update ready. Restart finishes recordings and playback copies first."
                    } else {
                        self.hasError = true
                        self.message = "The update could not be built. Your current app is still available. See the build log for details."
                    }
                }
            }
            logURL = log
            self.process = process
            isBuilding = true
            do { try process.run() } catch {
                try? output.close()
                self.process = nil
                isBuilding = false
                throw error
            }
        } catch {
            hasError = true
            message = error.localizedDescription
        }
    }

    func restart() {
        guard let readyApp, !isRestarting else { return }
        isRestarting = true
        message = "Finishing recordings and playback copies…"
        Task {
            await finishWork()
            do {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.createsNewApplicationInstance = true
                configuration.allowsRunningApplicationSubstitution = false
                _ = try await NSWorkspace.shared.openApplication(at: readyApp, configuration: configuration)
                NSApplication.shared.terminate(nil)
            } catch {
                isRestarting = false
                hasError = true
                message = "Could not open the new build: \(error.localizedDescription)"
            }
        }
    }

    private enum UpdateError: LocalizedError {
        case unavailable
        var errorDescription: String? {
            "Local source is unavailable. Build once using script/build_app.sh from the onehertz checkout to enable updates."
        }
    }
}

struct UpdateView: View {
    let updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if updater.isBuilding || updater.isRestarting {
                    ProgressView().controlSize(.small)
                    Text(updater.isBuilding ? "Building update…" : "Restarting…")
                } else if updater.readyApp != nil {
                    Button("Restart to Update") { updater.restart() }
                } else {
                    Button("Check for Updates…") { updater.build() }
                        .help("Build the current local source. Recordings remain in ~/Movies/onehertz.")
                }
                Spacer()
                if let log = updater.logURL {
                    Button("Build Log") { NSWorkspace.shared.open(log) }
                }
            }
            if let message = updater.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
    }
}
