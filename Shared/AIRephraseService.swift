import Foundation

enum Tone: String, CaseIterable, Identifiable {
    case professional = "Professional"
    case casual = "Casual"
    case friendly = "Friendly"
    case formal = "Formal"
    case polite = "Polite"
    case shorter = "Shorter"
    case expand = "Expand"
    case confident = "Confident"

    var id: String { rawValue }

    var instruction: String {
        switch self {
        case .professional:
            return "Rephrase it in a clear, professional tone suitable for work."
        case .casual:
            return "Rephrase it in a relaxed, casual tone, like texting a friend."
        case .friendly:
            return "Rephrase it in a warm, friendly tone."
        case .formal:
            return "Rephrase it in a formal tone suitable for official or business writing."
        case .polite:
            return "Rephrase it so it sounds polite, respectful and considerate, without changing what is being asked or said."
        case .shorter:
            return "Rephrase it as briefly as possible without losing meaning."
        case .expand:
            return "Expand it into a fuller, more detailed version, adding natural supporting detail and context while keeping the original meaning and facts. Do not invent specific facts, names, dates or numbers that were not implied."
        case .confident:
            return "Rephrase it in a confident, direct tone without sounding rude."
        }
    }
}

enum AIAction {
    case fixGrammar
    case rephrase(Tone)
    case formal
    case casual
    case polite
    case shorter
    case expand
    case hinglishToEnglish

    /// Short label used on the keyboard toolbar and in the host app.
    var title: String {
        switch self {
        case .fixGrammar: return "Grammar"
        case .rephrase: return "Rephrase"
        case .formal: return "Formal"
        case .casual: return "Casual"
        case .polite: return "Polite"
        case .shorter: return "Shorter"
        case .expand: return "Expand"
        case .hinglishToEnglish: return "Hinglish → English"
        }
    }

    var instruction: String {
        switch self {
        case .fixGrammar:
            return """
            Fix the grammar, spelling and punctuation. Keep the wording, \
            tone and meaning as close to the original as possible. \
            Only change what is actually wrong.
            """
        case .rephrase(let tone):
            return tone.instruction + " Also fix any grammar mistakes."
        case .formal:
            return Tone.formal.instruction + " Also fix any grammar mistakes."
        case .casual:
            return Tone.casual.instruction + " Also fix any grammar mistakes."
        case .polite:
            return Tone.polite.instruction + " Also fix any grammar mistakes."
        case .shorter:
            return Tone.shorter.instruction + " Also fix any grammar mistakes."
        case .expand:
            return Tone.expand.instruction + " Also fix any grammar mistakes."
        case .hinglishToEnglish:
            return """
            The text may be Hinglish: Hindi written in Roman script, \
            possibly mixed with English. Translate it into natural, \
            grammatically correct English, keeping the tone, names and \
            meaning. If the text is already entirely in English, just \
            fix its grammar instead.
            """
        }
    }
}

enum AIError: LocalizedError {
    case invalidEndpoint
    case missingAPIKey
    case missingModel
    case httpError(Int, String)
    case network(String)
    case emptyResponse
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "The AI endpoint URL looks invalid. Check it in the AcidKeyboard app."
        case .missingAPIKey:
            return "No API key yet. Open the AcidKeyboard app, paste your key, and tap Save."
        case .missingModel:
            return "No AI model set. Open the AcidKeyboard app and check the model name."
        case .httpError(let code, _):
            if code == 401 || code == 403 {
                return "The AI provider rejected the API key (HTTP \(code)). Check the key in the AcidKeyboard app."
            }
            if code == 404 {
                return "AI model or endpoint not found (HTTP 404). Check both in the AcidKeyboard app."
            }
            if code == 429 {
                return "AI rate limit hit. Wait a moment and try again."
            }
            if code >= 500 {
                return "The AI provider is having trouble (HTTP \(code)). Try again shortly."
            }
            return "AI request failed (HTTP \(code)). Check the app settings."
        case .network(let message):
            return message
        case .emptyResponse:
            return "The AI returned an empty response. Try again."
        case .decodingFailed:
            return "Could not read the AI response. Check the endpoint and model in the app."
        }
    }
}

/// Talks to any OpenAI-compatible `/chat/completions` endpoint.
struct AIRephraseService {
    var endpoint: String = SharedSettings.endpoint
    var model: String = SharedSettings.model
    var apiKey: String = SharedSettings.apiKey

    func process(text: String, action: AIAction) async throws -> String {
        let endpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpoint), let host = url.host,
              url.scheme == "https" || host == "localhost" || host == "127.0.0.1" else {
            throw AIError.invalidEndpoint
        }
        guard !model.isEmpty else { throw AIError.missingModel }
        // Known providers always need a key; fail fast with a clear
        // message instead of a confusing provider 401 on first run.
        // A custom proxy endpoint may legitimately need no key.
        let knownKeyHosts = ["api.openai.com", "generativelanguage.googleapis.com"]
        if apiKey.isEmpty && knownKeyHosts.contains(host) {
            throw AIError.missingAPIKey
        }

        let systemPrompt = """
        You are a writing assistant inside a keyboard. \(action.instruction)
        Preserve the original language unless the instruction asks you \
        to translate. Preserve names, numbers, links, \
        emojis and line breaks where they make sense.
        Reply with ONLY the resulting text: no quotes around it, no \
        explanation, no preamble like "Here is...".
        """

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        request.timeoutInterval = 25

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                throw AIError.network("No internet connection. Check your connection and try again.")
            case .timedOut:
                throw AIError.network("The AI took too long to reply. Try again.")
            case .cancelled:
                throw CancellationError()
            default:
                throw AIError.network("Could not reach the AI service. Try again.")
            }
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpError(http.statusCode, String(body.prefix(200)))
        }

        // Content is a plain string from OpenAI/Gemini, but some
        // OpenAI-compatible providers return an array of text parts.
        struct ChatResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: Content
                    enum Content: Decodable {
                        case text(String)
                        case parts([Part])
                        struct Part: Decodable { let text: String? }
                        init(from decoder: Decoder) throws {
                            let container = try decoder.singleValueContainer()
                            if let string = try? container.decode(String.self) {
                                self = .text(string)
                            } else {
                                self = .parts(try container.decode([Part].self))
                            }
                        }
                        var stringValue: String {
                            switch self {
                            case .text(let string): return string
                            case .parts(let parts):
                                return parts.compactMap(\.text).joined()
                            }
                        }
                    }
                }
                let message: Message
            }
            let choices: [Choice]
        }

        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let content = decoded.choices.first?.message.content.stringValue else {
            throw AIError.decodingFailed
        }

        let result = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw AIError.emptyResponse }
        return result
    }
}
