---
title: "Concepts and tunable parameters in LM Studio"
type: Article
slug: concepts-and-tunable-parameters-in-lm-studio
summary: "What each LM Studio setting does, read through one worked example: Gemma 4 E2B in GGUF at Q4_K_M on an integrated GPU."
created: 2026-12-24
updated: 2026-12-24
status: stable
tags: [article, llm, slm, local-inference, quantization, kv-cache]
sources: [gemma-4-model-card, lmstudio-labels, llama-server-docs, vulkanised-coopmat]
relations:
  - type: related-to
    target: /pages/workflows/ai-workload-onboarding.md
  - type: related-to
    target: /pages/workflows/capacity-planning.md
---


> What each LM Studio setting does, read through one worked example: Gemma 4 E2B in GGUF at Q4_K_M on an integrated GPU.

> **Note.** Labels, defaults and screen layout are LM Studio's own (Linux desktop build, December 2026); the worked example is the instruction-tuned Gemma 4 E2B file. Descriptions of memory assume an integrated GPU, where "VRAM" is a budget inside system RAM.

## What this covers

The LM Studio screens look long because they expose nearly every flag of the inference engine underneath. Four groups explain almost all of it: the **runtime** (which binary does the arithmetic), the **hardware** view (what it runs on), the **model card** (what the file is), then **load settings** (how the file is held in memory) and **inference settings** (how the next token is chosen). The settings map onto `llama-server` flags such as `--ctx-checkpoints` and `--kv-unified`,[^llama-server-docs] and the setting descriptions below follow LM Studio's own label strings.[^lmstudio-labels]

The worked example is Gemma 4 E2B: 2.3 billion effective parameters out of 5.1 billion total, 35 layers, 262K vocabulary, 128K context and a 512-token sliding window.[^gemma-4-model-card]

## The runtime, the hardware and the model file

### Runtime: the engine binaries

![LM Studio runtime screen: GGUF engine set to Vulkan llama.cpp 2.90.0, extension packs, and the engine list with CUDA marked Not Compatible](assets/runtime.png)

`GGUF → Vulkan llama.cpp` is the engine that will execute the model. llama.cpp is the reference C/C++ implementation for GGUF files; the Vulkan build dispatches matrix multiplies to a GPU through the Vulkan compute API.[^llama-server-docs]

| Item | Meaning |
|---|---|
| Auto-update Runtime Extension Packs | Companion binaries update with the app |
| Runtime updates channel: Stable | Release track for engines |
| CPU llama.cpp | Pure-CPU build; fallback or CPU benchmark |
| Vulkan llama.cpp | GPU build for Intel, AMD and any Vulkan-capable device |
| Harmony | Parser and renderer for OpenAI's harmony chat format (gpt-oss models) |
| Office Document Processor | Converts `.docx` and `.pptx` attachments into text |
| CUDA llama.cpp: Not Compatible | NVIDIA-only engine; the hardware survey finds no NVIDIA GPU, which is correct on an Intel machine |

Vulkan and CUDA occupy the same slot in the stack: both expose kernels that run matrix multiplies on GPU cores. CUDA is NVIDIA's proprietary platform with `cuBLAS` for matrix math. Vulkan is a cross-vendor graphics API whose compute shaders are also written by the engine author, which is why llama.cpp ships its own shader set and uses the cooperative-matrix extensions where the driver offers them. On an RTX 4070, NVIDIA's own measurements go from roughly 8 TFLOPS for a scalar Vulkan matmul to about 97 TFLOPS with cooperative matrix 2, against a tensor-core peak near 116 TFLOPS.[^vulkanised-coopmat]

### Hardware: RAM and "VRAM" are one pool

![LM Studio hardware screen: CPU x86_64 AVX2, RAM 30.85 GB, VRAM 23.14 GB, one Intel GPU detected with Vulkan, guardrails set to Relaxed](assets/hardware.png)

On an integrated GPU there is no separate GPU memory: the 23.14 GB "VRAM" budget is carved out of the same RAM. **RAM + VRAM is not additive**, and the Resource Monitor's RAM + VRAM figure is a sum of both columns, so the two columns must never be added to plan a load.

- **CPU flags:** x86_64, AVX2, AVX. Lunar Lake-class CPUs dropped AVX-512, so the engine uses AVX2 kernels.
- **Offload KV Cache to GPU Memory (on):** keeps the attention cache in GPU-visible memory. On shared-memory hardware this avoids CPU attention and buffer copies rather than saving physical RAM.
- **Model loading guardrails (Relaxed):** before loading, LM Studio estimates weights plus KV cache plus compute buffers and compares against available memory. OFF, Relaxed, Balanced and Strict select how much headroom is reserved; Relaxed applies mild precautions.

### Model information: reading the GGUF card

![LM Studio model information panel: google/gemma-4-e2b, gemma-4-E2B-it-Q4_K_M.gguf, format GGUF, quantization Q4_K_M, arch gemma4, capabilities Vision, Tool use, Reasoning, size 4.41 GB](assets/model-info.png)

| Field | Reading |
|---|---|
| `google/gemma-4-e2b` | Google DeepMind Gemma 4, E2B size, Apache 2.0 |
| `gemma-4-E2B-it-Q4_K_M.gguf` | `it` marks the instruction-tuned variant; the rest is the quantization level |
| Format GGUF | The single-file container llama.cpp loads: tensor data plus metadata (architecture hyperparameters, tokenizer, chat template) |
| Quantization Q4_K_M | 4-bit block quantization with k-quants (blocks sharing a scale), with the `M` variant keeping a few sensitive tensors at higher bit-width |
| Arch gemma4 | The architecture identifier the engine dispatches on |
| Capabilities | Vision, tool use, reasoning |
| Size on disk 4.41 GB | File size; see the memory note below |

Two size facts matter. The `E` stands for *effective*: E2B is 2.3B effective out of 5.1B total, because per-layer embedding tables are large but only looked up, never multiplied.[^gemma-4-model-card] Gemma's own Q4_0 memory figure for a text-only build is 2.9 GB; the 4.41 GB file includes the vision encoder (~150M) and audio encoder (~300M) plus higher-precision embeddings.[^gemma-4-model-card]

## Load settings: how the file is held in memory

### Context and offload

![LM Studio load panel: Context Length 131072, GPU Offload 35, CPU Thread Pool Size 3, Evaluation Batch Size 2048](assets/load-context-and-offload.png)

| Setting | Value | Meaning |
|---|---|---|
| Context Length | 131072 | 128K tokens, the E2B maximum.[^gemma-4-model-card] The main memory dial: the Key-Value (KV) cache grows with it |
| GPU Offload | 35 | Layers on GPU. The model has 35 layers, so this is a full offload. On an integrated GPU, partial offload still copies activations between buffers |
| CPU Thread Pool Size | 3 | Threads for CPU-side work (tokenisation, sampling, CPU layers). With full offload the CPU is mostly idle |
| Evaluation Batch Size | 2048 | Prompt tokens scheduled per chunk during prefill. Larger reads prompts faster and uses more scratch memory |

Gemma 4 E2B interleaves local sliding-window attention (512 tokens) with full global attention, and the last layer is always global.[^gemma-4-model-card] That hybrid design is why the next panel carries **Context Checkpoints**: sliding-window layers cannot simply rewind their state, so editing or regenerating needs a saved snapshot.[^llama-server-docs]

### Advanced load settings

![LM Studio advanced load panel: physical batch 512, max concurrent predictions 4, unified KV cache on, context checkpoints 32, RoPE auto, flash attention auto, K and V cache quantization off](assets/load-advanced.png)

| Setting | Meaning |
|---|---|
| Physical Batch Size: 512 | Sub-chunk of the evaluation batch executed at once; smaller lowers peak memory. First number to reduce if a load fails |
| Max Concurrent Predictions: 4 | Parallel slots for split view or API requests |
| Unified KV Cache: on | All slots share one 131072-token pool; turning it off gives each slot its own pool and multiplies KV memory |
| Context Checkpoints: 32 | Snapshots of context state per slot so edits and regenerations resume instead of reprocessing; the engine default is 32.[^llama-server-docs] Lower values save RAM on sliding-window models |
| Reasoning Budget Message | Text injected before the end-of-thinking tag when a thinking budget runs out |
| RoPE Frequency Base / Scale: Auto | Rotary Position Embedding controls; Auto uses the values stored in the file, and overrides can degrade quality |
| Model Load Mode / On-Demand Tensor Loading: Auto | How weights move from disk into memory (map or read; all at once or lazily) |
| Seed: Random | Fix it for reproducible runs |
| Speculative Decoding: Off | A small draft model proposes tokens that the main model verifies in one pass; needs a compatible draft file |
| Chat Template | The Jinja2 template from the file's metadata that turns messages into a prompt |
| Flash Attention: Auto | Fused attention kernel; less memory, usually faster, required before V-cache quantization |
| K / V Cache Quantization Type: off | Store cache keys and values at fewer bits (experimental) |
| llama.cpp Arguments Override | Raw engine flags for anything the UI lacks |

## Inference settings: how the next token is chosen

### System prompt, thinking, temperature

![LM Studio inference panel: system prompt box, Enable Thinking on, Reasoning Budget unrestricted, Temperature 1](assets/inference-system-prompt.png)

| Setting | Meaning |
|---|---|
| System Prompt | Gemma 4 added native support for the system role, so this maps cleanly.[^gemma-4-model-card] |
| Enable Thinking: on | Uses the model's reasoning mode; all Gemma 4 checkpoints have configurable thinking.[^gemma-4-model-card] |
| Reasoning Budget: Unrestricted | Cap on thinking tokens: off for no cap, 0 to end thinking immediately, N for a budget |
| Temperature: 1 | Logits divided by the temperature before sampling |

### Limits, sampling and structured output

![LM Studio inference sampling panel: context overflow Truncate Middle, Top K 64, Repeat Penalty 1, Top P 0.95, Min P 0.05, Structured Output off](assets/inference-sampling.png)

| Setting | Meaning |
|---|---|
| Limit Response Length (off) | Maximum output tokens; off means until a stop string or a full context |
| Context Overflow: Truncate Middle | What happens when the conversation exceeds 131072 tokens: the start and newest turns are kept, the middle is dropped. Fine for chat, risky when the dropped span is a pasted document |
| Stop Strings | Literal strings that halt generation |
| Reasoning Parsing | Splits the thinking section from the answer so the UI can collapse it |
| Top K 64 / Top P 0.95 / Min P 0.05 | Filters before sampling: keep the 64 most likely tokens, keep the most likely set reaching cumulative probability 0.95, drop anything below 0.05 times the top token's probability |
| Repeat Penalty: 1 | 1.0 means no penalty; the box is checked and the penalty is off. Values above 1 penalise tokens already seen |
| Presence Penalty (off) | One-off penalty for tokens already present |
| Structured Output (off) | Constrained decoding (JSON schema or grammar) |

### Settings that moved under Load

![LM Studio panel noting that speculative decoding, prompt template and additional stop strings now live in the Load tab for llama.cpp engines](assets/inference-moved-settings.png)

Speculative decoding, the prompt template and additional stop strings now live under **Load** for llama.cpp engines; the Inference screen only points there.

## What to change first

1. **GPU Offload at maximum** (all layers). On shared-memory graphics this avoids moving activations between buffers.
2. **Context Length is the memory dial**, not model size. Drop to 32K when conversations are short; the load is faster and the KV cache smaller.
3. **Flash Attention on, Context Checkpoints at 8** when memory is tight or long contexts are edited often.
4. **Decode speed is bandwidth bound**: tokens per second is roughly memory bandwidth divided by bytes read per token. E2B reads its effective weights, which is why a 4.41 GB file can generate faster than its size suggests. Measure with the Resource Monitor rather than assuming.

Related in the platform-engineering topic: serving a local model through a shared platform path ([ai-workload-onboarding](../workflows/ai-workload-onboarding.md)) and sizing accelerator memory as a capacity decision ([capacity-planning](../workflows/capacity-planning.md)).

## Open questions

- How LM Studio computes its memory estimate for the guardrail levels is not documented in the sources read.
- Whether Q8 or Q4 KV-cache quantization measurably changes Gemma 4 E2B quality at long context: no published evaluation found.
- Throughput of the Vulkan path against Intel's SYCL path on the same integrated GPU: not measured here.

## Sources

[^gemma-4-model-card]: Gemma Team, Google DeepMind, "Gemma 4 model card", <https://gemma.ai/models/gemma-4/model-card/>. Retrieved 2026-12-24 (primary).
[^lmstudio-labels]: LM Studio, "Localization strings (en/config.json)", <https://github.com/lmstudio-ai/localization/blob/main/en/config.json>. Retrieved 2026-12-24 (primary).
[^llama-server-docs]: ggml-org/llama.cpp, "llama-server documentation (tools/server)", <https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md>. Retrieved 2026-12-24 (primary).
[^vulkanised-coopmat]: J. Bolz, NVIDIA, "Machine Learning in Vulkan with Cooperative Matrix 2", Vulkanised 2025, <https://www.vulkan.org/user/pages/09.events/vulkanised-2025/T47-Jeff-Bolz-NVIDIA.pdf>. Retrieved 2026-12-24 (primary).

## Related pages

- `related-to` → [ai-workload-onboarding](../workflows/ai-workload-onboarding.md)
- `related-to` → [capacity-planning](../workflows/capacity-planning.md)
