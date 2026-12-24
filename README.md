# LocalFlow

Private dictation for the Mac. Hold a key, speak, let go, and cleaned-up text appears at the cursor, in any app. "Um"s, repeats and corrections are taken out. Speech recognition and cleanup both run on your Mac, so nothing you say leaves it.

There is also a [LocalFlow keyboard for iPhone](https://github.com/SamuelMcClanahan/LocalFlow-iOS).

**You need** a Mac with Apple silicon (M1 or later), macOS 15 or later, and about 2.5 GB of free space.

## Install

1. Download [LocalFlow-mac.zip](https://github.com/SamuelMcClanahan/LocalFlow/releases/latest/download/LocalFlow-mac.zip), open it, and drag **LocalFlow** into your **Applications** folder.
2. Open LocalFlow. macOS says it can't check the app, because LocalFlow isn't registered with Apple. Click **Done**, not Move to Trash.
3. Open **System Settings → Privacy & Security**, scroll down to the message about LocalFlow, and click **Open Anyway**. You only do this once.
4. Click **Download** when LocalFlow asks. It fetches its two models, 1.5 GB, from Hugging Face. The icon in the menu bar shows the progress. After that, LocalFlow works offline.
5. Allow the **microphone** when macOS asks.
6. For **Accessibility**, click Open System Settings and switch LocalFlow on. It needs this to notice your dictation key and to paste the text.

## Use

- **Hold Left Option**, speak, and let go. Choose another key in the menu
- **Double-tap** the key for hands-free, then tap once to finish
- **Esc** cancels
- **Writing Style** in the menu goes from Casual (no capitals, little punctuation) through Relaxed to Formal (full sentences). You can give an app its own style, such as Formal in Mail
- **Edit Dictionary** in the menu teaches it your names and words. Common tech names such as Claude, Codex and DeepSeek are already in

### Edit text with your voice

This is off until you choose a key under **Editing Key** in the menu, such as Right Command. The first time, LocalFlow asks to download one more model (2.1 GB).

1. Select text in any app, up to 500 words or 4,000 characters.
2. Hold the editing key, say what to change, and let go. For example: "make this shorter", "turn this into a list", "make it more formal", "translate this to Spanish", "change Tuesday to Thursday".
3. The edited text replaces the selection, after a second or two for a few sentences and up to 20 seconds for 500 words. **⌘Z** brings the old text back, and **Esc** stops an edit that is still running.

If an edit fails, your text stays as it was. If you select something else or switch apps before it is done, LocalFlow leaves the result on the clipboard instead of pasting it in the wrong place. The last results are also under **Copy Recent** in the menu, which helps with text you can't change, such as a web page. Edits are pasted as plain text, so bold and links in the selection are lost.

The model is small, so read what it wrote. It is best at rewording, lists and corrections. In our tests with new texts, about one edit in five came out wrong: it can lose the point when it shortens, or add a detail to something longer, such as an email. After a translation, check the times and numbers.

### Microphone

LocalFlow records from the Mac's own microphone by default, even when AirPods are connected: they take seconds to switch to microphone mode and sound worse. Choose another under **Microphone** in the menu.

## If something goes wrong

- **The key does nothing:** open System Settings → Privacy & Security → Accessibility and switch LocalFlow off and on again.
- **The download stopped:** open the LocalFlow menu and choose **Try Again**. It keeps the files it already has.
- **It heard nothing:** check that the right microphone is chosen in the menu.
- **"Select some text first":** the app in front didn't hand over a selection. Password fields never do.

## Remove

Quit LocalFlow, then delete it from Applications along with the folder `~/Library/Application Support/LocalFlow`.

To remove only the editing model, choose **Off** under **Editing Key** and delete `Models/editing` in that folder.

## Privacy

LocalFlow uses the network only to download its models. Recordings and selected text are never saved, and the last 10 results are kept in memory only.

## How it works

| Path | What it does |
|---|---|
| `Sources/FlowCore` | Speech, cleanup and editing models, model download, names, writing styles, hotkey logic |
| `Sources/LocalFlow` | Menu bar app: keys, microphone, reading the selection, pasting, on-screen pill |
| `Sources/flow-cli` | Runs the models on audio files, text or the microphone (`--mic 5`), with timings |

Speech is [Fluid Speech Pro](https://huggingface.co/FluidVoice-Labs/fluid-speech-pro-coreml) on the Neural Engine and stays loaded. Cleanup is [Muesli Cleanup v15](https://huggingface.co/Muesli-HQ/qwen35-0.8b-muesli-cleanup-v15-mlx-8bit) on the GPU; it loads when you start talking and unloads after 5 idle minutes. Its answer is mostly your own words, so LocalFlow guesses them ahead and the model checks up to 24 at once (`CopyingGenerator.swift`), about 3 times faster with the same result. If cleanup fails or looks wrong, the raw transcript is pasted.

Editing is [Granite 4.1 3B](https://huggingface.co/mlx-community/granite-4.1-3b-4bit), also on the GPU. It loads while you say the change, uses about 2.2 GB, and unloads after 2 idle minutes. The app in front is asked for its selection; if it doesn't answer, LocalFlow presses ⌘C and puts your clipboard back, and does so again before pasting to check that the selection is still the same. To compare models, run `flow-cli --model <folder> --edits Tests/edits.txt`. Results on an M4 MacBook Pro, judged by hand:

| Model | Good edits | Median time | Memory | Download |
|---|---|---|---|---|
| **Granite 4.1 3B, 4-bit** | **13 of 15** | **1.2 s** | 2.2 GB | 2.1 GB |
| Qwen3.5 2B, 4/8-bit | 9 of 15 | 1.6 s | 1.8 GB | 1.6 GB |
| LFM3 1.7B, 4/8-bit | 9 of 15, but it adds its own thinking | 2.1 s | 1.4 GB | 1.4 GB |
| The cleanup model | 1 of 15 | 0.5 s | 1.0 GB | none |

Names are matched by sound (`Names.swift`). Clear cases such as "deep seek" are fixed by rule. For unclear ones, such as "cloud" for Claude, the cleanup model sees the possible name and decides from the sentence.

Each model file is pinned to one version and checksum in `ModelPackage.swift`. The models live in `~/Library/Application Support/LocalFlow/Models`.

## Build it yourself

Needs Xcode and its Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`).

    scripts/build-app.sh

This signs with a certificate named "LocalFlow Signing" if your keychain has one, or with `SIGN_IDENTITY` if you set it. Without a certificate, macOS asks for Accessibility again after each rebuild. `scripts/release.sh` makes the zip for other people.

To see what a new user sees, run the app with another data folder:

    LOCALFLOW_SUPPORT=/tmp/new-user build/LocalFlow.app/Contents/MacOS/LocalFlow

## License

[MIT](LICENSE). The models and libraries have their own licenses, listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
