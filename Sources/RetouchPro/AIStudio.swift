import AppKit
import Foundation

/// A photo handed to the AI (already downsized to a JPEG for upload).
struct AIInput: Identifiable {
    let id = UUID()
    var name: String
    var thumbnail: NSImage
    var data: Data
}

/// One image the AI made, kept in ~/Library/Application Support/Retouch Pro/AI Studio/.
struct AIResult: Codable, Identifiable, Equatable {
    var id = UUID()
    var task: String
    var prompt: String
    var created = Date()
    var fileName: String
    var provider: String
}

/// The AI Studio tab: make an image from a prompt, edit a photo by describing the change, or try on clothes.
final class AIStudio: ObservableObject {
    static let shared = AIStudio()

    enum Task: String, CaseIterable, Identifiable {
        case create = "Create"
        case edit = "Edit a Photo"
        case tryOn = "Try On"
        var id: String { rawValue }

        var icon: String {
            switch self {
            case .create: return "sparkles"
            case .edit: return "wand.and.rays"
            case .tryOn: return "tshirt"
            }
        }

        var maxReferences: Int {
            switch self {
            case .create: return 6
            case .edit: return 4
            case .tryOn: return 5
            }
        }
    }

    @Published var task: Task = .create
    @Published var prompt = ""          // Create
    @Published var instruction = ""     // Edit
    @Published var notes = ""           // Try On
    @Published var aspect: AIAspect = .auto
    /// The photo being edited, or the photo of the person trying clothes on.
    @Published var subject: AIInput?
    /// Create: style/reference images · Edit: extra references · Try On: the clothes.
    @Published var references: [Task: [AIInput]] = [:]
    @Published private(set) var isWorking = false
    @Published private(set) var isPreparing = 0
    @Published var errorMessage: String?
    @Published private(set) var results: [AIResult] = []
    @Published var selectedResult: UUID?

    let directory: URL
    private var historyURL: URL { directory.appendingPathComponent("History.json") }
    private var workToken = UUID()

    init() {
        directory = Library.shared.directory.appendingPathComponent("AI Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: historyURL),
           let list = try? JSONDecoder().decode([AIResult].self, from: data) {
            results = list.filter { FileManager.default.fileExists(atPath: url(of: $0).path) }
        }
        selectedResult = results.first?.id
    }

    func url(of result: AIResult) -> URL { directory.appendingPathComponent(result.fileName) }

    func image(of result: AIResult) -> NSImage? { NSImage(contentsOf: url(of: result)) }

    var currentReferences: [AIInput] { references[task] ?? [] }

    var needsSubject: Bool { task != .create }

    var canGenerate: Bool {
        guard !isWorking, isPreparing == 0 else { return false }
        switch task {
        case .create: return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .edit: return subject != nil && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .tryOn: return subject != nil && !currentReferences.isEmpty
        }
    }

    // MARK: Adding photos

    enum Slot { case subject, reference }

    func add(urls: [URL], to slot: Slot) {
        for url in urls { load(name: url.deletingPathExtension().lastPathComponent, to: slot) { AIImageService.prepare(url: url) } }
    }

    func add(image: NSImage, name: String, to slot: Slot) {
        load(name: name, to: slot) { AIImageService.prepare(image: image) }
    }

    func add(libraryPhoto id: UUID, to slot: Slot) {
        let lib = Library.shared
        guard let photo = lib.photo(id), let url = lib.url(for: photo) else { return }
        let edits = photo.edits
        load(name: (photo.name as NSString).deletingPathExtension, to: slot) { AIImageService.prepare(url: url, edits: edits) }
    }

    /// Pastes an image (or image file) copied from a browser, Finder or another app.
    @discardableResult
    func paste(to slot: Slot) -> Bool {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            add(urls: urls, to: slot); return true
        }
        if let image = NSImage(pasteboard: pb) {
            add(image: image, name: "Pasted Image", to: slot); return true
        }
        errorMessage = "There’s no image on the clipboard. In your browser, right-click a picture and choose Copy Image first."
        return false
    }

    private func load(name: String, to slot: Slot, _ make: @escaping () -> Data?) {
        let task = self.task
        if slot == .reference, (references[task]?.count ?? 0) >= task.maxReferences {
            errorMessage = "You can add up to \(task.maxReferences) images here."
            return
        }
        isPreparing += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let data = make()
            let thumb = data.flatMap(NSImage.init(data:))
            DispatchQueue.main.async {
                self.isPreparing -= 1
                guard let data, let thumb else {
                    self.errorMessage = "“\(name)” couldn’t be opened as a photo."
                    return
                }
                let input = AIInput(name: name, thumbnail: thumb, data: data)
                switch slot {
                case .subject: self.subject = input
                case .reference:
                    var list = self.references[task] ?? []
                    guard list.count < task.maxReferences else { return }
                    list.append(input)
                    self.references[task] = list
                }
            }
        }
    }

    func removeReference(_ id: UUID) {
        references[task]?.removeAll { $0.id == id }
    }

    /// Puts a result back in as the photo to edit (to keep refining it).
    func useAsSubject(_ result: AIResult, switchTo newTask: Task = .edit) {
        guard let image = image(of: result) else { return }
        task = newTask
        add(image: image, name: "AI \(result.task)", to: .subject)
    }

    // MARK: Generating

    var fullPrompt: String {
        switch task {
        case .create:
            let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            return currentReferences.isEmpty ? p
                : p + "\n\nUse the attached image(s) as reference for the subject, style or look."
        case .edit:
            let refs = currentReferences.isEmpty ? "" :
                " The first image is the photo to edit; the other image(s) are references to use for the change."
            return """
            Edit this photo: \(instruction.trimmingCharacters(in: .whitespacesAndNewlines)).\(refs)
            Change only what is asked. Keep everything else — people's faces and identity, expressions, \
            composition, framing, lighting and colors — exactly as it is, and keep the result photorealistic.
            """
        case .tryOn:
            let extra = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            return """
            Virtual try-on. The first image is a photo of a person. The other image(s) show clothing, shoes or \
            accessories (product photos, possibly worn by a model or on a mannequin).
            Create a realistic photo of the person from the first image wearing those items. Keep the person's \
            face, identity, hair, skin tone, body shape and proportions, pose, expression, background and \
            lighting the same as in the first image. Replace only the clothing the new items would cover. Fit \
            each item naturally to their body at a realistic size, with natural drape, folds and shadows, and keep \
            each item's exact color, pattern, fabric, logos and details. Don't include any model or mannequin from \
            the product photos.\(extra.isEmpty ? "" : "\nAlso: \(extra)")
            """
        }
    }

    func generate() {
        guard canGenerate else { return }
        var images: [Data] = []
        if needsSubject, let s = subject { images.append(s.data) }
        images += currentReferences.map(\.data)
        let task = self.task
        let shownPrompt: String
        switch task {
        case .create: shownPrompt = prompt
        case .edit: shownPrompt = instruction
        case .tryOn: shownPrompt = notes.isEmpty ? "Try on \(currentReferences.count) item\(currentReferences.count == 1 ? "" : "s")" : notes
        }
        let provider = AISettings.provider
        let token = UUID()
        workToken = token
        isWorking = true
        errorMessage = nil
        AIImageService.generate(prompt: fullPrompt, images: images, aspect: aspect) { [weak self] result in
            guard let self, self.workToken == token else { return }
            self.isWorking = false
            switch result {
            case .success(let data):
                self.store(data, task: task, prompt: shownPrompt, provider: provider)
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancel() {
        workToken = UUID()
        isWorking = false
    }

    private func store(_ data: Data, task: Task, prompt: String, provider: AIProvider) {
        // Save as PNG whatever format came back, so it opens everywhere.
        var png = data
        if let rep = NSBitmapImageRep(data: data), let out = rep.representation(using: .png, properties: [:]) { png = out }
        let item = AIResult(task: task.rawValue, prompt: prompt, fileName: "\(UUID().uuidString).png", provider: provider.rawValue)
        do {
            try png.write(to: url(of: item), options: .atomic)
        } catch {
            errorMessage = "The image was made but couldn’t be saved: \(error.localizedDescription)"
            return
        }
        results.insert(item, at: 0)
        selectedResult = item.id
        saveHistory()
    }

    func delete(_ id: UUID) {
        guard let item = results.first(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: url(of: item))
        results.removeAll { $0.id == id }
        if selectedResult == id { selectedResult = results.first?.id }
        saveHistory()
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(results) { try? data.write(to: historyURL, options: .atomic) }
    }

    // MARK: Using results

    /// Copies the image into the library (album "AI Studio ▸ AI Creations") and returns its photo ID.
    @discardableResult
    func addToLibrary(_ result: AIResult) -> UUID? {
        let lib = Library.shared
        let dir = lib.directory.appendingPathComponent("Imported", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let dest = dir.appendingPathComponent("AI \(result.task) \(stamp.string(from: result.created)).png")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url(of: result), to: dest)
        } catch {
            errorMessage = "Couldn’t add the image to your library: \(error.localizedDescription)"
            return nil
        }
        let folder = lib.subfolders(of: nil).first { $0.name == "AI Studio" }?.id ?? lib.createFolder(named: "AI Studio")
        let album = lib.folder(folder)?.albums.first { $0.name == "AI Creations" }?.id
            ?? lib.createAlbum(named: "AI Creations", inFolder: folder)
        let ids = lib.importPhotos([dest], intoAlbum: album)
        return ids.first
    }

    func export(_ result: AIResult) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "AI \(result.task).png"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.copyItem(at: url(of: result), to: dest) }
        catch { errorMessage = "Couldn’t save the image: \(error.localizedDescription)" }
    }

    func copy(_ result: AIResult) {
        guard let image = image(of: result) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }
}
