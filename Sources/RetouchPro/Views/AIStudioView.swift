import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// AI Studio: Create from a prompt, Edit a Photo by describing the change, or Try On clothes.
struct AIStudioView: View {
    @EnvironmentObject var model: EditorModel
    @ObservedObject private var studio = AIStudio.shared
    @AppStorage(AISettings.providerKey) private var providerName = AIProvider.gemini.rawValue
    @State private var keyVersion = 0
    @State private var picking: AIStudio.Slot?

    private var provider: AIProvider { AIProvider(rawValue: providerName) ?? .gemini }
    private var hasKey: Bool { _ = keyVersion; return AISettings.apiKey(for: provider) != nil }

    var body: some View {
        HStack(spacing: 0) {
            controls
                .frame(width: 360)
            Rectangle().fill(Color.rpMist).frame(width: 1)
            ResultsPane()
        }
        .background(Color.rpPaper)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            keyVersion += 1   // pick up a key just added in Settings
        }
        .sheet(item: $picking) { slot in
            LibraryPhotoPicker(slot: slot) { picking = nil }
        }
    }

    // MARK: Left column

    private var controls: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("", selection: $studio.task) {
                        ForEach(AIStudio.Task.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Text(taskDescription)
                        .font(.system(size: 11.5)).foregroundColor(.rpSlate)
                        .fixedSize(horizontal: false, vertical: true)

                    if !hasKey { keyBanner }

                    switch studio.task {
                    case .create: createInputs
                    case .edit: editInputs
                    case .tryOn: tryOnInputs
                    }

                    if studio.task != .tryOn {
                        VStack(alignment: .leading, spacing: 6) {
                            header("Shape")
                            Picker("", selection: $studio.aspect) {
                                ForEach(AIAspect.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                }
                .padding(18)
                .foregroundColor(.rpInk)
            }
            Rectangle().fill(Color.rpMist).frame(height: 1)
            generateBar
        }
        .background(Color.rpCard)
    }

    private var taskDescription: String {
        switch studio.task {
        case .create: return "Describe the picture you want and the AI makes it. Add reference images to guide the subject or style."
        case .edit: return "Pick a photo and describe the change — “remove the people in the background”, “make it golden hour”, “add snow”."
        case .tryOn: return "Add a photo of yourself and pictures of the clothes you’re thinking of buying (product photos from the store’s website work well) to see how they look on you."
        }
    }

    private var keyBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Connect an AI service", systemImage: "key.fill").font(.system(size: 12.5, weight: .semibold))
            Text("AI Studio uses \(provider.rawValue) to make images. Add your own API key in Settings ▸ AI — you pay the provider a few cents per image.")
                .font(.system(size: 11)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings…") { AIStudioView.openAISettings() }
                .buttonStyle(RPButtonStyle(kind: .primary))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.rpPaper))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.rpSilver))
    }

    static func openAISettings() {
        UserDefaults.standard.set(4, forKey: "settingsTab")
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    private var createInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                header("Prompt")
                PromptEditor(text: $studio.prompt,
                             placeholder: "A bride and groom silhouetted against a pastel sunset over a wheat field, soft film look…")
            }
            ReferenceGrid(title: "Reference images (optional)", picking: $picking)
        }
    }

    private var editInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            SubjectSlot(title: "Photo to edit", placeholder: "photo", picking: $picking)
            VStack(alignment: .leading, spacing: 6) {
                header("What should change?")
                PromptEditor(text: $studio.instruction,
                             placeholder: "Remove the guests in the background and make the sky a soft sunset…")
            }
            ReferenceGrid(title: "Reference images (optional)", picking: $picking)
        }
    }

    private var tryOnInputs: some View {
        VStack(alignment: .leading, spacing: 14) {
            SubjectSlot(title: "You", placeholder: "person.crop.rectangle", picking: $picking)
            Text("Best results: a well-lit, full-length (or waist-up for tops) photo facing the camera, in fitted clothes.")
                .font(.system(size: 10.5)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
            ReferenceGrid(title: "Clothes to try on", picking: $picking)
            Text("Tip: on a store’s website, right-click the product photo ▸ Copy Image, then click Paste here — or drag the picture in.")
                .font(.system(size: 10.5)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                header("Notes (optional)")
                PromptEditor(text: $studio.notes, placeholder: "Tuck the shirt in, roll the sleeves, size medium, show white sneakers…", height: 54)
            }
        }
    }

    private var generateBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = studio.errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                    Text(error).font(.system(size: 11)).foregroundColor(.rpInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button { studio.errorMessage = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundColor(.rpSlate)
                }
            }
            HStack {
                if studio.isWorking {
                    ProgressView().controlSize(.small)
                    Text("Making your image… this can take up to a minute.")
                        .font(.system(size: 11)).foregroundColor(.rpSlate)
                    Spacer()
                    Button("Stop") { studio.cancel() }.buttonStyle(RPButtonStyle())
                } else {
                    Button {
                        if hasKey { studio.generate() } else { AIStudioView.openAISettings() }
                    } label: {
                        Label(buttonTitle, systemImage: studio.task.icon).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RPButtonStyle(kind: .primary))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(hasKey && !studio.canGenerate)
                    .help("⌘Return")
                }
            }
            Text("Photos you add are sent to \(provider.rawValue) to make the image. AI images can contain mistakes.")
                .font(.system(size: 10)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
    }

    private var buttonTitle: String {
        switch studio.task {
        case .create: return "Create Image"
        case .edit: return "Edit Photo"
        case .tryOn: return "Try It On"
        }
    }
}

extension AIStudio.Slot: Identifiable {
    var id: Int { self == .subject ? 0 : 1 }
}

private func header(_ title: String) -> some View {
    Text(title.uppercased())
        .font(.system(size: 10.5, weight: .semibold)).tracking(0.6)
        .foregroundColor(.rpSlate)
}

private struct PromptEditor: View {
    @Binding var text: String
    let placeholder: String
    var height: CGFloat = 92

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(size: 12.5))
                .scrollContentBackground(.hidden)
                .padding(4)
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 12.5)).foregroundColor(.rpSlate.opacity(0.8))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.rpPaper))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.rpSilver))
    }
}

/// Where photos come from: Finder/browser drag, Choose…, Paste, or the library.
private struct SourceButtons: View {
    @EnvironmentObject var model: EditorModel
    let slot: AIStudio.Slot
    @Binding var picking: AIStudio.Slot?

    var body: some View {
        HStack(spacing: 6) {
            Button("Choose…") { choose() }
            Button("Paste") { AIStudio.shared.paste(to: slot) }
            Menu("Library") {
                if model.hasImage, let id = model.currentPhotoID {
                    Button("Photo Being Edited") { AIStudio.shared.add(libraryPhoto: id, to: slot) }
                }
                let selected = Library.shared.visiblePhotos().map(\.id).filter(Library.shared.gridSelection.contains)
                if !selected.isEmpty {
                    Button("Selected in Library (\(selected.count))") {
                        for id in slot == .subject ? Array(selected.prefix(1)) : selected {
                            AIStudio.shared.add(libraryPhoto: id, to: slot)
                        }
                    }
                }
                Button("Browse Library…") { picking = slot }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .buttonStyle(RPButtonStyle())
        .controlSize(.small)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .rawImage]
        panel.allowsMultipleSelection = slot == .reference
        panel.message = slot == .subject ? "Choose a photo" : "Choose images"
        guard panel.runModal() == .OK else { return }
        AIStudio.shared.add(urls: panel.urls, to: slot)
    }
}

private func acceptDrop(_ providers: [NSItemProvider], to slot: AIStudio.Slot) -> Bool {
    // Photos dragged from the Retouch Pro library.
    if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
        _ = p.loadObject(ofClass: NSString.self) { obj, _ in
            guard let text = obj as? String, text.hasPrefix(PhotoDrag.prefix) else { return }
            let ids = PhotoDrag.decode(text).ids
            DispatchQueue.main.async {
                for id in slot == .subject ? Array(ids.prefix(1)) : ids { AIStudio.shared.add(libraryPhoto: id, to: slot) }
            }
        }
        return true
    }
    return DropHandler.handleAll(providers) { urls in
        AIStudio.shared.add(urls: slot == .subject ? Array(urls.prefix(1)) : urls, to: slot)
    }
}

private struct SubjectSlot: View {
    @ObservedObject private var studio = AIStudio.shared
    let title: String
    let placeholder: String
    @Binding var picking: AIStudio.Slot?
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(title)
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(Color.rpPaper)
                if let s = studio.subject {
                    Image(nsImage: s.thumbnail).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .padding(6)
                    VStack {
                        HStack {
                            Spacer()
                            Button { studio.subject = nil } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                                    .foregroundStyle(.white, .black.opacity(0.55))
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                        }
                        Spacer()
                    }
                    .padding(10)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: placeholder).font(.system(size: 26)).foregroundColor(.rpSilver)
                        Text("Drop a photo here").font(.system(size: 11)).foregroundColor(.rpSlate)
                    }
                }
            }
            .frame(height: 200)
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(targeted ? Color.rpAccent : Color.rpSilver, style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: studio.subject == nil ? [5] : [])))
            .onDrop(of: [.plainText, .fileURL, .image], isTargeted: $targeted) { acceptDrop($0, to: .subject) }
            SourceButtons(slot: .subject, picking: $picking)
        }
    }
}

private struct ReferenceGrid: View {
    @ObservedObject private var studio = AIStudio.shared
    let title: String
    @Binding var picking: AIStudio.Slot?
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                header(title)
                Spacer()
                Text("\(studio.currentReferences.count)/\(studio.task.maxReferences)")
                    .font(.system(size: 10.5).monospacedDigit()).foregroundColor(.rpSlate)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(studio.currentReferences) { item in
                    ZStack(alignment: .topTrailing) {
                        Image(nsImage: item.thumbnail).resizable().aspectRatio(contentMode: .fill)
                            .frame(height: 92).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                        Button { studio.removeReference(item.id) } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                                .foregroundStyle(.white, .black.opacity(0.55))
                        }
                        .buttonStyle(.plain)
                        .padding(4)
                    }
                    .help(item.name)
                }
                if studio.isPreparing > 0 {
                    ProgressView().controlSize(.small).frame(height: 92)
                }
                if studio.currentReferences.count < studio.task.maxReferences {
                    VStack(spacing: 4) {
                        Image(systemName: "plus").font(.system(size: 16))
                        Text("Drop here").font(.system(size: 10))
                    }
                    .foregroundColor(.rpSlate)
                    .frame(height: 92).frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.rpPaper))
                }
            }
            .padding(6)
            .overlay(RoundedRectangle(cornerRadius: 9)
                .stroke(targeted ? Color.rpAccent : Color.rpSilver, style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [5])))
            .onDrop(of: [.plainText, .fileURL, .image], isTargeted: $targeted) { acceptDrop($0, to: .reference) }
            SourceButtons(slot: .reference, picking: $picking)
        }
    }
}

// MARK: - Results

private struct ResultsPane: View {
    @EnvironmentObject var model: EditorModel
    @ObservedObject private var studio = AIStudio.shared

    private var current: AIResult? { studio.results.first { $0.id == studio.selectedResult } }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color.rpMist
                if let r = current, let image = studio.image(of: r) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
                        .padding(24)
                        .onDrag { NSItemProvider(contentsOf: studio.url(of: r)) ?? NSItemProvider() }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles").font(.system(size: 40)).foregroundColor(.rpSilver)
                        Text("Your AI images appear here").font(.system(size: 14, weight: .medium)).foregroundColor(.rpCharcoal)
                        Text("They’re kept in AI Studio until you delete them. Add the ones you like to your library.")
                            .font(.system(size: 11.5)).foregroundColor(.rpSlate)
                    }
                }
                if studio.isWorking {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Making your image…").font(.system(size: 12, weight: .medium))
                    }
                    .padding(20)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.rpCard))
                    .shadow(radius: 8)
                }
            }
            if let r = current { actionBar(r) }
            if !studio.results.isEmpty { history }
        }
    }

    private func actionBar(_ r: AIResult) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.task).font(.system(size: 12, weight: .semibold)).foregroundColor(.rpInk)
                Text(r.prompt).font(.system(size: 10.5)).foregroundColor(.rpSlate).lineLimit(1).truncationMode(.tail)
                    .help(r.prompt)
            }
            Spacer(minLength: 12)
            Button {
                if let id = studio.addToLibrary(r) { model.openPhoto(id) }
            } label: { Label("Open in Editor", systemImage: "slider.horizontal.3") }
                .buttonStyle(RPButtonStyle(kind: .primary))
                .help("Add to your library (AI Studio ▸ AI Creations) and retouch it")
            Button {
                if studio.addToLibrary(r) != nil { model.batchMessage = "Added to AI Studio ▸ AI Creations." }
            } label: { Label("Add to Library", systemImage: "photo.on.rectangle") }
                .buttonStyle(RPButtonStyle())
            Menu {
                Button("Keep Editing with AI") { studio.useAsSubject(r) }
                Button("Try Clothes On This") { studio.useAsSubject(r, switchTo: .tryOn) }
                Divider()
                Button("Save As…") { studio.export(r) }
                Button("Copy") { studio.copy(r) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([studio.url(of: r)]) }
                Divider()
                Button("Delete") { studio.delete(r.id) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Color.rpPaper)
    }

    private var history: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(studio.results) { r in
                    HistoryThumb(result: r, selected: r.id == studio.selectedResult)
                        .onTapGesture { studio.selectedResult = r.id }
                        .contextMenu {
                            Button("Add to Library") { studio.addToLibrary(r) }
                            Button("Save As…") { studio.export(r) }
                            Divider()
                            Button("Delete") { studio.delete(r.id) }
                        }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(height: 92)
        .background(Color.rpCard)
        .overlay(Rectangle().fill(Color.rpMist).frame(height: 1), alignment: .top)
    }
}

private struct HistoryThumb: View {
    let result: AIResult
    let selected: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.rpPaper
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.rpAccent : Color.rpMist, lineWidth: selected ? 3 : 1))
        .help(result.prompt)
        .onAppear {
            guard image == nil else { return }
            let url = AIStudio.shared.url(of: result)
            DispatchQueue.global(qos: .utility).async {
                let cg = FastPreview.image(at: url, maxPixelSize: 200)
                DispatchQueue.main.async { image = cg.map { NSImage(cgImage: $0, size: .zero) } }
            }
        }
    }
}

// MARK: - Library picker

private struct LibraryPhotoPicker: View {
    @ObservedObject private var library = Library.shared
    let slot: AIStudio.Slot
    let done: () -> Void
    @State private var everything = false
    @State private var chosen: [UUID] = []

    var body: some View {
        let photos = everything ? library.photos(in: .all) : library.visiblePhotos()
        VStack(spacing: 0) {
            HStack {
                Text(slot == .subject ? "Choose a Photo" : "Choose Images").font(.system(size: 15, weight: .semibold))
                Spacer()
                Picker("", selection: $everything) {
                    Text(library.title(for: library.selection)).tag(false)
                    Text("All Photos").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(16)
            Rectangle().fill(Color.rpMist).frame(height: 1)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                    ForEach(photos) { photo in
                        PhotoCell(photo: photo, selected: chosen.contains(photo.id), size: 130, showName: false)
                            .onTapGesture { toggle(photo.id) }
                            .onTapGesture(count: 2) { chosen = [photo.id]; finish() }
                    }
                }
                .padding(14)
            }
            .background(Color.rpMist)
            Rectangle().fill(Color.rpMist).frame(height: 1)
            HStack {
                Text(chosen.isEmpty ? "Click to choose" : "\(chosen.count) chosen").font(.system(size: 11)).foregroundColor(.rpSlate)
                Spacer()
                Button("Cancel") { done() }.buttonStyle(RPButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Use") { finish() }
                    .buttonStyle(RPButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 760, height: 560)
        .background(Color.rpCard)
    }

    private func toggle(_ id: UUID) {
        if slot == .subject { chosen = [id]; return }
        if let i = chosen.firstIndex(of: id) { chosen.remove(at: i) } else { chosen.append(id) }
    }

    private func finish() {
        for id in chosen { AIStudio.shared.add(libraryPhoto: id, to: slot) }
        done()
    }
}
