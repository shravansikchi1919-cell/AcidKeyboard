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
    case httpError(Int, String)
    case emptyResponse
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "The AI endpoint URL looks invalid. Check it in the AcidKeyboard app."
        case .httpError(let code, let body):
            if code == 401 || code == 403 {
                return "The AI provider rejected the API key (HTTP \(code)). Check the key in the AcidKeyboard app."
            }
            return "AI request failed (HTTP \(code)). \(body)"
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
        guard let url = URL(string: endpoint), url.scheme == "https" || url.scheme == "http" else {
            throw AIError.invalidEndpoint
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
        if !apiKey.trimmingCharacters(in: .whitespaces).isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AIError.httpError(http.statusCode, String(body.prefix(200)))
        }

        struct ChatResponse: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }

        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let content = decoded.choices.first?.message.content else {
            throw AIError.decodingFailed
        }

        let result = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw AIError.emptyResponse }
        return result
    }
}
