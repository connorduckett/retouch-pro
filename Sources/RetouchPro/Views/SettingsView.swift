import SwiftUI

enum SettingsKey {
    static let appearance = "appearance"
    static let autoStyle = "autoEnhanceStyle"
    static let exportFormat = "defaultExportFormat"
    static let exportQuality = "defaultExportQuality"
    static let exportColor = "defaultExportColor"
    static let keepMetadata = "defaultKeepMetadata"
    static let showHealMarkers = "showHealMarkers"
    static let confirmDiscard = "confirmDiscard"
    static let advanceAfterFlag = "advanceAfterFlag"
}

enum AutoEnhanceStyle: String, CaseIterable, Identifiable {
    case signature = "Signature"
    case natural = "Natural"
    var id: String { rawValue }

    var description: String {
        switch self {
        case .signature:
            return "Bright, airy and warm with soft, lifted blacks and gentle color — tuned from a professional wedding & portrait portfolio."
        case .natural:
            return "Neutral correction: fixes exposure and contrast without adding a style."
        }
    }
}

struct SettingsView: View {
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceMode.system.rawValue
    @AppStorage(SettingsKey.autoStyle) private var autoStyle = AutoEnhanceStyle.signature.rawValue
    @AppStorage(SettingsKey.exportFormat) private var exportFormat = EditorModel.ExportOptions.Format.jpeg.rawValue
    @AppStorage(SettingsKey.exportQuality) private var exportQuality = 90.0
    @AppStorage(SettingsKey.exportColor) private var exportColor = EditorModel.ExportOptions.ColorProfile.sRGB.rawValue
    @AppStorage(SettingsKey.keepMetadata) private var keepMetadata = true
    @AppStorage(SettingsKey.showHealMarkers) private var showHealMarkers = false
    @AppStorage(SettingsKey.confirmDiscard) private var confirmDiscard = true
    @AppStorage(SettingsKey.advanceAfterFlag) private var advanceAfterFlag = false

    @AppStorage("settingsTab") private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                tabButton(0, "General", "gearshape")
                tabButton(1, "Editing", "slider.horizontal.3")
                tabButton(2, "Export", "square.and.arrow.up")
                tabButton(3, "Updates", "arrow.down.circle")
                tabButton(4, "AI", "sparkles")
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Color.rpPaper)
            Rectangle().fill(Color.rpMist).frame(height: 1)

            VStack(alignment: .leading, spacing: 16) {
                switch tab {
                case 0: general
                case 1: editing
                case 2: export
                case 4: AISettingsView()
                default: UpdatesSettings()
                }
                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 560, height: 420)
        .background(Color.rpCard)
    }

    private func tabButton(_ index: Int, _ title: String, _ icon: String) -> some View {
        Button {
            tab = index
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18)).frame(height: 22)
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .foregroundColor(tab == index ? .white : .rpCharcoal)
            .frame(width: 84, height: 52)
            .background(RoundedRectangle(cornerRadius: 9).fill(tab == index ? Color.rpAccent : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingRow("Appearance") {
                Picker("", selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                .onChange(of: appearance) { value in
                    (AppearanceMode(rawValue: value) ?? .system).apply()
                }
            }
            caption("Dark mode is easier on the eyes for long editing sessions. “System” follows your Mac.")

            settingRow("") {
                Toggle("Warn before closing a photo with unexported edits", isOn: $confirmDiscard)
            }
        }
    }

    private var editing: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingRow("Auto Enhance") {
                Picker("", selection: $autoStyle) {
                    ForEach(AutoEnhanceStyle.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
            caption((AutoEnhanceStyle(rawValue: autoStyle) ?? .signature).description)

            settingRow("Healing") {
                Toggle("Outline healed spots while using the Heal tool", isOn: $showHealMarkers)
            }

            settingRow("Culling") {
                Toggle("Go to the next photo after flagging (P, X, U)", isOn: $advanceAfterFlag)
            }

            settingRow("Sliders") {
                Text("Double-click a slider (or Option-click it) to reset it.")
                    .font(.system(size: 12))
                    .foregroundColor(.rpSlate)
            }
        }
    }

    private var export: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingRow("Format") {
                Picker("", selection: $exportFormat) {
                    ForEach(EditorModel.ExportOptions.Format.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
            settingRow("Quality") {
                RPSlider(title: "JPEG / HEIC", value: $exportQuality, range: 40...100, defaultValue: 90,
                         format: { "\(Int($0.rounded()))" }, onCommit: {})
                    .frame(width: 260)
            }
            settingRow("Color") {
                Picker("", selection: $exportColor) {
                    ForEach(EditorModel.ExportOptions.ColorProfile.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
            settingRow("") {
                Toggle("Keep camera info (EXIF, copyright, GPS)", isOn: $keepMetadata)
            }
            caption("These are the starting choices each time you open the Export window.")
        }
    }

    private func settingRow<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.rpCharcoal)
                .frame(width: 100, alignment: .trailing)
            content()
                .font(.system(size: 12))
                .foregroundColor(.rpInk)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(.rpSlate)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 114)
            .padding(.top, -10)
    }
}

struct UpdatesSettings: View {
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Updater.autoCheckKey) private var autoCheck = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Retouch Pro \(updater.currentVersion)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.rpInk)
                    Text(lastCheckedText)
                        .font(.system(size: 11))
                        .foregroundColor(.rpSlate)
                }
            }

            statusView
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.rpPaper))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.rpMist))

            Toggle("Check for updates automatically", isOn: $autoCheck)
                .font(.system(size: 12))
                .foregroundColor(.rpInk)
        }
    }

    private var lastCheckedText: String {
        guard let d = updater.lastChecked else { return "Not checked yet" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return "Last checked \(f.localizedString(for: d, relativeTo: Date()))"
    }

    @ViewBuilder
    private var statusView: some View {
        switch updater.status {
        case .idle, .failed:
            VStack(alignment: .leading, spacing: 10) {
                if case .failed(let message) = updater.status {
                    Text(message).font(.system(size: 12)).foregroundColor(.red)
                }
                Button {
                    updater.check(userInitiated: true, alert: false)
                } label: {
                    Label("Check for Updates", systemImage: "arrow.clockwise")
                }
                .buttonStyle(RPButtonStyle(kind: .primary))
            }
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking GitHub for a new version…").font(.system(size: 12)).foregroundColor(.rpInk)
            }
        case .upToDate:
            VStack(alignment: .leading, spacing: 10) {
                Label("You’re up to date.", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.rpInk)
                Button("Check Again") { updater.check(userInitiated: true, alert: false) }
                    .buttonStyle(RPButtonStyle())
            }
        case .available(let release):
            VStack(alignment: .leading, spacing: 10) {
                Label("Version \(release.version) is available", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.rpInk)
                if !release.notes.isEmpty {
                    ScrollView {
                        Text(release.notes)
                            .font(.system(size: 11))
                            .foregroundColor(.rpCharcoal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 90)
                }
                HStack(spacing: 8) {
                    Button {
                        updater.downloadAndInstall(release)
                    } label: {
                        Label("Update Now", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(RPButtonStyle(kind: .primary))
                    .help("Downloads the new version, installs it and restarts Retouch Pro")
                    Button("View on GitHub") { updater.openReleasePage(release) }
                        .buttonStyle(RPButtonStyle())
                }
            }
        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Downloading the update…").font(.system(size: 12)).foregroundColor(.rpInk)
            }
        case .installing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Installing — Retouch Pro will restart…").font(.system(size: 12)).foregroundColor(.rpInk)
            }
        }
    }
}

/// Settings ▸ AI: which service AI Studio uses, and your API key (kept in your Mac's Keychain).
struct AISettingsView: View {
    @AppStorage(AISettings.providerKey) private var providerName = AIProvider.gemini.rawValue
    @State private var keyDraft = ""
    @State private var hasKey = false
    @State private var modelDraft = ""
    @State private var saved = false

    private var provider: AIProvider { AIProvider(rawValue: providerName) ?? .gemini }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Service").font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                Picker("", selection: $providerName) {
                    ForEach(AIProvider.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }
            HStack {
                Text("API key").font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                SecureField(hasKey ? "Saved in your Keychain — paste a new key to replace it" : "Paste your API key", text: $keyDraft)
                    .textFieldStyle(.roundedBorder)
                Button("Save") {
                    AISettings.setAPIKey(keyDraft, for: provider)
                    keyDraft = ""
                    refresh()
                    saved = true
                }
                .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack(spacing: 10) {
                Spacer().frame(width: 90)
                if hasKey {
                    Label(saved ? "Key saved" : "Key saved in Keychain", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 11)).foregroundColor(.green)
                    Button("Remove Key") { AISettings.setAPIKey(nil, for: provider); refresh() }
                        .controlSize(.small)
                } else {
                    Text("No key yet.").font(.system(size: 11)).foregroundColor(.rpSlate)
                }
                Button("Get a Key…") { NSWorkspace.shared.open(provider.keyPage) }.controlSize(.small)
            }
            Text(provider.keyHint)
                .font(.system(size: 11)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Model").font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                TextField(provider.defaultModel, text: $modelDraft, onCommit: saveModel)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                Button("Default") { modelDraft = ""; saveModel() }.controlSize(.small)
            }
            Text("Leave the model as is unless the provider retires it or releases a better one.")
                .font(.system(size: 11)).foregroundColor(.rpSlate)
            Text("Photos you use in AI Studio are uploaded to \(provider.rawValue) to make the image, under their terms. Nothing is uploaded until you click Create, Edit or Try It On.")
                .font(.system(size: 11)).foregroundColor(.rpSlate)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: refresh)
        .onChange(of: providerName) { _ in saved = false; refresh() }
        .onChange(of: modelDraft) { _ in saveModel() }
    }

    private func refresh() {
        hasKey = AISettings.apiKey(for: provider) != nil
        modelDraft = UserDefaults.standard.string(forKey: AISettings.modelKey(provider)) ?? ""
    }

    private func saveModel() {
        UserDefaults.standard.set(modelDraft.trimmingCharacters(in: .whitespaces), forKey: AISettings.modelKey(provider))
    }
}
