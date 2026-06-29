import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var engine = SyncEngine.shared
    @ObservedObject var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "camera.fill")
                Text("Osmo Sync").font(.title2).bold()
                Spacer()
            }

            GroupBox(label: Label("Destination", systemImage: "externaldrive.connected.to.line.below")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Destination folder or server", text: $settings.destination)
                            .textFieldStyle(.roundedBorder)
                        Button("Choose…") { pickFolder() }
                    }
                    Text("Can be a local folder or a mounted server volume (e.g. /Volumes/public/...).")
                        .font(.caption).foregroundColor(.secondary)
                    Toggle("Delete from camera after copying", isOn: $settings.deleteAfterCopy)
                    Toggle("Include photos (.jpg/.dng)", isOn: $settings.includePhotos)
                    Toggle("Organize into date folders (YYYY-MM-DD)", isOn: $settings.organizeByDate)
                }
                .padding(6)
            }

            GroupBox(label: Label("Status", systemImage: "arrow.triangle.2.circlepath")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(engine.statusText).font(.callout)
                    ProgressView(value: engine.progress)
                    if engine.filesTotal > 0 {
                        Text("\(engine.filesDone)/\(engine.filesTotal)  ·  \(engine.currentFile)")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    HStack {
                        Button(engine.isRunning ? "Syncing…" : "Sync now") {
                            engine.syncIfCameraPresent(auto: false)
                        }
                        .disabled(engine.isRunning)
                        Spacer()
                    }
                }
                .padding(6)
            }

            GroupBox(label: Label("Log", systemImage: "text.alignleft")) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(engine.logLines.enumerated()), id: \.offset) { idx, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(idx)
                            }
                        }
                    }
                    .frame(height: 150)
                    .onChange(of: engine.logLines.count) { _ in
                        if let last = engine.logLines.indices.last { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 480)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose destination"
        panel.message = "Choose a local folder or a mounted server volume"
        if panel.runModal() == .OK, let url = panel.url {
            settings.destination = url.path
        }
    }
}
