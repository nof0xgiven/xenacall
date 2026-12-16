<p align="center">
  <img src="Resources/AppIcon.iconset/icon_128x128@2x.png" width="88" alt="Xena app icon">
</p>
<h1 align="center">Xena</h1>
<p align="center"><strong>A meeting assistant for Apple Silicon Macs.</strong><br>
Get a short answer from your notes, documents and past calls right below the camera.</p>
<p align="center">
  <a href="#quick-start">Quick start</a> · <a href="#your-first-meeting">Meeting walkthrough</a> · <a href="#models-and-providers">Models</a> · <a href="#privacy-and-storage">Privacy</a> · <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/screenshots/island.png" width="530" alt="Xena’s camera island suggests agreeing on a date for legal review during a Northwind renewal call">
</p>

You’re on a renewal call. The customer needs legal approval, and you want to leave with a date. Xena can surface the review window from your notes and suggest what to ask next, without taking focus away from the call.

Xena is a native SwiftUI and AppKit app. Run transcription, suggestions, search and document vision on your Mac, or choose a separate provider for each. **Meeting detection offers to help. It doesn’t start recording.**

## Quick start

**Requirements:** Apple Silicon, macOS 14.4 or newer, and full Xcode with Swift 6.3+, Swift Build and the Metal toolchain. Tested with Xcode 27.3. This builds a local debug app, not a notarized release.

```bash
git clone https://github.com/nof0xgiven/xenacall.git
cd xenacall
./build.sh
open .build/debug/Xena.app
```

If `xcrun metal --version` reports a missing compiler, run `xcodebuild -downloadComponent MetalToolchain` and rebuild. Launch the `.app` bundle rather than the bare executable so macOS can read the permission descriptions.

1. **Set up audio.** Allow microphone access. For remote participants, enable system audio under **Settings → General → Audio** and grant the macOS permission when prompted.
2. **Choose models.** Click the model name under each feature during setup. Start with transcription, then add a text model for suggestions and an embedding model for context search. Finish downloads before the call.
3. **Try a meeting.** Press **⌘N** for an unscheduled call. No calendar connection is required. Get everyone’s permission before recording.

<details>
<summary><strong>Why does macOS ask for microphone or Keychain access again after rebuilding?</strong></summary>

Without a signing identity, the build script uses an ad hoc signature. Changing the binary can change how macOS identifies Xena, even after **Always Allow**.

In **Xcode → Settings → Accounts**, select your Apple account and team, then **Manage Certificates → + → Apple Development**. Rebuild with `./build.sh`. The script selects a single valid Apple Development identity automatically. If you have several, use `security find-identity -v -p codesigning` and set `XENA_SIGNING_IDENTITY` to the chosen certificate hash. Keep the same team and bundle identifier across builds.

If microphone access was denied, enable Xena under **System Settings → Privacy & Security → Microphone**.

</details>

## Your first meeting

### Before the call · Choose what Xena should know

Add files in **Documents**, then pick an event in **Meetings**. Give related meetings and documents the same context folder. Save a focus note for this call, such as *“Ask about the renewal timeline.”* **Save for later** keeps the plan on your Mac without changing the calendar event.

For preferences that apply to every call, use **Settings → General → About me**. A meeting’s focus takes priority over that profile.

<p align="center">
  <img src="docs/screenshots/preparation.png" width="47%" alt="Meeting preparation with a focus note and the Northwind folder selected">
  <img src="docs/screenshots/invitation.png" width="50%" alt="Camera island offering All context, Specific folder, Dismiss and Start recording">
</p>

| If you choose… | Xena can search… |
| --- | --- |
| **All context** | All indexed meetings and documents. |
| **Specific folder** | Completed calls in that folder, their linked documents and explicitly selected documents. An empty folder stays empty. |

**Automatic invitations:** Keep the main window open, even behind other apps. **Settings → Calendar** controls reminders and live call detection separately. Xena checks macOS audio activity flags for Zoom, Teams, Webex, Slack, FaceTime, Discord and supported browsers. Browsers need simultaneous input and output activity. A muted call can be missed, and an audio device check can trigger an invitation. Choose **Dismiss** to skip it.

<details>
<summary><strong>Connect a calendar</strong></summary>

Enable Apple Calendar during setup or in Settings. For direct Google Calendar access, copy `Secrets.xcconfig.example` to `Secrets.xcconfig`, supply your desktop OAuth configuration, rebuild and connect Google. The local file is ignored by Git, but the values are embedded in the built app. Don’t commit the file or distribute a bundle containing private credentials.

</details>

### During the call · Follow the conversation

Choose **Start recording**. The island sits below the notch or menu bar. Click its header to expand or collapse it, **Full answer** to read a longer response, or **Hide** to put it away. The main meeting window keeps the transcript and suggestions side by side.

![Northwind renewal call with a live transcript, speaker timestamps, a suggested follow-up and recording controls](docs/screenshots/meeting.png)

Xena checks new speech every **30 seconds** by default. It can also react to common English information requests as soon as the transcript segment is finalized. Adjust the interval or turn off **Answer questions as they come up** in **Settings → General → Live suggestions**. Extra requests can increase cloud usage.

For live suggestions, Xena uses the latest minute of conversation. It searches with the latest 20 seconds plus your focus, combines semantic matches with full-text document search, and can pass up to five excerpts to the selected text model.

### Check an answer against its source

**Context** opens retrieved passages. **Calculated** opens the inputs and formula for a supported table lookup or calculation. Here’s what happens when you ask for the average of three monthly closing prices:

<p align="center">
  <img src="docs/screenshots/calculation.png" width="51%" alt="The island reports an average closing price of $177.31 across September, October and November">
  <img src="docs/screenshots/source.png" width="46%" alt="Calculation source showing the three highlighted closing prices and the arithmetic used to average them">
</p>

Xena uses decimal arithmetic for supported totals, averages, changes, forecast variances and ratios from Markdown tables with a month or year in the first column. Ambiguous or unsupported requests go to the text model. **Check the source, period and units** before relying on an answer. Removing the underlying indexed material can make a saved passage unavailable.

### After the call · Ask a follow-up

Reopen a meeting to review its transcript and suggestions, or use **Chat** to ask across meetings, documents or both. Chat needs a text model and a working context search model.

<details>
<summary>See the Chat workspace</summary>

![Chat workspace with source filters, starter questions and conversation history](docs/screenshots/chat.png)

</details>

*Screenshots show native Xena views with example meeting and document data.*

## Models and providers

Use **Models → Download → Use** for local models, or **Settings → Providers → Active models** to change where each task runs. Apply changes before starting the next meeting.

| Task | Local option | What a remote provider may receive |
| --- | --- | --- |
| Transcription | Parakeet TDT v3 · MLX | Audio for transcription |
| Chat & live suggestions | Qwen3.5 4B · 4-bit | Prompts, recent transcript, profile, focus and retrieved passages |
| Context search | Qwen3 Embedding 0.6B | Search queries and text being indexed |
| Document vision | Qwen3 VL 4B · 4-bit | Images and scanned pages |

Use the same embedding model for meetings and documents. Re-index both after switching embedding models. Larger local models need room for weights **and** runtime memory alongside your video call. The optional Qwen4 35B A3B 4-bit download is about 31 GB and uses a pinned pre-release MLX revision.

<details>
<summary><strong>Connect a custom text model or local inference server</strong></summary>

<p align="center">
  <img src="docs/screenshots/provider.png" width="480" alt="Add provider form with base URL, API format, API key and Fetch models">
</p>

1. Open **Settings → Providers → Add provider**. Enter a name, API key and base URL, including any path prefix (for example `https://api.example.com/v1`). Bare hosts default to `/v1`. Use HTTPS, or HTTP on localhost.
2. Choose **OpenAI Responses** (`/responses`), **Anthropic Messages** (`/messages`) or **OpenAI Chat Completions** (`/chat/completions`). The endpoint must support streaming.
3. Select **Fetch models** to query `/models`, or enter the exact model ID and click **Add ID**. Successful discovery does not verify generation.
4. Select a model and **Save & use** for Chat and live suggestions, or **Save** without switching.

</details>

## Privacy and storage

- **Recording:** Ask participants for consent. Hiding the island doesn’t stop recording. It can appear in a screen share, so share a single window or hide the island before presenting.
- **Data:** Xena keeps its SQLite database, recordings, logs and downloaded models under `~/Library/Application Support/Xena/`. Focus notes and folder membership are local, not calendar edits.
- **Providers:** Choosing local transcription alone does not keep every task local. Review all four rows in **Active models** before handling sensitive content. Only use endpoints you trust.
- **Credentials:** API keys are stored in macOS Keychain. Provider details and fetched model lists are kept in preferences. Chat and meetings reuse in-memory connections, cleared on sleep or user switching and invalidated when you update or remove a key in Xena.

## Development

Xena is a fork of Gophy. It uses its own bundle identifier (`ai.xena.app`), Keychain namespace and data directory. Existing Gophy installations are not imported.

| Code | Responsibility |
| --- | --- |
| [Audio](Sources/Xena/Audio) · [Calendar](Sources/Xena/Calendar) | Capture, transcription pipeline, calendar sync and call detection |
| [Meeting](Sources/Xena/Meeting) · [Data](Sources/Xena/Data) | Session lifecycle, retrieval, source references, calculations and GRDB migrations |
| [Engines](Sources/Xena/Engines) · [Providers](Sources/Xena/Providers) · [Models](Sources/Xena/Models) | Local inference, provider routing and model downloads |
| [Views](Sources/Xena/Views) · [ViewModels](Sources/Xena/ViewModels) | Native workspace, onboarding and the camera island |

`Package.resolved` pins SwiftPM dependencies. [Package.swift](Package.swift) uses upstream MLX language and audio revisions rather than the legacy copies in `vendor/`. [CSQLiteVec](Sources/CSQLiteVec) bundles sqlite-vec for vector search.

Run the focused meeting, retrieval, model and provider tests from the repository root:

```bash
swift test --build-system swiftbuild --force-resolved-versions \
  --filter 'LiveAnswerTests|MeetingDetectionTests|ModelRegistryTests|VectorSearchServiceTests|SuggestionEngineTests|MeetingSessionControllerTests|CalendarSyncServiceTests|ProviderConnectionTests|MeetingPreferencesTests|KeychainServiceTests'
```
