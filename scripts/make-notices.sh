#!/bin/bash
# Writes THIRD_PARTY_NOTICES.md from the license files of the libraries in the app.
# Run after changing dependencies, once scripts/build-app.sh has fetched them.
set -euo pipefail
cd "$(dirname "$0")/.."
from=.build/xcode/SourcePackages/checkouts
mlx=$from/mlx-swift/Source/Cmlx
{
  cat <<'END'
# Third-party notices

## Models

LocalFlow downloads the first two when it first starts, and the third when editing is first turned on.
They are not part of the app.

- **Speech:** [Fluid Speech Pro by FluidVoice](https://huggingface.co/FluidVoice-Labs/fluid-speech-pro-coreml),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Built on NVIDIA Parakeet
  TDT 0.6B v3 and Moondream Parakeet Ultra. Used unchanged.
- **Cleanup:** [Qwen3.5 0.8B Muesli Cleanup v15](https://huggingface.co/Muesli-HQ/qwen35-0.8b-muesli-cleanup-v15-mlx-8bit)
  by Muesli, licensed under [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). Fine-tuned from
  Alibaba Cloud's Qwen3.5 0.8B. Used unchanged.
- **Editing:** [Granite 4.1 3B, 4-bit](https://huggingface.co/mlx-community/granite-4.1-3b-4bit), licensed under
  [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0). Converted by mlx-community from IBM's
  [Granite 4.1 3B](https://huggingface.co/ibm-granite/granite-4.1-3b). Used unchanged.

## Libraries

These are built into the app. Each license follows in full.
END
  add() { # <name> <file>...
    local name=$1; shift
    printf '\n### %s\n' "$name"
    for file in "$@"; do printf '\n```text\n'; cat "$file"; printf '\n```\n'; done
  }
  add "FluidAudio" $from/FluidAudio/LICENSE
  add "FluidAudio: cohere-metal" $from/FluidAudio/Sources/CohereV2Metal/LICENSE
  add "FluidAudio: fastcluster" $from/FluidAudio/ThirdPartyLicenses/fastcluster-LICENSE.md
  add "FluidAudio: VBx" $from/FluidAudio/ThirdPartyLicenses/vbx-LICENSE.md
  add "MLX Swift" $from/mlx-swift/LICENSE
  add "MLX" $mlx/mlx/LICENSE $mlx/mlx/ACKNOWLEDGMENTS.md
  add "MLX C" $mlx/mlx-c/LICENSE
  add "metal-cpp" $mlx/metal-cpp/LICENSE.txt
  add "fmt" $mlx/fmt/LICENSE
  add "JSON for Modern C++" $mlx/json/LICENSE.MIT
  add "MLX Swift LM" $from/mlx-swift-lm/LICENSE
  add "swift-transformers" $from/swift-transformers/LICENSE
  add "swift-jinja" $from/swift-jinja/LICENSE
  add "swift-huggingface" $from/swift-huggingface/LICENSE
  add "EventSource" $from/EventSource/LICENSE.md
  add "yyjson" $from/yyjson/LICENSE
  add "Swift ASN.1" $from/swift-asn1/NOTICE.txt $from/swift-asn1/LICENSE.txt
  add "Swift Collections" $from/swift-collections/LICENSE.txt
  add "Swift Crypto" $from/swift-crypto/NOTICE.txt $from/swift-crypto/LICENSE.txt
  add "Swift Numerics" $from/swift-numerics/LICENSE.txt
} > THIRD_PARTY_NOTICES.md
