<p align="center"><img src="docs/pet.png" width="145" alt="SAND waving"></p>

# SAND

I’m Aryan. I started SAND as a hobby project because I wanted to see a tiny character walk across my Mac, jump on a browser icon and type a web address. Getting him to land in the right spot turned out to be only half the challenge. The other half was knowing when a page was ready for him to act.

SAND lives on your desktop. Drag SAND to a corner of your screen, click to ask a question, or give him a task. He can perch on a window, tumble when it moves, or put on headphones when music starts.

[**Download for Apple silicon**](https://github.com/thegr8Arin/SAND/releases/latest) · [Build from source](#build-from-source) · [Report a bug](https://github.com/thegr8Arin/SAND/issues)

![SAND perching on a simulated window, falling and getting back up](docs/motion.gif)

### Desktop controls

| Ask a question | Compose, voice and menu |
| --- | --- |
| <img src="docs/chat.png" width="302" alt="Ask SAND text field"> | <img src="docs/strip.png" width="122" alt="Pet controls"> |

## Install

Requires an **Apple silicon Mac running macOS 14 or later**. The first public build is an unsigned preview. The installer is unsigned and the app is signed locally without Apple notarization. macOS may block it, especially on managed devices. Only use software you trust. You can inspect the source and build it yourself.

1. In [Releases](https://github.com/thegr8Arin/SAND/releases/latest), download the **.pkg** installer. Alternatively, download the app **.zip**, unzip it, and move SAND.app to Applications. Choose one method. GitHub’s source archives contain the project files.
2. Quit any running copy from SAND’s menu bar icon. Run the installer if you chose the package, then open **Applications → SAND**.
3. Look for the white star-shaped pet and the menu bar icon. Click the pet or pencil to type. Drag to reposition. The waveform toggles spoken replies and the chevron opens the menu.

To check a download, run `shasum -a 256` followed by a space and the downloaded file’s path in Terminal. Compare the result with `SHA256SUMS` on the same release page. The checksum checks file integrity.

## First task

Try **Open Netflix** or **Open Calculator and press 7**. Basic app and site commands work without an AI key.

For animated browser control, choose Safari or Google Chrome in **Settings → Actions**, keep its icon visible in the Dock, and enable **Animate supported actions**. Choose **Permission guide** from SAND’s menu, click **Open Accessibility**, then drag the yellow SAND.app tile into the list and switch it on. You can also use **+** in **System Settings → Privacy & Security → Accessibility** and choose SAND from Applications.

Accessibility lets SAND inspect controls and operate apps. Chat and opening direct links work without it. SAND does not need microphone or screen recording access.

| Mode | Behavior |
| --- | --- |
| Automatic | Starts routine commands you name, waits for page changes and follows matching controls. This is the default. |
| Ask first | Shows a preview. Turn off **Continue routine navigation** to review individual steps. |
| Allow familiar sites | Opens built-in sites directly and asks about other requests. |
| Chat only | Disables desktop commands. |

**Stop a running task** by clicking, scrolling, pressing a key or choosing Stop in the menu bar. If a site requires a password or profile PIN, enter it directly in the original window, then choose **Resume task**. Never paste credentials into chat.

## Set up AI

1. Open **Settings → AI** and choose a provider. Gemini uses its native Interactions endpoint. Compatible Chat Completions servers and an independently running local Ollama server are also supported.
2. Check the endpoint, choose a model and supply your own key if needed. For Gemini, **List Gemini models** shows the models available to your account.
3. Choose **Test connection**, then **Save & use**. A test or chat may incur provider charges. Keys are stored in macOS Keychain. Switching profiles clears the current conversation.

Ask a question, or try a longer request such as “Open Netflix, choose my profile River, search for Bluebird and play it.” Substitute your own profile and a title available in your region. SAND checks the active window and chooses controls from the page. If it needs AI help, **Allow for this task** permits sharing the request, progress, search and filtered control labels with the selected provider. Labels can contain personal information. Leave the provider toggle under **Actions** off to decide each time. The scan excludes screenshots and form values from the AI request.

## Other features

- **Settings → Pet** controls size, speed, reactions, motion and keyboard shortcuts. Use **Preview reaction** to try the poses. Media detection is approximate.
- **Draft an email** to review and edit it locally. Open it in Gmail to finish there. Optional in-app sending requires a separate Google Desktop OAuth client with Gmail API access and user consent under **Settings → Gmail**.
- **Run shortcut** followed by the exact name starts an installed Apple Shortcut after review. Check its actions before approving.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Pet is missing | Use the menu bar icon and choose **Show SAND** or **Bring here**. |
| Access still shows as off | Restart SAND. After an update, remove the old SAND entry in Accessibility and add the installed app again. |
| Browser opens without the Dock jump | Use **Actions → Highlight browser targets**. When the icon moves or cannot be verified, Automatic can launch the browser directly. |
| Task pauses | Check **Actions → Last action**. A hidden control, ambiguous result, sign-in, site change or slow page can require help. SAND cannot operate every app or site. |
| Chat fails | Check the model, endpoint, key and provider quota. For local models, check that the server is running. |

To uninstall, disconnect Gmail, remove any saved keys and turn off login launch in Settings. Quit the pet, remove its Accessibility grant and move SAND.app to Trash.

## How I built it

I wrote the app in Swift. My favorite part was making the character react to a moving window. When the ledge disappears, SAND drops, bounces and stands up again.

| Area | Tools and techniques |
| --- | --- |
| Desktop UI | SwiftUI for the controls and settings, AppKit for transparent floating panels |
| Animation | Core Animation timing, sprite sheets, gaze tracking and movement curves |
| App control | macOS Accessibility, Core Graphics, hit testing and focus checks |
| AI and audio | URLSession, streamed responses, Keychain and AVFoundation speech synthesis |
| Testing | XCTest and a Python loopback server for simulated provider responses |
| Packaging | Swift Package Manager, Bash, pkgbuild and productbuild |

## Build from source

Use a recent Xcode with the macOS SDK, Swift Package Manager and Python 3. Open `Package.swift` in Xcode or run these commands on Apple silicon.

```sh
git clone https://github.com/thegr8Arin/SAND.git
cd SAND
swift build
python3 scripts/test-provider.py
./scripts/package-local.sh
python3 scripts/verify-package.py
```

The test harness uses a loopback server with synthetic responses. No API credentials are needed. The package script creates `dist/SAND-local.pkg` and its checksum. The verification script expands the package, checks the app signature and validates the artwork and license files. Add `--installed` to compare it with the copy in Applications.

## Contributing and license

Include the macOS version, browser, expected behavior and steps to reproduce when reporting a problem. Remove personal information and credentials from logs. Run the test harness before submitting a pull request.

SAND’s original code and pet artwork are available under the [MIT License](LICENSE). The browser input adapter uses work from [OsmoDive](https://github.com/shreyvaughn/osmodive). See the [third-party licenses and notices](ThirdParty/OsmoDive).
