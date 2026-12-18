# AcidKeyboard ⌨️✨

A real iPhone keyboard (iOS keyboard extension) that checks your
grammar and rephrases sentences with AI, right where you're typing —
WhatsApp, Instagram, Mail, anywhere.

**On the keyboard** (matching the AcidKeyboard Mobile app):
- **AI toolbar** (scroll sideways) — **Grammar, Rephrase, Formal,
  Casual, Polite, Shorter, Expand** and **Hinglish → English**.
  Each rewrites the current paragraph (or your selection) in place.
  Rephrase uses the default tone chosen in the host app
  (Professional, Casual, Friendly, Formal, Polite, Shorter, Expand
  or Confident).
- **Predictive suggestion strip** — dictionary completions, typo
  fixes (teh → the) and next-word suggestions, including some
  Hinglish words. Tap a suggestion to insert it.
- **Undo** — appears after a rewrite; restores your original text.
- **Themes** — Indigo Pro, Neon Gaming, Sunset and Mono Minimal.
  Pick one in the host app, or cycle with the 🎨 button on the
  keyboard; the choice is saved and shared via the App Group.
- Number row, QWERTY keys, shift with auto-capitalisation,
  **Caps Lock** (double-tap Shift), 123 symbol layer (including ₹),
  😀 emoji layer, long-press delete, and the 🌐 globe key to switch
  keyboards.

Text is sent to the AI provider **only when you tap an AI tool**,
and only the current paragraph or selection. Nothing is sent while
you type. Like all third-party keyboards, it is automatically
disabled in password fields.

---

## What you need

- A **Mac** with **Xcode 15 or newer** (free from the Mac App Store)
- Your **iPhone** and a cable (or Wi-Fi debugging)
- An **Apple ID** — a free account works for installing on your own
  phone (the app then needs re-signing every 7 days; a paid Apple
  Developer account, $99/yr, removes that limit)
- An **API key** for an OpenAI-compatible service
  (e.g. from platform.openai.com). A small model like `gpt-4o-mini`
  costs a fraction of a cent per rewrite.

## No Mac? Build in the cloud, sideload from Windows

You don't need a Mac of your own:

1. Create a free GitHub account and a new repository. Upload the
   **contents** of this folder to the repo root (so `project.yml`
   and `.github/` sit at the top level).
2. In the repo, open the **Actions** tab → **Build unsigned IPA** →
   **Run workflow**. A free macOS runner compiles the app and
   uploads an unsigned `.ipa` (about 5–10 minutes). Download the
   `AcidKeyboard-unsigned-ipa` artifact and unzip it.
3. On a Windows PC, install **AltStore** (altstore.io) — it signs
   the `.ipa` with your free Apple ID and installs it on your
   iPhone over USB/Wi-Fi. When AltStore asks about app extensions,
   choose to **keep** them: the keyboard *is* an extension, and the
   shared App Group is how it reads your API key. (Avoid Sideloadly
   for this app — with a free Apple ID it can strip the App Group,
   which breaks settings sharing between app and keyboard.)
4. Then follow "Turn it on" below.

Free Apple ID limits apply: the signature expires every **7 days**
(AltStore can auto-refresh over Wi-Fi while AltServer runs on the
PC), and you can have about **3 sideloaded apps** at once. A paid
Apple Developer account removes both limits and also unlocks
TestFlight.

## Build & install (with a Mac)

1. Install XcodeGen (generates the Xcode project from `project.yml`):
   ```sh
   brew install xcodegen
   ```
   No Homebrew? Get it from https://brew.sh first.
   (Alternative: create the project by hand in Xcode — see below.)

2. In this folder:
   ```sh
   xcodegen generate
   open AcidKeyboard.xcodeproj
   ```

3. In Xcode, select the **AcidKeyboardApp** target →
   **Signing & Capabilities** → choose your **Team** (your Apple ID).
   Do the same for the **KeyboardExtension** target.
   - If Xcode complains the bundle ID is taken, change
     `com.shravan.acidkeyboard` to something unique (e.g.
     `com.yourname.acidkeyboard`) in both targets, keep the keyboard's
     ID as `<app-id>.keyboard`, and update the App Group
     `group.com.shravan.acidkeyboard` to match in **both**
     `.entitlements` files and in `Shared/SharedSettings.swift`.
   - Make sure both targets show the **App Groups** capability with
     the same group ticked. Xcode may add it automatically from the
     entitlements files; if not, add it with **+ Capability**.

4. Plug in your iPhone, select it as the run destination, and press
   **▶ Run**. Trust the developer profile on the phone if prompted
   (Settings → General → VPN & Device Management).

## Turn it on

1. Open the **AcidKeyboard** app once and paste your **API key**
   (endpoint and model are pre-filled for OpenAI). Tap **Save**,
   then try the built-in test box to confirm the key works.
2. iPhone **Settings → General → Keyboard → Keyboards →
   Add New Keyboard… → AcidKeyboard**.
3. Tap **AcidKeyboard** in that list and turn on
   **Allow Full Access**. (Required for the keyboard to reach the
   AI service over the network — without it, typing works but the
   AI buttons can't connect.)
4. In any app, long-press the 🌐 globe key and choose AcidKeyboard.
   Type a sentence, tap **Grammar**, **Rephrase** or another AI
   tool in the toolbar. Done. To make it your everyday keyboard,
   move AcidKeyboard to the top of the Keyboards list in Settings;
   iOS still shows the system keyboard in password fields.

## Project layout

```
AcidKeyboard/
├── project.yml                  # XcodeGen spec (generates .xcodeproj)
├── AcidKeyboardApp/             # Host app: settings + test box
│   ├── AcidKeyboardApp.swift
│   ├── ContentView.swift
│   ├── Info.plist
│   └── AcidKeyboardApp.entitlements
├── KeyboardExtension/           # The keyboard itself
│   ├── KeyboardViewController.swift
│   ├── Info.plist               # RequestsOpenAccess = true
│   └── KeyboardExtension.entitlements
└── Shared/                      # Compiled into both targets
    ├── SharedSettings.swift     # App Group settings (endpoint/model/key/tone/theme)
    ├── KeyboardTheme.swift      # Theme choices shared by app + keyboard
    └── AIRephraseService.swift  # OpenAI-compatible chat client + AI actions
```

## Using a different AI provider

Anything that speaks the OpenAI chat-completions format works —
just change the endpoint and model in the app. For example, a local
proxy, Azure OpenAI behind a gateway, or another provider's
OpenAI-compatible URL. If your endpoint is your own backend that
injects the key server-side, leave the API key field empty.

## Security & privacy notes

- **Personal use:** the API key is stored in the App Group's
  UserDefaults so the extension can read it. Fine on your own phone;
  **do not ship this to the App Store as-is** — a key inside an app
  can be extracted. For a public release, put a small backend proxy
  between the keyboard and the AI provider and keep the key there.
- The keyboard only ever sends the paragraph/selection you ask it to
  fix, at the moment you tap the button.
- iOS blocks third-party keyboards in password/secure fields
  automatically.

## Limitations (v1)

- English QWERTY layout with a small built-in emoji layer; no
  swipe typing or long-press accent keys (use 🌐 to switch for
  those). Suggestions come from a small built-in dictionary, not
  iOS's learned autocorrect.
- Rewrites the paragraph **before the cursor** (or the selection).
  Text after the cursor is untouched.
- Needs an internet connection for the AI tools; typing, themes,
  emoji and suggestions work offline.
- Very long paragraphs may be truncated by the host app's
  `documentContextBeforeInput` limit — select the text first if a
  long rewrite misbehaves.

## Troubleshooting

| Problem | Fix |
|---|---|
| Keyboard doesn't appear in Settings | Run the app on the phone once from Xcode, then check Settings again. |
| "Enable Allow Full Access…" | Settings → General → Keyboard → Keyboards → AcidKeyboard → Allow Full Access. |
| "rejected the API key (HTTP 401)" | Re-paste the key in the app and tap Save; check the endpoint/model match your provider. |
| Signing errors in Xcode | Pick your Team on **both** targets; make bundle IDs unique; App Group must match in both entitlements + `SharedSettings.swift`. |
| App stops opening after ~7 days | Free Apple ID signing expired — re-run from Xcode, or join the paid developer program. |
| Nothing happens on Fix | Make sure there's text before the cursor in the same paragraph, or select the text first. |

## No XcodeGen? Create the project manually

1. Xcode → New Project → iOS App, name `AcidKeyboardApp`,
   SwiftUI lifecycle, bundle ID `com.shravan.acidkeyboard`.
2. File → New → Target → **Custom Keyboard Extension**, name
   `KeyboardExtension`, bundle ID `com.shravan.acidkeyboard.keyboard`.
   Tick "Include UI" **off** if asked; we build the UI in code.
3. Delete the template files Xcode generated in both targets, then
   drag in the files from this repo: `AcidKeyboardApp/` into the app
   target, `KeyboardExtension/` into the extension target, and
   `Shared/` into **both** targets (tick both in the import dialog).
4. Add the **App Groups** capability to both targets with group
   `group.com.shravan.acidkeyboard`.
5. In the extension's Info.plist set
   `NSExtension → NSExtensionAttributes → RequestsOpenAccess = YES`.
6. Run on your iPhone and follow "Turn it on" above.
