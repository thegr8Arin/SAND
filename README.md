<h1 align="center"><img src="docs/sand.png" width="100%" alt="SAND, a little white star jumping out of a Mac window"></h1>

<p align="center">
  <strong>A desktop pet for macOS who can answer questions and help you use your Mac.</strong>
</p>
<p align="center">
  <a href="https://github.com/thegr8Arin/SAND/releases/latest"><strong>Download for Apple silicon</strong></a> &nbsp;·&nbsp;
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="#set-up-ai">Set up AI</a> &nbsp;·&nbsp;
  <a href="#build-from-source">Build from source</a>
</p>

I’m [Aryan](https://github.com/thegr8Arin). I started SAND as a hobby project with one scene in mind. I’d type “Open Netflix” and a little star would walk over to Safari, jump on the Dock icon and type the address himself.

My favorite part is what he does when I leave him alone. He finds a window to sit on and starts swinging his feet. Move the window out from under him and he tumbles, bounces and picks himself back up.

<p align="center">
  <img src="docs/motion.gif" width="420" alt="Animation preview on a simulated desktop. SAND falls from a moving window, gets up and settles down for a nap.">
</p>

## Install

<img src="scripts/Installer/Parcel.png" align="right" width="136" alt="SAND carrying the yellow installer parcel">

You’ll need **macOS 14 or later on Apple silicon**. You can try the pet and open apps or websites without an AI key.

1. Quit any running copy from SAND’s menu bar icon.
2. Download the **.pkg** from the [latest release](https://github.com/thegr8Arin/SAND/releases/latest) and follow the installer. If you prefer a manual install, choose the **macOS-arm64.zip** file and move the extracted `SAND.app` into Applications.
3. Open **Applications → SAND**. Look for the white star and drag him wherever you like.
4. Click him, type **Open Calculator** and press Return.

> **Unsigned preview**
>
> The installer is unsigned. The app has an ad hoc signature and no Apple notarization. macOS may block either download. Only proceed if you trust the source. See [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445) or [build from source](#build-from-source).

<details>
<summary>Check a download</summary>

In Terminal, type `shasum -a 256` followed by a space. Drag the downloaded package or ZIP into Terminal and press Return. Compare the result with the matching filename in `SHA256SUMS` on that release. If the values differ, discard the download.

</details>

## Meet SAND

| Click the pet or the pencil to type | Use the controls under his feet |
| :---: | :---: |
| <img src="docs/chat.png" width="302" alt="Ask SAND text field"> | <img src="docs/strip.png" width="122" alt="Pencil, waveform and menu controls"> |

The waveform toggles spoken replies. The chevron or a right-click opens SAND’s menu. Try **Preview reaction → Headphones** or **Fall and stand up**. In **Settings → Pet**, adjust his size, travel speed and reactions, or turn on **Reduce motion**. Window and media detection can be approximate.

| Pet settings | Desktop actions |
| :---: | :---: |
| <img src="docs/settings.png" width="390" alt="Pet settings with the Jump preview, size, speed and reaction toggles"> | <img src="docs/actions.png" width="390" alt="Actions settings showing Automatic mode, the sharing switch and browser check"> |

## Animate a browser task

1. Open **Settings → Actions**. Choose Safari or Google Chrome, keep its icon visible in the Dock and turn on **Animate supported actions**.
2. Choose **Permission guide** in SAND’s menu, then **Open Accessibility**. Drag the yellow **SAND.app** tile into the list and switch it on. You can also use **+** in **System Settings → Privacy & Security → Accessibility** and select SAND from Applications.
3. Try **Highlight browser targets**. It shows where SAND sees the Dock icon and address bar without clicking or typing.
4. Ask **Open Netflix**. When SAND can locate the targets, he walks to the Dock, jumps on the browser and types the address. If the icon moves or is hidden, he may open the browser directly.

Accessibility lets SAND inspect controls and operate apps. You can still chat and open links without it. SAND doesn’t need microphone or screen recording access.

| Mode | What happens |
| --- | --- |
| **Automatic** (default) | Starts routine commands you name, waits for the page to change and follows matching controls. |
| **Ask first** | Shows a preview. Turn off **Continue routine navigation** in the preview to review individual steps. |
| **Allow familiar sites** | Opens built-in sites directly and asks about other requests. |
| **Chat only** | Disables desktop commands. |

**To stop a running task**, click, scroll, press a key or choose **Stop** from the menu bar. If a site asks for a password or profile PIN, enter it in the site itself and choose **Resume task** when available. Keep credentials out of chat.

## Set up AI

1. Open **Settings → AI → Add provider**. Choose a preset or enter a compatible Chat Completions endpoint. Gemini uses the Interactions API. For Ollama, start your local server first.
2. Check the server address and model ID. Enter your own API key if the provider requires one. For Gemini, **List Gemini models** shows the choices available to your account.
3. Choose **Test connection**, then **Save & use**. SAND stores keys in macOS Keychain. Saving a profile clears the current conversation. Your provider may charge for tests and requests.

<p align="center">
  <img src="docs/permissions.png" width="245" alt="The native Accessibility guide, with the draggable yellow SAND.app tile">
  <img src="docs/ai.png" width="523" alt="Gemini setup showing the base URL, model picker, empty API key field and Test connection button">
</p>

Start with a question like “Why does the Moon look bigger near the horizon?” Then try a task with several steps.

> Open Netflix, choose my profile River, search for Bluebird and play it.

Replace the profile and title with your own. The small label above SAND shows when he’s thinking, checking controls, trying again or typing. SAND checks the active window after each step. In native apps he can inspect toolbar controls, menu commands and whether a field is focused or empty. If a target disappears or the provider repeats a step, SAND can request a different approach. He stops at a time or step limit and avoids retrying an uncertain write. A sign-in screen, two similar results or an app that hides its controls can interrupt a task. Shortcuts and destinations proposed by AI still require review.

**What leaves your Mac**

Chat sends your messages to the provider you choose. For navigation, **Allow for this task** lets SAND share the request, progress, search terms and filtered control labels, menu names and focus or empty states. Labels can contain personal information. Leave **Let … plan from control labels** off in Actions to decide each time. SAND excludes screenshots and form values from the navigation request.

### Three more things to try

- **Open Notes, add a new note and write a poem about the first rain.** SAND asks your AI provider for the text, looks for a New command in the app and checks the new editor before inserting it. If the app hides the editor, SAND can show the draft in chat.
- **Draft an email** and edit it locally. Choose **Open in Gmail** to finish in the browser. Optional sending inside SAND requires your own Google Desktop OAuth client with Gmail API access and a separate sign-in under **Settings → Gmail**. Review the draft before sending.
- **Run shortcut** followed by the exact name of an installed Apple Shortcut. Check what the shortcut does before approving it.

## Updates

Starting with **0.5.1**, the packaged app checks the latest GitHub release about every six hours while it’s running. Choose **Install Update** to download, verify and restart SAND, or postpone the update. You can also choose **Check for Updates** from the menu or turn automatic checks off under **Settings → General**. macOS may ask for permission to replace the app.

If you have an older build, install this release manually once. Future updates use [Sparkle](https://sparkle-project.org/) to check the signatures of both the release feed and the app archive. These update signatures are separate from Apple notarization.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| The pet is missing | Choose **Show SAND** or **Bring here** from the menu bar. |
| Accessibility stays off | Quit SAND, remove the old entry with **−** and add the current app again. Reopen SAND. |
| A task pauses | Check **Settings → Actions → Last action**. Bring the original window to the front, resolve any sign-in prompt and resume. |
| The app opens but nothing gets typed | Check Accessibility and **Test connection**. For writing, ask for a *new* document. SAND needs a supported New command and an empty, focused editor it can verify. |
| Chat fails | Check your key, endpoint, model access and quota. For local models, check that the server is running. |
| An update fails | Quit and reopen the installed copy in Applications. If necessary, download the latest release manually. |

To uninstall, disconnect Gmail and remove saved keys in **AI → Manage profile**. Turn off **Open at login** in General, quit SAND, remove its Accessibility grant and move the app to Trash.

## How I built it

The little jump onto the Dock taught me a lot about timing. The icon can move while SAND is in the air, especially with magnification on. I check the target again when he lands. I ran into the same problem on the web, where a button can move as the page loads. That led me to check the active window and the control again just before sending input.

| What I worked on | Languages, tools and techniques |
| --- | --- |
| [Desktop pet](SAND/Pet) | Swift, AppKit transparent panels, Core Graphics, sprite animation, easing curves and collision detection |
| [Settings](SAND/Settings) | SwiftUI, native controls, live animation previews, macOS login items and global shortcuts |
| [Desktop tasks](SAND/Actions) | macOS Accessibility, focus checks, hit testing, cancellation and reading changes between actions |
| [Chat](SAND/Chat) | Swift concurrency, URLSession, streamed JSON, Keychain and AVFoundation speech synthesis |
| [Tests](SANDTests) | XCTest, simulated windows, a virtual clock and a Python loopback server for provider responses |
| [Distribution](scripts) | Swift Package Manager, Bash, Python, XML, RTF, pkgbuild, productbuild and Sparkle |

## Build from source

Use a recent Xcode with the macOS SDK, Swift Package Manager and Python 3.9 or later. Open `Package.swift` in Xcode or run these commands on Apple silicon.

```sh
git clone https://github.com/thegr8Arin/SAND.git
cd SAND
swift build
python3 scripts/test-provider.py
./scripts/package-local.sh
python3 scripts/verify-package.py
```

The tests use synthetic responses and need no provider credentials. The package script produces `dist/SAND-local.pkg` and its checksum. The verifier checks the installer pages, artwork, app signature, embedded framework and notices. Use `--installed` to compare the package with an installed copy.

## Contributing and license

[Report a bug](https://github.com/thegr8Arin/SAND/issues) with your macOS version, browser, expected result and steps to reproduce. Remove personal information and credentials from screenshots and logs. Run the test harness before submitting a pull request. Maintainers can follow the [release guide](docs/releases.md).

SAND’s original code and pet artwork are available under the [MIT License](LICENSE). The browser input adapter uses work from [OsmoDive](https://github.com/shreyvaughn/osmodive). See the [OsmoDive notices](ThirdParty/OsmoDive) and [Sparkle license](ThirdParty/Sparkle/LICENSE).

<p align="center"><img src="docs/pet.png" width="82" alt="SAND waving goodbye"></p>
