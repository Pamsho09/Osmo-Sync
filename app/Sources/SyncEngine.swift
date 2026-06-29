import Foundation
import Combine

/// Detection + copy engine. Publishes progress and a log for the UI.
final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()

    @Published private(set) var isRunning = false
    @Published private(set) var progress: Double = 0            // 0...1
    @Published private(set) var statusText = "Waiting for camera…"
    @Published private(set) var currentFile = ""
    @Published private(set) var filesDone = 0
    @Published private(set) var filesTotal = 0
    @Published private(set) var logLines: [String] = []

    private let workQueue = DispatchQueue(label: "finance.galileo.osmosync.work", qos: .utility)
    private let cameraNames = ["pocket", "osmo", "dji"]
    private let videoExts: Set<String> = ["mp4", "mov"]
    private let photoExts: Set<String> = ["jpg", "jpeg", "dng"]
    private var running = false

    private static let logFile: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs")
        return dir.appendingPathComponent("osmo-sync.log")
    }()

    // MARK: - Public API

    /// Runs a sync in the background if a camera is connected.
    func syncIfCameraPresent(auto: Bool) {
        workQueue.async { [weak self] in self?.performSync(auto: auto) }
    }

    /// Blocking variant for command-line use (--sync-once).
    func runSyncBlocking() {
        performSync(auto: false)
    }

    /// Finds the camera's DCIM folder among the mounted volumes.
    func findCameraDCIM() -> URL? {
        let fm = FileManager.default
        let volumesRoot = URL(fileURLWithPath: "/Volumes")
        guard let names = try? fm.contentsOfDirectory(atPath: volumesRoot.path) else { return nil }
        for name in names.sorted() {
            let vol = volumesRoot.appendingPathComponent(name)
            let dcim = vol.appendingPathComponent("DCIM")
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dcim.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let nameMatch = cameraNames.contains { name.lowercased().contains($0) }
            if nameMatch || hasDJIFiles(dcim) { return dcim }
        }
        return nil
    }

    // MARK: - Core

    private func performSync(auto: Bool) {
        if running { return }
        running = true
        defer { running = false }

        guard let dcim = findCameraDCIM() else {
            if !auto {
                appendLog("No camera detected.")
                ui { self.statusText = "Camera not found" }
            }
            return
        }

        ui {
            self.isRunning = true
            self.progress = 0
            self.filesDone = 0
            self.filesTotal = 0
            self.currentFile = ""
            self.statusText = "Camera detected…"
        }
        appendLog("Camera detected: \(dcim.path)")

        let s = Settings.shared
        let destRoot = URL(fileURLWithPath: (s.destination as NSString).expandingTildeInPath)

        // Safety: if the destination is an unmounted server volume, abort without deleting.
        if destRoot.path.hasPrefix("/Volumes/") {
            let volRoot = "/Volumes/" + (destRoot.pathComponents.count > 2 ? destRoot.pathComponents[2] : "")
            if !FileManager.default.fileExists(atPath: volRoot) {
                finishWithError("Destination unavailable (server unmounted?): \(destRoot.path)")
                return
            }
        }
        do {
            try FileManager.default.createDirectory(at: destRoot, withIntermediateDirectories: true)
        } catch {
            finishWithError("Could not access destination: \(destRoot.path) — \(error.localizedDescription)")
            return
        }

        // Gather files and figure out what still needs copying.
        let media = collectMedia(dcim: dcim, includePhotos: s.includePhotos)
        if media.isEmpty {
            appendLog("No media files found in DCIM.")
            ui { self.isRunning = false; self.statusText = "No files to copy" }
            notify("Osmo Sync", "No files found on the camera.")
            return
        }

        var plan: [(src: URL, dst: URL, size: Int64)] = []
        var totalBytes: Int64 = 0
        for src in media {
            let dstDir = s.organizeByDate ? destRoot.appendingPathComponent(dateFolder(for: src)) : destRoot
            let dst = dstDir.appendingPathComponent(src.lastPathComponent)
            let size = fileSize(src)
            // Idempotency: skip if it already exists with the same size.
            if FileManager.default.fileExists(atPath: dst.path), fileSize(dst) == size {
                continue
            }
            plan.append((src, dst, size))
            totalBytes += size
        }

        let skipped = media.count - plan.count
        ui {
            self.filesTotal = plan.count
            self.statusText = plan.isEmpty ? "Everything already copied" : "Copying…"
        }
        appendLog("\(media.count) files found, \(plan.count) to copy, \(skipped) already present. Mode=\(s.deleteAfterCopy ? "move" : "copy"). Destination=\(destRoot.path)")

        if plan.isEmpty {
            ui { self.isRunning = false; self.progress = 1 }
            notify("Osmo Sync", "All content was already at the destination.")
            return
        }

        var bytesCopied: Int64 = 0
        var done = 0
        var failed = 0
        for item in plan {
            ui { self.currentFile = item.src.lastPathComponent }
            do {
                try copyFile(from: item.src, to: item.dst) { chunk in
                    bytesCopied += chunk
                    let p = totalBytes > 0 ? Double(bytesCopied) / Double(totalBytes) : 0
                    self.ui { self.progress = min(1, p) }
                }
                if s.deleteAfterCopy {
                    try? FileManager.default.removeItem(at: item.src)
                }
                done += 1
            } catch {
                failed += 1
                appendLog("ERROR copying \(item.src.lastPathComponent): \(error.localizedDescription)")
            }
            ui { self.filesDone = done }
        }

        let verb = s.deleteAfterCopy ? "moved" : "copied"
        let summary = "\(done) files \(verb)" + (failed > 0 ? ", \(failed) failed" : "")
        appendLog("Done: \(summary) → \(destRoot.path)")
        ui {
            self.isRunning = false
            self.progress = 1
            self.statusText = "Done: \(summary)"
            self.currentFile = ""
        }
        notify("Osmo Sync", "\(summary) → \(destRoot.lastPathComponent)")
    }

    // MARK: - File helpers

    private func hasDJIFiles(_ dcim: URL) -> Bool {
        let fm = FileManager.default
        guard let subs = try? fm.contentsOfDirectory(at: dcim, includingPropertiesForKeys: nil) else { return false }
        for sub in subs.prefix(40) {
            if sub.lastPathComponent.uppercased().hasPrefix("DJI_") { return true }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: sub.path, isDirectory: &isDir), isDir.boolValue,
               let files = try? fm.contentsOfDirectory(atPath: sub.path) {
                if files.contains(where: { $0.uppercased().hasPrefix("DJI_") }) { return true }
            }
        }
        return false
    }

    private func collectMedia(dcim: URL, includePhotos: Bool) -> [URL] {
        var exts = videoExts
        if includePhotos { exts.formUnion(photoExts) }
        var result: [URL] = []
        let fm = FileManager.default
        guard let en = fm.enumerator(at: dcim, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        for case let url as URL in en {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }                      // ignore ._ and hidden files
            if exts.contains(url.pathExtension.lowercased()) {
                result.append(url)
            }
        }
        return result.sorted { $0.path < $1.path }
    }

    /// Copies to a temporary ".part" file and renames it on success, so an
    /// interrupted copy never leaves a partial file under the final name.
    private func copyFile(from src: URL, to dst: URL, onChunk: @escaping (Int64) -> Void) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = dst.deletingLastPathComponent()
            .appendingPathComponent("." + dst.lastPathComponent + ".part")
        if fm.fileExists(atPath: tmp.path) { try fm.removeItem(at: tmp) }
        guard fm.createFile(atPath: tmp.path, contents: nil) else {
            throw NSError(domain: "OsmoSync", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create \(tmp.path)"])
        }
        let input = try FileHandle(forReadingFrom: src)
        let output = try FileHandle(forWritingTo: tmp)
        let chunkSize = 8 * 1024 * 1024
        do {
            while let data = try input.read(upToCount: chunkSize), !data.isEmpty {
                try output.write(contentsOf: data)
                onChunk(Int64(data.count))
            }
            try input.close(); try output.close()
        } catch {
            try? input.close(); try? output.close()
            try? fm.removeItem(at: tmp)
            throw error
        }
        // Preserve modification date.
        if let attrs = try? fm.attributesOfItem(atPath: src.path),
           let date = attrs[.modificationDate] as? Date {
            try? fm.setAttributes([.modificationDate: date], ofItemAtPath: tmp.path)
        }
        if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
        try fm.moveItem(at: tmp, to: dst)
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? nil ?? 0
    }

    private func dateFolder(for url: URL) -> String {
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil ?? Date()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    // MARK: - Logging / notifications

    private func finishWithError(_ msg: String) {
        appendLog(msg)
        ui { self.isRunning = false; self.statusText = "Error: destination unavailable" }
        notify("Osmo Sync", msg)
    }

    private func appendLog(_ s: String) {
        let line = "\(Self.timestamp())  \(s)"
        print(line)
        ui {
            self.logLines.append(line)
            if self.logLines.count > 1000 { self.logLines.removeFirst(self.logLines.count - 1000) }
        }
        if let data = (line + "\n").data(using: .utf8) {
            let fm = FileManager.default
            try? fm.createDirectory(at: Self.logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let fh = try? FileHandle(forWritingTo: Self.logFile) {
                fh.seekToEndOfFile(); fh.write(data); try? fh.close()
            } else {
                try? data.write(to: Self.logFile)
            }
        }
    }

    private func notify(_ title: String, _ message: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let safeT = title.replacingOccurrences(of: "\"", with: "'")
        let safeM = message.replacingOccurrences(of: "\"", with: "'")
        p.arguments = ["-e", "display notification \"\(safeM)\" with title \"\(safeT)\""]
        try? p.run()
    }

    private func ui(_ block: @escaping () -> Void) {
        DispatchQueue.main.async(execute: block)
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }
}
