# LocalFlow

Private dictation for the Mac. Hold a key, speak, let go, and cleaned-up text is pasted at the cursor. Everything runs on this Mac.

- **Hold Left Option** to dictate, or choose any modifier or function key in the menu
- **Double-tap** for hands-free, then tap once to finish
- **Esc** cancels

## Parts

| Path | What it does |
|---|---|
| `Sources/FlowCore` | Speech model, cleanup model, dictionary, hotkey logic |
| `Sources/LocalFlow` | Menu bar app: keys, microphone, pasting, on-screen pill |
| `Sources/flow-cli` | Runs both models on audio files, with timings |

Speech is [Fluid Speech Pro](https://huggingface.co/FluidVoice-Labs/fluid-speech-pro-coreml) on the Neural Engine and stays loaded. Cleanup is [Muesli Qwen 0.8B v15](https://huggingface.co/Muesli-HQ/qwen35-0.8b-muesli-cleanup-v15-mlx-8bit) on the GPU; it loads when you start talking and unloads after 5 idle minutes. If cleanup fails or looks wrong, the raw transcript is pasted.

Models live in `~/Library/Application Support/LocalFlow/Models` (`fluid-parakeet-pro-coreml` and `cleanup`). The app never downloads anything. Recordings are never saved, and the last 10 dictations are kept in memory only.

## Build

Needs Xcode and its Metal toolchain (`xcodebuild -downloadComponent MetalToolchain`).

    scripts/build-app.sh

The build is ad-hoc signed, so macOS asks for Accessibility again after each rebuild. Set `SIGN_IDENTITY` to a signing certificate to avoid that.
