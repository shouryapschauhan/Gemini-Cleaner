import SwiftUI
import AppKit

struct PhotoEdit {
    let box: Box
    let width, height: Int
    let strength: Double
    let fill: Bool

    func selection(in clip: Clip) throws -> Box {
        guard width == clip.width, height == clip.height else {
            throw Issue("Dimensions changed. Reopen the photo to check the selection.")
        }
        return box
    }
}

struct BatchItem: Identifiable {
    let url: URL
    var id: URL { url }
    var edit: PhotoEdit?
    var destination: URL?
    var problem: String?
    var ready = false

    var status: String {
        if destination != nil { return "Saved" }
        if problem != nil { return "Needs review" }
        if ready { return edit?.fill == true ? "Ready · Fill" : "Ready" }
        return "Auto detect"
    }
}

enum BatchWriter {
    // Release each source and its encoded copy before exporting the next file.
    static func write(_ item: BatchItem, to folder: URL, job: Render) throws -> URL {
        let c = try Clip(item.url)
        guard let photo = c.photo else { throw Issue("Choose a still image.") }
        let area = try item.edit?.selection(in: c) ?? c.start
        let d = try analyze(c, 0, area, item.edit?.strength ?? 1, item.edit?.fill ?? false)
        guard !d.output.isEmpty else { throw Issue("No star detected. Adjust the square and retry.") }
        guard !job.cancelled else { throw Issue("Cancelled") }
        let png = try photo.export(d)
        let base = item.url.deletingPathExtension().lastPathComponent
        var number = 1
        while !job.cancelled {
            let suffix = number == 1 ? "" : "-\(number)"
            let target = folder.appendingPathComponent("\(base)-Clean\(suffix).png")
            do {
                try png.write(to: target, options: .withoutOverwriting)
                return target
            } catch {
                guard FileManager.default.fileExists(atPath: target.path) else { throw error }
                number += 1
            }
        }
        throw Issue("Cancelled")
    }

    static func run(_ items: [BatchItem], folder: URL, job: Render,
                    started: (Int) -> Void, finished: (Int, URL?, String?) -> Void) {
        for (i, item) in items.enumerated() where item.destination == nil {
            if job.cancelled { break }
            started(i)
            autoreleasepool {
                do {
                    let target = try write(item, to: folder, job: job)
                    finished(i, target, nil)
                } catch {
                    if !job.cancelled { finished(i, nil, error.localizedDescription) }
                }
            }
        }
    }
}

extension Studio {
    var inBatch: Bool { !items.isEmpty }
    var remaining: Int { items.filter { $0.destination == nil }.count }
    var reviewCount: Int { items.filter { $0.problem != nil }.count }

    func openFiles(_ files: [URL]) {
        guard !busy, !files.isEmpty else { return }
        var seen = Set<URL>()
        let urls = files.map { $0.standardizedFileURL }.filter { seen.insert($0).inserted }
        guard urls.allSatisfy({ $0.isFileURL }),
              urls.count == 1 || urls.allSatisfy(Photo.accepts) else {
            notice = "Choose several still images or one video at a time."
            return
        }
        if urls.count == 1 { open(urls[0]); return }
        scanToken += 1
        items = urls.map { BatchItem(url: $0) }
        selected = 0
        clip = nil
        picture = nil
        detail = nil
        issue = ""
        batchMessage = ""
        saved = nil
        loadPhoto(0, findFirst: true)
    }

    func loadPhoto(_ index: Int, findFirst: Bool = false) {
        guard !busy, items.indices.contains(index) else { return }
        loading = true
        ticket += 1
        shot += 1
        let inputs = items
        queue.async {
            for i in index..<(findFirst ? inputs.count : index + 1) {
                do {
                    let c = try Clip(inputs[i].url)
                    let bytes = try frame(c, 0)
                    let edit = inputs[i].edit
                    let area = try edit?.selection(in: c) ?? c.start
                    DispatchQueue.main.async {
                        self.selected = i
                        self.loading = false
                        self.clip = c
                        self.picture = NSImage(data: bytes)
                        self.time = 0
                        self.origin = nil
                        self.fill = edit?.fill ?? false
                        self.strength = edit?.strength ?? 1
                        self.box = area
                        self.update(editing: false)
                        if findFirst { self.scanPending() }
                    }
                    return
                } catch {
                    let message = error.localizedDescription
                    DispatchQueue.main.async {
                        self.items[i].problem = message
                        if !findFirst { self.notice = message }
                    }
                }
            }
            DispatchQueue.main.async {
                self.loading = false
                if findFirst {
                    self.items = []
                    self.issue = "None of these images could be opened. Check the file formats and sizes."
                }
            }
        }
    }

    // Schedule only one scan at a time so previews and exports can take priority.
    func scanPending(from start: Int = 0) {
        guard inBatch, render == nil else { return }
        var index = start
        while index < items.count {
            let item = items[index]
            if index != selected && !item.ready && item.edit == nil && item.destination == nil && item.problem == nil { break }
            index += 1
        }
        guard index < items.count else { return }
        let i = index, token = scanToken, url = items[index].url
        queue.async {
            let message: String? = autoreleasepool {
                do {
                    let clip = try Clip(url)
                    let detail = try analyze(clip, 0, clip.start, 1, false)
                    return detail.output.isEmpty ? "No star detected" : nil
                } catch { return error.localizedDescription }
            }
            DispatchQueue.main.async {
                guard self.scanToken == token, self.items.indices.contains(i) else { return }
                if self.items[i].edit == nil && self.items[i].destination == nil {
                    self.items[i].ready = message == nil
                    self.items[i].problem = message
                }
                self.scanPending(from: i + 1)
            }
        }
    }

    func recordEdit() {
        guard let c = clip, items.indices.contains(selected) else { return }
        items[selected].edit = PhotoEdit(box: box, width: c.width, height: c.height,
                                         strength: strength, fill: fill)
        items[selected].destination = nil
        items[selected].ready = false
        items[selected].problem = nil
        batchMessage = ""
    }

    func chooseFolder() {
        guard inBatch, !busy, remaining > 0, let window = host, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "Save cleaned images"
        panel.prompt = "Save here"
        panel.message = "Save full-size PNG copies here. Unmatched photos stay in the list for review."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let folder = panel.url else { return }
            self?.exportBatch(to: folder)
        }
    }

    func exportBatch(to folder: URL) {
        guard inBatch, !busy, remaining > 0 else { return }
        scanToken += 1
        let job = Render()
        let inputs = items
        let total = remaining
        render = job
        progress = 0
        batchMessage = ""
        queue.async {
            var count = 0
            BatchWriter.run(inputs, folder: folder, job: job, started: { i in
                let ordinal = count + 1
                DispatchQueue.main.async {
                    self.writing = i
                    self.batchMessage = "Saving \(ordinal) of \(total)"
                }
            }, finished: { i, url, error in
                count += 1
                let fraction = Double(count) / Double(total)
                DispatchQueue.main.async {
                    self.items[i].destination = url
                    self.items[i].problem = error
                    self.progress = fraction
                }
            })
            DispatchQueue.main.async {
                self.render = nil
                self.writing = nil
                if job.cancelled { self.scanPending() }
                let done = self.items.count - self.remaining
                self.batchMessage = job.cancelled ? "Stopped · \(done) saved" :
                    (self.remaining == 0 ? "All \(done) saved" : "\(done) saved · \(self.remaining) to review")
            }
        }
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !busy, !providers.isEmpty else { return false }
        loading = true
        var urls = [URL?](repeating: nil, count: providers.count)
        var left = providers.count
        for (index, provider) in providers.enumerated() {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    urls[index] = url
                    left -= 1
                    if left == 0 {
                        self.loading = false
                        let files = urls.compactMap { $0 }
                        if files.count == urls.count { self.openFiles(files) }
                        else { self.notice = "Some files could not be read. Select them with Open files." }
                    }
                }
            }
        }
        return true
    }
}

struct BatchSidebar: View {
    @ObservedObject var m: Studio

    func row(_ i: Int, item: BatchItem) -> some View {
        let current = i == m.selected
        let active = i == m.writing
        let symbol = item.destination != nil ? "checkmark.circle.fill" :
            (item.problem != nil ? "exclamationmark.circle" : (item.ready ? "checkmark.circle" : "photo"))
        let color: Color = item.problem != nil ? .orange : (item.ready || item.destination != nil ? mint : .secondary)
        return Button { m.loadPhoto(i) } label: {
            HStack(spacing: 9) {
                if active { ProgressView().controlSize(.small).frame(width: 18) }
                else { Image(systemName: symbol).frame(width: 18).foregroundStyle(color) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Text(active ? "Saving…" : item.status).font(.caption).foregroundStyle(color)
                }
                Spacer(minLength: 0)
            }.padding(10).contentShape(Rectangle())
                .background(current ? mint.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).disabled(m.busy)
            .help(item.problem ?? item.destination?.path ?? item.url.path)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Photos · \(m.items.count)").font(.headline).padding(.horizontal, 8)
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(m.items.enumerated()), id: \.element.id) { i, item in row(i, item: item) }
                }
            }
            Divider()
            if let job = m.render {
                Text(m.batchMessage).font(.subheadline).monospacedDigit()
                ProgressView(value: m.progress)
                Button("Cancel"){ job.cancel() }.buttonStyle(.plain)
            } else {
                if !m.batchMessage.isEmpty {
                    Text(m.batchMessage).font(.subheadline.bold()).foregroundStyle(m.remaining == 0 ? mint : .orange)
                }
                if let output = m.items.compactMap({ $0.destination }).last {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([output]) } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }.buttonStyle(.plain).foregroundStyle(mint)
                }
                if m.remaining > 0 {
                    Text(m.reviewCount > 0 ? "Check flagged photos. Adjust the square if needed." : "Each photo is checked separately. Only cleaned copies are saved.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { m.chooseFolder() } label: {
                        Text(m.remaining == m.items.count ? "Export all PNGs" : "Export remaining (\(m.remaining))")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(Action(primary: true)).keyboardShortcut("e", modifiers: .command).disabled(m.busy)
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, 20).frame(width: 208).background(panel)
    }
}
