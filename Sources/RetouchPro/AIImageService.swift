import AppKit
import Foundation
import Security

/// Which image AI does the work. Both need the user's own API key (pay-as-you-go with the provider).
enum AIProvider: String, CaseIterable, Identifiable {
    case gemini = "Google Gemini"
    case openAI = "OpenAI"
    var id: String { rawValue }

    var defaultModel: String {
        switch self {
        case .gemini: return "gemini-3.1-flash-image"
        case .openAI: return "gpt-image-2.5-sunburst"
        }
    }

    var keyPage: URL {
        switch self {
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")!
        case .openAI: return URL(string: "https://platform.openai.com/api-keys")!
        }
    }

    var keyHint: String {
        switch self {
        case .gemini: return "Get a key at aistudio.google.com ▸ Get API key. Image generation needs billing turned on."
        case .openAI: return "Get a key at platform.openai.com ▸ API keys. You pay OpenAI per image."
        }
    }

    fileprivate var keychainAccount: String {
        switch self {
        case .gemini: return "gemini"
        case .openAI: return "openai"
        }
    }
}

enum AIAspect: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case square = "1:1"
    case portrait = "4:5"
    case tall = "2:3"
    case landscape = "3:2"
    case wide = "16:9"
    case story = "9:16"
    var id: String { rawValue }

    /// The closest size OpenAI accepts.
    var openAISize: String {
        switch self {
        case .auto: return "auto"
        case .square: return "1024x1024"
        case .portrait, .tall, .story: return "1024x1536"
        case .landscape, .wide: return "1536x1024"
        }
    }
}

enum AISettings {
    static let providerKey = "aiProvider"
    static func modelKey(_ p: AIProvider) -> String { "aiModel-\(p.keychainAccount)" }

    static var provider: AIProvider {
        get { AIProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? "") ?? .gemini }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: providerKey) }
    }

    static func model(for p: AIProvider) -> String {
        let m = UserDefaults.standard.string(forKey: modelKey(p))?.trimmingCharacters(in: .whitespaces) ?? ""
        return m.isEmpty ? p.defaultModel : m
    }

    // MARK: Keychain — the API key never goes in a plain file or UserDefaults.

    private static let service = "app.retouchpro.ai"

    static func apiKey(for p: AIProvider) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: p.keychainAccount,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    static func setAPIKey(_ key: String?, for p: AIProvider) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: p.keychainAccount]
        SecItemDelete(base as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

enum AIError: LocalizedError {
    case noKey(AIProvider)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .noKey(let p): return "Add your \(p.rawValue) API key in Settings ▸ AI to use AI Studio."
        case .message(let m): return m
        }
    }
}

/// Sends a prompt plus reference photos to the chosen provider and returns the image it makes.
enum AIImageService {
    /// `images` are JPEG data, already downsized (see `prepare`).
    static func generate(prompt: String, images: [Data], aspect: AIAspect,
                         completion: @escaping (Result<Data, Error>) -> Void) {
        let provider = AISettings.provider
        guard let key = AISettings.apiKey(for: provider) else {
            completion(.failure(AIError.noKey(provider))); return
        }
        let model = AISettings.model(for: provider)
        let request: URLRequest
        switch provider {
        case .gemini: request = geminiRequest(key: key, model: model, prompt: prompt, images: images, aspect: aspect)
        case .openAI: request = openAIRequest(key: key, model: model, prompt: prompt, images: images, aspect: aspect)
        }
        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<Data, Error> = Result {
                if let error {
                    if (error as NSError).code == NSURLErrorTimedOut {
                        throw AIError.message("The AI took too long to answer. Try again.")
                    }
                    throw AIError.message("Couldn’t reach \(provider.rawValue). Check your internet connection.")
                }
                guard let data, let http = response as? HTTPURLResponse else { throw AIError.message("No answer from \(provider.rawValue).") }
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                guard http.statusCode == 200, let json else {
                    throw AIError.message(friendlyError(status: http.statusCode, json: json, provider: provider))
                }
                switch provider {
                case .gemini: return try parseGemini(json)
                case .openAI: return try parseOpenAI(json)
                }
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    // MARK: Google Gemini

    private static func geminiRequest(key: String, model: String, prompt: String, images: [Data], aspect: AIAspect) -> URLRequest {
        let safeModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        var r = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1/models/\(safeModel):generateContent")!)
        r.httpMethod = "POST"
        r.timeoutInterval = 180
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        var parts: [[String: Any]] = images.map {
            ["inline_data": ["mime_type": "image/jpeg", "data": $0.base64EncodedString()]]
        }
        parts.append(["text": prompt])
        var config: [String: Any] = ["responseModalities": ["TEXT", "IMAGE"]]
        var imageConfig: [String: Any] = ["imageSize": "2K"]
        if aspect != .auto { imageConfig["aspectRatio"] = aspect.rawValue }
        config["imageConfig"] = imageConfig
        let body: [String: Any] = ["contents": [["role": "user", "parts": parts]], "generationConfig": config]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    private static func parseGemini(_ json: [String: Any]) throws -> Data {
        let candidates = json["candidates"] as? [[String: Any]] ?? []
        var said: [String] = []
        for c in candidates {
            let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            for p in parts {
                let inline = (p["inlineData"] ?? p["inline_data"]) as? [String: Any]
                if let b64 = inline?["data"] as? String, let data = Data(base64Encoded: b64) { return data }
                if let t = p["text"] as? String { said.append(t) }
            }
            if let reason = c["finishReason"] as? String, reason != "STOP" {
                said.append(reason == "SAFETY" || reason.contains("PROHIBITED") || reason.contains("IMAGE_SAFETY")
                            ? "The request was blocked by Google’s safety filters. Try rewording it." : "(\(reason))")
            }
        }
        if let block = (json["promptFeedback"] as? [String: Any])?["blockReason"] as? String {
            throw AIError.message("Google declined this request (\(block)). Try rewording it or using different photos.")
        }
        let text = said.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        throw AIError.message(text.isEmpty ? "The AI didn’t return an image. Try again or reword the prompt."
                                           : "The AI didn’t make an image. It said: \(text.prefix(400))")
    }

    // MARK: OpenAI

    private static func openAIRequest(key: String, model: String, prompt: String, images: [Data], aspect: AIAspect) -> URLRequest {
        var r: URLRequest
        if images.isEmpty {
            r = URLRequest(url: URL(string: "https://api.openai.com/v1/images/generations")!)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: Any] = ["model": model, "prompt": prompt, "size": aspect.openAISize, "n": 1]
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        } else {
            r = URLRequest(url: URL(string: "https://api.openai.com/v1/images/edits")!)
            let boundary = "RetouchPro-\(UUID().uuidString)"
            r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            var body = Data()
            func field(_ name: String, _ value: String) {
                body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
            }
            field("model", model)
            field("prompt", prompt)
            field("size", aspect.openAISize)
            for (i, img) in images.enumerated() {
                body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"image[]\"; filename=\"image\(i + 1).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
                body.append(img)
                body.append("\r\n".data(using: .utf8)!)
            }
            body.append("--\(boundary)--\r\n".data(using: .utf8)!)
            r.httpBody = body
        }
        r.httpMethod = "POST"
        r.timeoutInterval = 240
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return r
    }

    private static func parseOpenAI(_ json: [String: Any]) throws -> Data {
        let list = json["data"] as? [[String: Any]] ?? []
        if let b64 = list.first?["b64_json"] as? String, let data = Data(base64Encoded: b64) { return data }
        if let s = list.first?["url"] as? String, let url = URL(string: s), let data = try? Data(contentsOf: url) { return data }
        throw AIError.message("The AI didn’t return an image. Try again or reword the prompt.")
    }

    private static func friendlyError(status: Int, json: [String: Any]?, provider: AIProvider) -> String {
        let message = ((json?["error"] as? [String: Any])?["message"] as? String) ?? ""
        switch status {
        case 401, 403:
            return "\(provider.rawValue) didn’t accept your API key. Check it in Settings ▸ AI." + (message.isEmpty ? "" : "\n\n\(message)")
        case 404:
            return "\(provider.rawValue) doesn’t know the model “\(AISettings.model(for: provider))”. Reset the model in Settings ▸ AI."
                + (message.isEmpty ? "" : "\n\n\(message)")
        case 429:
            return "\(provider.rawValue) says you’ve hit a usage or billing limit. Check your account, or wait a minute and try again."
                + (message.isEmpty ? "" : "\n\n\(message)")
        default:
            return message.isEmpty ? "\(provider.rawValue) returned an error (\(status))." : message
        }
    }

    // MARK: Preparing photos

    /// Downsizes a photo (RAW included, with its Retouch Pro edits when it's from the library) to a JPEG
    /// small enough to upload. Location and camera details are not included.
    static func prepare(url: URL, edits: EditState? = nil, maxPixel: Int = 1536) -> Data? {
        guard let cg = FastPreview.image(at: url, maxPixelSize: maxPixel) else { return nil }
        var out = cg
        if let edits, !edits.isIdentity,
           let rendered = ImagePipeline.cgImage(ImagePipeline.render(source: CIImage(cgImage: cg), state: edits),
                                                colorSpace: ImagePipeline.sRGB) {
            out = rendered
        }
        return jpeg(out)
    }

    static func prepare(image: NSImage, maxPixel: Int = 1536) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, Double(maxPixel) / Double(max(cg.width, cg.height)))
        if scale >= 1 { return jpeg(cg) }
        let w = Int(Double(cg.width) * scale), h = Int(Double(cg.height) * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: ImagePipeline.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage().flatMap(jpeg)
    }

    static func jpeg(_ cg: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cg)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
    }
}
