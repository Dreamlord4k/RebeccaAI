# Third-party local speech runtime

RebeccAI A1 bundles a local whisper.cpp runtime and the selected Russian
fine-tune for offline dictation. Nothing is sent to a network service.

| Component | Version | License | Source |
|---|---|---|---|
| whisper.cpp (`whisper-server`, `libwhisper`) | Installed Homebrew version; see `VERSIONS.txt` | MIT | https://github.com/ggml-org/whisper.cpp |
| ggml runtime | Installed Homebrew version; see `VERSIONS.txt` | MIT | https://github.com/ggml-org/ggml |
| libomp, when required by ggml | Installed Homebrew version; see `VERSIONS.txt` | Apache-2.0 with LLVM exceptions | https://openmp.llvm.org/ |
| `bond005/whisper-podlodka-turbo` q8_0 | GGML conversion | Apache-2.0 | https://huggingface.co/JoaoZaokk/whisper-podlodka-turbo-ggml |
| `coriollon/whisper-large-v3-turbo-russian` q8_0 (backup) | GGML conversion | Apache-2.0 | https://huggingface.co/baykart/whisper-large-v3-turbo-russian-q8_0-ggml |

Selected model SHA-256:
`4f790d4b6f402815e902d95146f67b083330ea6d4b6baf7d9873c2ea1f48d930`.

Full license texts are bundled next to this table:
`LICENSE.whisper.cpp.txt`, `LICENSE.ggml.txt`, optional `LICENSE.libomp.txt`,
and `LICENSE.apache-2.0.txt` for the model. Runtime versions are recorded at
build time because Homebrew can update its library ABI independently.
Backup model SHA-256:
`ad66043c436d919587fa96e3c2c1bcd9d1b8c9c0e81bb76531d38389a840deeb`.
