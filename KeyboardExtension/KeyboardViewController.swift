import UIKit

/// AcidKeyboard: the complex keyboard from AcidKeyboard Mobile,
/// as a real iOS keyboard extension.
///
/// - AI toolbar (scroll sideways): Grammar, Rephrase, Formal,
///   Casual, Polite, Shorter, Expand, Hinglish → English. Each
///   rewrites the current paragraph (or selection) in place.
/// - Predictive suggestion strip: dictionary completions, typo
///   fixes and next-word suggestions. Tap to insert/replace.
/// - Number row, Caps Lock (double-tap Shift), symbol layer (123),
///   emoji layer, long-press delete, globe key.
/// - Themes (Indigo Pro / Neon Gaming / Sunset / Mono Minimal),
///   cycled with the 🎨 button and persisted via the App Group.
/// - Undo appears after a rewrite and restores the original.
///
/// Network access from a keyboard extension requires the user to
/// enable "Allow Full Access" (RequestsOpenAccess in Info.plist).
/// Text is only sent when the user taps an AI action.
final class KeyboardViewController: UIInputViewController {

    // MARK: - Types

    private enum Layer {
        case letters, symbols, emoji
    }

    private struct Palette {
        let background: UIColor
        let key: UIColor
        let special: UIColor
        let text: UIColor
        let accent: UIColor
    }

    // MARK: - State

    private var layer: Layer = .letters
    private var isShifted = true          // start capitalised
    private var isCapsLocked = false
    private var lastShiftTap: Date?
    private var isBusy = false
    private var lastOriginal: String?
    private var lastReplacement: String?
    private var currentSuggestions: [String] = []

    // MARK: - UI

    private let statusLabel = UILabel()
    private let undoButton = UIButton(type: .system)
    private let themeButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var aiButtons: [UIButton] = []
    private var suggestionButtons: [UIButton] = []
    private var letterButtons: [UIButton] = []
    private weak var shiftButton: UIButton?
    private weak var returnButton: UIButton?
    private var rowsStack: UIStackView!
    private var heightConstraint: NSLayoutConstraint?
    private var lastAppliedTheme: KeyboardTheme?
    private var aiTask: Task<Void, Never>?

    /// Toolbar actions, in the same order as AcidKeyboard Mobile.
    /// Rephrase uses the tone chosen in the host app / SharedSettings.
    private var aiActions: [(title: String, action: AIAction)] {
        [
            ("Grammar", .fixGrammar),
            ("Rephrase", .rephrase(SharedSettings.tone)),
            ("Formal", .formal),
            ("Casual", .casual),
            ("Polite", .polite),
            ("Shorter", .shorter),
            ("Expand", .expand),
            ("Hinglish → English", .hinglishToEnglish)
        ]
    }

    private let letterRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"]
    ]
    private let symbolRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
        [".", ",", "?", "!", "'", "#", "%", "*", "+", "="],
        ["₹", "€", "£", "_", "[", "]", "{", "}", "<", ">"]
    ]
    private let emojiRows: [[String]] = [
        ["😀", "😂", "🥰", "😎", "🤔", "😴", "🥳", "😭"],
        ["❤️", "🔥", "👍", "🙏", "👏", "🎉", "💯", "✨"],
        ["🍕", "☕", "🏏", "⚽", "🎵", "📸", "🚀", "🌙"]
    ]

    // MARK: - Theme

    private var palette: Palette {
        switch SharedSettings.theme {
        case .indigoPro:
            return Palette(
                background: rgb(0xE8, 0xEA, 0xF6),
                key: .white,
                special: rgb(0xC5, 0xCA, 0xE9),
                text: rgb(0x1A, 0x1A, 0x2E),
                accent: .systemIndigo)
        case .neonGaming:
            return Palette(
                background: rgb(0x0B, 0x10, 0x20),
                key: rgb(0x1A, 0x23, 0x40),
                special: rgb(0x12, 0x35, 0x24),
                text: rgb(0x7C, 0xFC, 0x9A),
                accent: rgb(0x00, 0x8A, 0x4C))
        case .sunset:
            return Palette(
                background: rgb(0xFF, 0xF3, 0xE6),
                key: .white,
                special: rgb(0xFF, 0xD6, 0xBA),
                text: rgb(0x7C, 0x2D, 0x12),
                accent: rgb(0xEA, 0x58, 0x0C))
        case .monoMinimal:
            return Palette(
                background: rgb(0x11, 0x11, 0x11),
                key: rgb(0x22, 0x22, 0x22),
                special: rgb(0x33, 0x33, 0x33),
                text: .white,
                accent: rgb(0x55, 0x55, 0x55))
        }
    }

    private func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255,
                blue: CGFloat(b) / 255, alpha: 1)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        refreshKeyLabels()
        updateSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Pick up theme/tone changes made in the host app.
        applyTheme()
        // Respect the field: no auto-capital in email/URL/code fields.
        if textDocumentProxy.autocapitalizationType == .none {
            isShifted = false
            isCapsLocked = false
            refreshKeyLabels()
        }
        updateReturnKey()
        updateSuggestions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Never let a repeat-delete or a late AI result act on
        // whatever field/app the user moved to.
        deleteTimer?.invalidate()
        deleteTimer = nil
        aiTask?.cancel()
        aiTask = nil
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // Shorter in landscape so the keyboard does not cover the
        // whole screen; full height in portrait.
        let target: CGFloat = view.bounds.width > view.bounds.height ? 262 : 352
        if let heightConstraint, abs(heightConstraint.constant - target) > 1 {
            heightConstraint.constant = target
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        // Auto-capitalise at the start of a sentence.
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if before.isEmpty || before.hasSuffix(". ") || before.hasSuffix("! ")
            || before.hasSuffix("? ") || before.hasSuffix("\n") {
            if !isShifted && !isCapsLocked {
                isShifted = true
                refreshKeyLabels()
            }
        }
        updateSuggestions()
    }

    // MARK: - Layout

    private func buildUI() {
        // Height: AI toolbar + suggestions + status + 5 key rows
        // (number row, 3 letter rows, bottom row).
        let height = NSLayoutConstraint(
            item: view!, attribute: .height, relatedBy: .equal,
            toItem: nil, attribute: .notAnAttribute,
            multiplier: 1, constant: 352)
        height.priority = .defaultHigh
        heightConstraint = height
        view.addConstraint(height)

        // Scrollable AI toolbar: 8 actions + Undo + theme + spinner.
        let toolbarStack = UIStackView()
        toolbarStack.axis = .horizontal
        toolbarStack.spacing = 6
        toolbarStack.alignment = .center
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false

        for (index, item) in aiActions.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.addTarget(self, action: #selector(aiButtonTapped(_:)), for: .touchUpInside)
            aiButtons.append(button)
            toolbarStack.addArrangedSubview(button)
        }
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        undoButton.isHidden = true
        toolbarStack.addArrangedSubview(undoButton)
        themeButton.addTarget(self, action: #selector(themeTapped), for: .touchUpInside)
        toolbarStack.addArrangedSubview(themeButton)
        spinner.hidesWhenStopped = true
        toolbarStack.addArrangedSubview(spinner)

        let toolbarScroll = UIScrollView()
        toolbarScroll.showsHorizontalScrollIndicator = false
        toolbarScroll.addSubview(toolbarStack)
        NSLayoutConstraint.activate([
            toolbarStack.leadingAnchor.constraint(equalTo: toolbarScroll.contentLayoutGuide.leadingAnchor),
            toolbarStack.trailingAnchor.constraint(equalTo: toolbarScroll.contentLayoutGuide.trailingAnchor),
            toolbarStack.topAnchor.constraint(equalTo: toolbarScroll.contentLayoutGuide.topAnchor),
            toolbarStack.bottomAnchor.constraint(equalTo: toolbarScroll.contentLayoutGuide.bottomAnchor),
            toolbarStack.heightAnchor.constraint(equalTo: toolbarScroll.frameLayoutGuide.heightAnchor)
        ])

        // Predictive suggestion strip: 3 tappable suggestions.
        let suggestionStack = UIStackView()
        suggestionStack.axis = .horizontal
        suggestionStack.spacing = 6
        suggestionStack.distribution = .fillEqually
        for index in 0..<3 {
            let button = UIButton(type: .system)
            button.tag = index
            button.titleLabel?.font = .systemFont(ofSize: 15)
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.layer.cornerRadius = 7
            button.addTarget(self, action: #selector(suggestionTapped(_:)), for: .touchUpInside)
            suggestionButtons.append(button)
            suggestionStack.addArrangedSubview(button)
        }

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.numberOfLines = 1
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.75
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.text = "Type, then tap Grammar, Rephrase or another AI tool."

        rowsStack = UIStackView()
        rowsStack.axis = .vertical
        rowsStack.spacing = 6
        rowsStack.distribution = .fillEqually

        let main = UIStackView(arrangedSubviews: [toolbarScroll, suggestionStack, statusLabel, rowsStack])
        main.axis = .vertical
        main.spacing = 5
        main.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(main)
        NSLayoutConstraint.activate([
            main.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            main.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            main.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            main.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            toolbarScroll.heightAnchor.constraint(equalToConstant: 38),
            suggestionStack.heightAnchor.constraint(equalToConstant: 32),
            statusLabel.heightAnchor.constraint(equalToConstant: 15)
        ])

        applyTheme()
    }

    /// Restyles everything for the persisted theme and rebuilds keys.
    private func applyTheme() {
        // Rebuilding ~50 key buttons on every appearance is wasteful
        // in a memory-limited extension; only restyle on a change.
        if lastAppliedTheme == SharedSettings.theme,
           rowsStack != nil, !rowsStack.arrangedSubviews.isEmpty {
            refreshKeyLabels()
            return
        }
        lastAppliedTheme = SharedSettings.theme
        let palette = self.palette
        view.backgroundColor = palette.background
        statusLabel.textColor = palette.text.withAlphaComponent(0.65)

        for (index, button) in aiButtons.enumerated() {
            styleAIButton(button, title: aiActions[index].title)
        }
        styleAIButton(undoButton, title: "Undo")
        styleAIButton(themeButton, title: "🎨 \(SharedSettings.theme.rawValue)")
        spinner.color = palette.text

        for button in suggestionButtons {
            button.backgroundColor = palette.key
            button.setTitleColor(palette.text, for: .normal)
        }

        rebuildRows()
        refreshKeyLabels()
    }

    private func styleAIButton(_ button: UIButton, title: String) {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseBackgroundColor = palette.accent
        config.baseForegroundColor = .white
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attrs in
            var attrs = attrs
            attrs.font = .systemFont(ofSize: 13, weight: .semibold)
            return attrs
        }
        button.configuration = config
    }

    private func rebuildRows() {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        letterButtons.removeAll()
        shiftButton = nil

        let rows: [[String]]
        switch layer {
        case .letters: rows = letterRows
        case .symbols: rows = symbolRows
        case .emoji: rows = emojiRows
        }

        for (index, row) in rows.enumerated() {
            let stack = UIStackView()
            stack.axis = .horizontal
            stack.spacing = 5
            stack.distribution = .fillEqually

            let isLastRow = index == rows.count - 1
            if isLastRow && layer == .letters {
                let shift = specialKey(title: "⇧", action: #selector(shiftTapped))
                shiftButton = shift
                stack.addArrangedSubview(shift)
            }
            for key in row { stack.addArrangedSubview(characterKey(key)) }
            if isLastRow {
                let delete = specialKey(title: "⌫", action: #selector(deleteTapped))
                let longPress = UILongPressGestureRecognizer(
                    target: self, action: #selector(deleteLongPressed(_:)))
                delete.addGestureRecognizer(longPress)
                stack.addArrangedSubview(delete)
            }
            rowsStack.addArrangedSubview(stack)
        }

        // Bottom row: 123/ABC, emoji, globe, space, return.
        let bottom = UIStackView()
        bottom.axis = .horizontal
        bottom.spacing = 5
        bottom.distribution = .fill

        bottom.addArrangedSubview(specialKey(
            title: layer == .letters ? "123" : "ABC",
            action: #selector(modeTapped)))
        bottom.addArrangedSubview(specialKey(
            title: layer == .emoji ? "ABC" : "😀",
            action: #selector(emojiTapped)))

        if needsInputModeSwitchKey {
            bottom.addArrangedSubview(specialKey(title: "🌐", action: #selector(globeTapped)))
        }

        let space = specialKey(title: "space", action: #selector(spaceTapped))
        space.backgroundColor = palette.key
        bottom.addArrangedSubview(space)
        space.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        let returnKey = specialKey(title: "return", action: #selector(returnTapped))
        returnButton = returnKey
        bottom.addArrangedSubview(returnKey)
        updateReturnKey()
        rowsStack.addArrangedSubview(bottom)
    }

    private func characterKey(_ character: String) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(character, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: layer == .emoji ? 22 : 19)
        button.setTitleColor(palette.text, for: .normal)
        button.backgroundColor = palette.key
        button.layer.cornerRadius = 6
        button.accessibilityLabel = character
        button.addTarget(self, action: #selector(characterTapped(_:)), for: .touchUpInside)
        if character.count == 1, let scalar = character.unicodeScalars.first,
           CharacterSet.lowercaseLetters.contains(scalar) {
            letterButtons.append(button)
        }
        return button
    }

    private func specialKey(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15)
        button.setTitleColor(palette.text, for: .normal)
        button.backgroundColor = palette.special
        button.layer.cornerRadius = 6
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func refreshKeyLabels() {
        let upper = (isShifted || isCapsLocked) && layer == .letters
        for button in letterButtons {
            guard let label = button.accessibilityLabel else { continue }
            button.setTitle(upper ? label.uppercased() : label, for: .normal)
        }
        if let shiftButton {
            shiftButton.setTitle(isCapsLocked ? "⇪" : "⇧", for: .normal)
            shiftButton.backgroundColor = (isShifted || isCapsLocked)
                ? palette.accent : palette.special
            shiftButton.setTitleColor(
                (isShifted || isCapsLocked) ? .white : palette.text, for: .normal)
        }
    }

    private func updateReturnKey() {
        guard let returnButton else { return }
        let title: String
        switch textDocumentProxy.returnKeyType {
        case .search: title = "search"
        case .go: title = "go"
        case .send: title = "send"
        case .done: title = "done"
        case .next: title = "next"
        case .join: title = "join"
        case .route: title = "route"
        case .emergencyCall: title = "call"
        default: title = "return"
        }
        returnButton.setTitle(title, for: .normal)
    }

    // MARK: - Typing actions

    @objc private func characterTapped(_ sender: UIButton) {
        guard let character = sender.accessibilityLabel else { return }
        let isLetter = character.count == 1
            && character.unicodeScalars.first.map {
                CharacterSet.lowercaseLetters.contains($0)
            } == true
        let text = (isLetter && (isShifted || isCapsLocked))
            ? character.uppercased() : character
        textDocumentProxy.insertText(text)
        if isLetter && isShifted && !isCapsLocked {
            isShifted = false
            refreshKeyLabels()
        }
        UIDevice.current.playInputClick()
        scheduleSuggestionUpdate()
    }

    @objc private func shiftTapped() {
        let now = Date()
        if isCapsLocked {
            isCapsLocked = false
            isShifted = false
            lastShiftTap = nil
        } else if let last = lastShiftTap, now.timeIntervalSince(last) < 0.35 {
            // Double-tap Shift = Caps Lock.
            isCapsLocked = true
            isShifted = true
            lastShiftTap = nil
            setStatus("Caps Lock on. Tap Shift to turn it off.")
        } else {
            isShifted.toggle()
            lastShiftTap = now
        }
        refreshKeyLabels()
    }

    @objc private func deleteTapped() {
        textDocumentProxy.deleteBackward()
        scheduleSuggestionUpdate()
    }

    private var deleteTimer: Timer?
    @objc private func deleteLongPressed(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.textDocumentProxy.deleteBackward()
            }
        case .ended, .cancelled, .failed:
            deleteTimer?.invalidate()
            deleteTimer = nil
            scheduleSuggestionUpdate()
        default:
            break
        }
    }

    @objc private func spaceTapped() {
        // Double-space after a word ends the sentence, like the
        // system keyboard: "hello  " becomes "hello. ".
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        if before.hasSuffix(" ") {
            let trimmed = before.dropLast()
            if let last = trimmed.last, last.isLetter || last.isNumber {
                textDocumentProxy.deleteBackward()
                textDocumentProxy.insertText(". ")
                if !isCapsLocked {
                    isShifted = true
                    refreshKeyLabels()
                }
                scheduleSuggestionUpdate()
                return
            }
        }
        textDocumentProxy.insertText(" ")
        scheduleSuggestionUpdate()
    }

    @objc private func returnTapped() {
        textDocumentProxy.insertText("\n")
        scheduleSuggestionUpdate()
    }

    @objc private func globeTapped() { advanceToNextInputMode() }

    @objc private func modeTapped() {
        layer = layer == .letters ? .symbols : .letters
        rebuildRows()
        refreshKeyLabels()
    }

    @objc private func emojiTapped() {
        layer = layer == .emoji ? .letters : .emoji
        rebuildRows()
        refreshKeyLabels()
    }

    @objc private func themeTapped() {
        SharedSettings.theme = SharedSettings.theme.next
        applyTheme()
        setStatus("Theme: \(SharedSettings.theme.rawValue)")
    }

    // MARK: - Predictive suggestions

    /// documentContextBeforeInput can lag a beat behind insertText,
    /// so refresh suggestions on the next run-loop pass.
    private func scheduleSuggestionUpdate() {
        DispatchQueue.main.async { [weak self] in
            self?.updateSuggestions()
        }
    }

    /// The partial word immediately before the cursor, if any.
    private func currentPartialWord() -> String {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var word = ""
        for character in before.reversed() {
            if character.isLetter || character == "'" {
                word = String(character) + word
            } else {
                break
            }
        }
        return word
    }

    private func updateSuggestions() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let partial = currentPartialWord()
        var suggestions: [String] = []

        if partial.isEmpty {
            // Start of text, or just after a space: predict next word.
            let words = before.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if let last = words.last, let next = Self.nextWords[last] {
                suggestions = next
            } else if words.isEmpty {
                suggestions = ["Hello", "Thank you", "Please"]
            } else {
                suggestions = ["the", "and", "please"]
            }
        } else {
            let lower = partial.lowercased()
            if let correction = Self.typoCorrections[lower] {
                suggestions.append(correction)
            }
            for word in Self.dictionary
            where word.hasPrefix(lower) && word != lower && suggestions.count < 3 {
                if !suggestions.contains(word) {
                    suggestions.append(word)
                }
            }
            for suffix in ["s", "ing", "ed"] where suggestions.count < 3 {
                suggestions.append(lower + suffix)
            }
            // Match the capitalisation the user started with, or
            // the Shift state at the start of a sentence.
            if (partial.first?.isUppercase ?? false) || isShifted || isCapsLocked {
                suggestions = suggestions.map {
                    $0.prefix(1).uppercased() + $0.dropFirst()
                }
            }
        }

        currentSuggestions = Array(suggestions.prefix(3))
        for (index, button) in suggestionButtons.enumerated() {
            if index < currentSuggestions.count {
                button.setTitle(currentSuggestions[index], for: .normal)
                button.isHidden = false
            } else {
                button.setTitle(nil, for: .normal)
                button.isHidden = true
            }
        }
    }

    @objc private func suggestionTapped(_ sender: UIButton) {
        guard sender.tag < currentSuggestions.count else { return }
        let suggestion = currentSuggestions[sender.tag]
        let partial = currentPartialWord()
        if !partial.isEmpty {
            for _ in 0..<partial.count {
                textDocumentProxy.deleteBackward()
            }
        }
        textDocumentProxy.insertText(suggestion + " ")
        if isShifted && !isCapsLocked {
            isShifted = false
            refreshKeyLabels()
        }
        UIDevice.current.playInputClick()
        scheduleSuggestionUpdate()
    }

    private static let typoCorrections: [String: String] = [
        "teh": "the", "recieve": "receive", "adress": "address",
        "seperate": "separate", "occured": "occurred", "definately": "definitely",
        "tomorow": "tomorrow", "tommorow": "tomorrow", "goverment": "government",
        "enviroment": "environment", "accomodate": "accommodate",
        "wierd": "weird", "freind": "friend", "thier": "their",
        "withing": "within", "becuase": "because", "realy": "really",
        "verry": "very", "happend": "happened", "untill": "until",
        "wich": "which", "thats": "that's", "dont": "don't",
        "cant": "can't", "wont": "won't", "im": "I'm"
    ]

    private static let nextWords: [String: [String]] = [
        "i": ["am", "will", "have"],
        "thank": ["you", "you so much", "you very much"],
        "thanks": ["a lot", "for your help", "so much"],
        "please": ["let me know", "find", "share"],
        "good": ["morning", "evening", "night"],
        "see": ["you soon", "you tomorrow", "you later"],
        "will": ["call you", "send it", "check"],
        "going": ["to", "home", "out"],
        "want": ["to", "you", "it"],
        "need": ["to", "your help", "it"],
        "happy": ["birthday", "to help", "new year"],
        "kal": ["milte hain", "baat karte hain", "jana hai"],
        "mujhe": ["chahiye", "jana hai", "nahi pata"]
    ]

    private static let dictionary: [String] = [
        "the", "and", "you", "that", "with", "this", "will", "your",
        "from", "they", "know", "want", "been", "good", "much", "some",
        "time", "very", "when", "come", "here", "just", "like", "long",
        "make", "many", "more", "only", "over", "such", "take", "than",
        "them", "well", "were", "what", "work", "also", "back", "call",
        "each", "feel", "help", "high", "kind", "last", "look", "made",
        "most", "move", "need", "next", "open", "part", "play", "read",
        "real", "right", "same", "seem", "show", "side", "talk", "tell",
        "turn", "week", "went", "where", "which", "while", "world",
        "would", "write", "year", "about", "after", "again", "being",
        "below", "between", "could", "every", "first", "found", "great",
        "house", "large", "learn", "never", "other", "place", "point",
        "small", "sound", "still", "study", "there", "these", "thing",
        "think", "three", "water", "white", "thank", "thanks", "please",
        "tomorrow", "meeting", "office", "project", "message", "morning",
        "evening", "available", "important", "because", "however",
        "therefore", "regards", "hello", "sorry", "today", "tonight",
        "people", "family", "friend", "friends", "school", "college",
        "market", "money", "phone", "number", "address", "details",
        "question", "answer", "problem", "solution", "support", "service",
        "kal", "aaj", "mujhe", "mera", "meri", "nahi", "kyun", "kya",
        "kaise", "jana", "aana", "karna", "chahiye", "bahut", "accha",
        "theek", "abhi", "baad", "pehle", "saath", "dost", "ghar",
        "kaam", "samay", "waqt", "bhai", "yaar", "milte", "karte"
    ]

    // MARK: - AI actions

    @objc private func aiButtonTapped(_ sender: UIButton) {
        let actions = aiActions
        guard sender.tag < actions.count else { return }
        runAI(action: actions[sender.tag].action)
    }

    /// The text to rewrite: the selection if there is one, otherwise
    /// the current paragraph before the cursor.
    private func targetText() -> (text: String, deleteCount: Int, isSelection: Bool, paragraph: String)? {
        if let selected = textDocumentProxy.selectedText,
           !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (selected, 0, true, selected)
        }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        // Only rewrite the last paragraph, not the whole document.
        let paragraph: String
        if let range = before.range(of: "\n", options: .backwards) {
            paragraph = String(before[range.upperBound...])
        } else {
            paragraph = before
        }
        let trimmed = paragraph.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // Delete exactly the paragraph (including its leading spaces),
        // so the replacement lands in the same place.
        return (trimmed, paragraph.count, false, paragraph)
    }

    private func runAI(action: AIAction) {
        guard !isBusy else { return }

        guard hasFullAccess else {
            setStatus("Enable Allow Full Access for AcidKeyboard in Settings to use AI.")
            return
        }
        guard let target = targetText() else {
            setStatus("Type something first, then tap an AI tool.")
            return
        }

        setBusy(true)
        setStatus("\(action.title): working on it…")

        aiTask = Task { @MainActor in
            do {
                let result = try await AIRephraseService().process(text: target.text, action: action)
                // The user may have typed or moved the cursor while
                // waiting. Only replace if the exact original text
                // is still where we left it — never delete blindly.
                let stillCurrent: Bool
                if target.isSelection {
                    stillCurrent = textDocumentProxy.selectedText == target.text
                } else {
                    let before = textDocumentProxy.documentContextBeforeInput ?? ""
                    stillCurrent = before.hasSuffix(target.paragraph)
                }
                guard stillCurrent else {
                    setStatus("Text changed while working, so I left it untouched. Tap the AI tool again.")
                    setBusy(false)
                    scheduleSuggestionUpdate()
                    return
                }
                if result == target.text {
                    setStatus("Already looks good — no changes needed.")
                } else if target.isSelection {
                    textDocumentProxy.insertText(result)
                    lastOriginal = target.text
                    lastReplacement = result
                    undoButton.isHidden = false
                    setStatus("Done. Tap Undo to restore the original.")
                } else {
                    // Preserve the paragraph's leading/trailing spaces.
                    let leading = String(target.paragraph.prefix { $0 == " " })
                    let trailing = String(target.paragraph.reversed().prefix { $0 == " " })
                    let replacement = leading + result + trailing
                    for _ in 0..<target.deleteCount {
                        textDocumentProxy.deleteBackward()
                    }
                    textDocumentProxy.insertText(replacement)
                    lastOriginal = target.paragraph
                    lastReplacement = replacement
                    undoButton.isHidden = false
                    setStatus("Done. Tap Undo to restore the original.")
                }
            } catch is CancellationError {
                // Keyboard was dismissed; do nothing.
            } catch {
                setStatus((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            setBusy(false)
            scheduleSuggestionUpdate()
        }
    }

    @objc private func undoTapped() {
        guard let original = lastOriginal, let replacement = lastReplacement else { return }
        // Only undo if the replacement is still right before the
        // cursor; otherwise we would delete the user's newer text.
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard before.hasSuffix(replacement) else {
            setStatus("Place the cursor right after the rewritten text to undo.")
            return
        }
        for _ in 0..<replacement.count {
            textDocumentProxy.deleteBackward()
        }
        textDocumentProxy.insertText(original)
        lastOriginal = nil
        lastReplacement = nil
        undoButton.isHidden = true
        setStatus("Restored your original text.")
        scheduleSuggestionUpdate()
    }

    private func setBusy(_ busy: Bool) {
        isBusy = busy
        for button in aiButtons {
            button.isEnabled = !busy
        }
        undoButton.isEnabled = !busy
        if busy { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    private func setStatus(_ message: String) {
        statusLabel.text = message
    }
}

// Lets the keyboard make the standard key click sound.
extension KeyboardViewController: UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
