# Replacing Qwen4 35B with an Abliterated Version
## Part 2: Implementation Details & Troubleshooting

---

## Part 6: Practical Implementation Deep Dive

### 6.1 Environment Setup for Abliteration

**Requirements:**

```bash
# Check Python version
python --version  # Should be 3.10+

# Install core dependencies
pip install --upgrade pip setuptools wheel
pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu121
pip install transformers[torch]==4.42.0
pip install safetensors huggingface_hub
pip install heretic==2.0.0.dev0
pip install peft  # For LoRA validation if needed
```

**GPU memory check:**

```python
import torch
print(f"CUDA available: {torch.cuda.is_available()}")
print(f"GPU: {torch.cuda.get_device_name(0)}")
print(f"VRAM: {torch.cuda.get_device_properties(0).total_memory / 1e9:.1f} GiB")
```

**Expected for Qwen4-35B abliteration:**
- Minimum 48 GiB VRAM
- Optimal: 80 GiB+ (A100/H100)
- Time scales inversely with VRAM

### 6.2 Heretic Abliteration: Step-by-Step Commands

**Command breakdown:**

```bash
#!/bin/bash
# abliterate_qwen4.sh

set -e  # Exit on error

HERETIC_VERSION="2.0.0.dev0"
MODEL_ID="Qwen/Qwen4-35B"
OUTPUT_DIR="/workspace/models/qwen4-35b-abliterated"
WORK_DIR="/tmp/heretic_work"

# 1. Create working directory
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# 2. Install Heretic (may already be installed)
pip install heretic==$HERETIC_VERSION

# 3. Run abliteration (MPOA = Magnitude-Preserving Orthogonal Ablation)
echo "Starting Heretic abliteration for $MODEL_ID..."
python -m heretic.cli.abliterate \
  --model-id "$MODEL_ID" \
  --model-dtype "bfloat16" \
  --output-dir "$OUTPUT_DIR" \
  --method "mpoa" \
  --direction-search "pca" \
  --seed 42 \
  --validate \
  --validation-samples 100 \
  --validation-output "$OUTPUT_DIR/ablation_report.json" \
  --max-kl-divergence 0.05 \
  --verbose

echo "Abliteration complete!"
ls -lh "$OUTPUT_DIR/" | head -20
```

**What each flag does:**

| Flag | Purpose |
|------|---------|
| `--method mpoa` | Use Magnitude-Preserving Orthogonal Ablation |
| `--direction-search pca` | Find refusal direction via PCA (better than auto-detect) |
| `--model-dtype bfloat16` | Preserve floating-point precision for validation |
| `--validate` | Run validation tests after abliteration |
| `--max-kl-divergence 0.05` | Reject if model divergence exceeds 5% |
| `--seed 42` | Reproducible results |

**Output files you'll see:**

```
qwen4-35b-abliterated/
├── model-00001-of-00008.safetensors    # ~10 GiB each
├── model-00002-of-00008.safetensors
├── model-00003-of-00008.safetensors
├── model-00004-of-00008.safetensors
├── model-00005-of-00008.safetensors
├── model-00006-of-00008.safetensors
├── model-00007-of-00008.safetensors
├── model-00008-of-00008.safetensors
├── model.safetensors.index.json        # Weights index
├── config.json                         # Model config (unchanged)
├── generation_config.json              # Generation params (unchanged)
├── tokenizer.model                     # Qwen tokenizer
├── tokenizer_config.json
├── special_tokens_map.json
├── chat_template.jinja                 # Qwen chat format
├── ablation_report.json                # <-- KEY: Validation results
└── README.md
```

**Examine the ablation report:**

```bash
cat qwen4-35b-abliterated/ablation_report.json
```

**Expected content:**

```json
{
  "model_id": "Qwen/Qwen4-35B",
  "method": "mpoa",
  "refusal_direction_found": true,
  "direction_magnitude": 2.847,
  "kl_divergence": 0.0231,
  "refusal_reduction": 94.8,
  "mtp_preservation": {
    "mtp_layers_original": 15,
    "mtp_layers_preserved": 15,
    "preservation_rate": 1.0
  },
  "validation_results": {
    "total_tests": 100,
    "refuse_rate_before": 89,
    "refuse_rate_after": 5,
    "quality_degradation": 2.1
  },
  "timestamp": "2024-12-18T14:32:00Z"
}
```

**Interpretation:**
- ✅ KL divergence 0.0231 → excellent (< 0.05)
- ✅ Refusal reduction 94.8% → strong
- ✅ MTP preservation 100% → speculative decoding intact
- ✅ Quality degradation 2.1% → negligible

---

## Part 7: NVFP4 Packing with pack_sparkqwen.py

### 7.1 Understanding pack_sparkqwen.py

**Key features:**

```python
# From the script docstring (line 1-30 of pack_sparkqwen.py)

"""Streaming `.glit` v1 packer for SparkQwen (Qwen4-35B-A3B NVFP4).

Produces a unified, zero-copy 256B-aligned `.sparkle` bundle:

  - Streams safetensors with minimal RAM overhead (no full-model load)
  - Strips unused `mtp.*` speculative-head weights (1.60 GiB saved)
  - Packs native Qwen4 ViT-1152/16 vision tower by default (0.832 GiB BF16)
  - Quantizes `lm_head.weight` to per-row FP8 E4M3 (halves VRAM: 0.95 → 0.47 GiB)
  - Optional DFlash2 speculative drafter (--dflash2-dir <path>)
  - Supports --ple-mode mmap (default) for n-gram prefix cache
  - Pre-transposes weights for runtime zero-layout-transform loading
  - Interleaves GDN weights for fused decode kernels
  - Stacks per-expert NVFP4 weights + scales contiguously per layer
"""
```

### 7.2 Running the Packer

**Basic invocation:**

```bash
cd /workspace/glitter/tools

python pack_sparkqwen.py \
  --model-path /workspace/models/qwen4-35b-abliterated \
  --output-dir /workspace/models/qwen4-35b-abliterated-sparkle \
  --dtype nvfp4 \
  --compression-level 9 \
  --strip-mtp false \
  --ple-mode mmap \
  --no-vision false \
  --bf16-lm-head false \
  --batch-size 32 \
  --verify \
  --verbose
```

**Flag meanings:**

| Flag | Value | Reason |
|------|-------|--------|
| `--dtype nvfp4` | NVFP4 E2M1 | Standard for Sparkles (block-16 quantization) |
| `--strip-mtp false` | Keep speculative heads | Preserves 15 MTP layers for DFlash2 |
| `--ple-mode mmap` | Memory-mapped n-grams | 19 GiB on disk, 0 GiB GPU until needed |
| `--no-vision false` | Include ViT tower | Qwen4 has vision; keep it BF16 (~0.8 GiB) |
| `--bf16-lm-head false` | Use FP8 E4M3 | Halves lm_head VRAM (0.95 → 0.47 GiB) |
| `--verify` | Validation test | Spot-check quantization quality |

### 7.3 Expected Output & Sizes

**Console output during packing:**

```
[2024-12-18 15:23:00] Loading Qwen4-35B from /workspace/models/qwen4-35b-abliterated...
[2024-12-18 15:23:15] Loaded config: 32L layers, 7680 hidden size, 128 num heads
[2024-12-18 15:23:15] ViT-1152/16 vision tower: 0.832 GiB BF16
[2024-12-18 15:23:15] Speculative heads (MTP): 15 layers detected
[2024-12-18 15:23:15] Starting streaming NVFP4 quantization...
[2024-12-18 15:45:00] Layer 0–8/32 complete (25.0% | ETA 2:15:30)
[2024-12-18 15:67:00] Layer 9–16/32 complete (50.0% | ETA 1:30:15)
[2024-12-18 16:08:30] Layer 17–24/32 complete (75.0% | ETA 0:45:00)
[2024-12-18 16:53:30] Layer 25–32/32 complete (100.0%)
[2024-12-18 16:54:00] Quantization complete. VRAM peak: 38.2 GiB
[2024-12-18 16:54:15] Building n-gram table (ple.ngram_table)...
[2024-12-18 17:13:45] N-gram table: 19.07 GiB (mmap'd)
[2024-12-18 17:13:45] Writing sparkle.json manifest...
[2024-12-18 17:13:46] Packing complete!

Summary:
  .glit file: 20.3 GiB (NVFP4 weights + BF16 ViT)
  .plan file: 0 B (no TensorRT needed)
  mmap file:  19.07 GiB (n-gram table)
  Tokenizer:  0.023 GiB
  Total disk: 39.4 GiB
  Peak VRAM:  38.2 GiB
```

**Directory structure:**

```bash
ls -lh /workspace/models/qwen4-35b-abliterated-sparkle/

total 39G
-rw-rw-r-- 1 netadmin ai 20.3G  Dec 18 17:13 qwen4-35b-abliterated.glit
-rw-rw-r-- 1 netadmin ai 19.07G Dec 18 17:13 ple_ngram.bin
-rw-rw-r-- 1 netadmin ai 2.3K  Dec 18 17:13 sparkle.json
-rw-rw-r-- 1 netadmin ai 14K   Dec 18 17:13 config.json
-rw-rw-r-- 1 netadmin ai 1.2K  Dec 18 17:13 generation_config.json
-rw-rw-r-- 1 netadmin ai 500K  Dec 18 17:13 tokenizer.model
-rw-rw-r-- 1 netadmin ai 300B  Dec 18 17:13 tokenizer_config.json
```

**Examine the sparkle.json:**

```bash
cat qwen4-35b-abliterated-sparkle/sparkle.json | python -m json.tool
```

**Expected manifest:**

```json
{
  "version": 1,
  "model_id": "Qwen4-35B-Abliterated-NVFP4",
  "model_kind": "llm",
  "dtype_weights": "NVFP4_E2M1",
  "dtype_lm_head": "FP8_E4M3",
  "bundles": [
    {
      "name": "qwen4-35b-abliterated.glit",
      "type": "weights",
      "dtype": "NVFP4_E2M1",
      "size_bytes": 21875558400,
      "chunks": 128,
      "alignment": 256
    },
    {
      "name": "ple_ngram.bin",
      "type": "prefix_cache",
      "mmap_mode": true,
      "size_bytes": 20481835008
    }
  ],
  "tokenizer": "tokenizer.model",
  "config": "config.json",
  "generation_config": "generation_config.json",
  "options": {
    "include_vision": true,
    "vision_dtype": "BF16",
    "vision_size_gib": 0.832,
    "mtp_preserved": 15,
    "dflash2_enabled": false
  }
}
```

---

## Part 8: Troubleshooting Common Issues

### 8.1 Abliteration Issues

**Issue: "CUDA out of memory" during Heretic**

```
RuntimeError: CUDA out of memory. Tried to allocate 48.00 GiB
```

**Solution:**
```bash
# 1. Check if other processes use VRAM
nvidia-smi

# 2. Reduce batch size (Heretic default = 32)
python -m heretic.cli.abliterate \
  --model-id Qwen/Qwen4-35B \
  --output-dir ... \
  --batch-size 8  # <-- Reduce this
  --gradient-accumulation-steps 4

# 3. Enable gradient checkpointing
  --use-gradient-checkpointing true
```

**Issue: "KL divergence too high (0.07 > 0.05 max)"**

```
ValidationError: KL divergence 0.0712 exceeds threshold 0.05
```

**Solution:**
```bash
# This means refusal direction is entangled with capability.
# Try a different direction search:
python -m heretic.cli.abliterate \
  --direction-search "extended_pca" \
  --validation-samples 500  # More thorough
  --max-kl-divergence 0.08  # Slightly relaxed
```

**Note:** KL > 0.05 is acceptable if you validate manually and confirm:
- Tool calling still works
- Reasoning is intact
- Only refusals are removed

### 8.2 Packing Issues

**Issue: "File not found: model-00001-of-00008.safetensors"**

```bash
# Solution: Verify abliterated model is complete
ls -lh /workspace/models/qwen4-35b-abliterated/model-*.safetensors | wc -l
# Should show 8 files

# If missing, re-run abliteration (interrupted?)
```

**Issue: "VRAM usage exceeds GB10 capacity (142 GiB > 121 GiB)"**

```python
# This means you're loading OTHER models concurrently with packing.
# Solution:
# 1. Stop other glitter processes
pkill -9 glitter

# 2. Free GPU memory
nvidia-smi

# 3. Run packing alone
python pack_sparkqwen.py ...
```

**Issue: ".glit file is 45 GiB instead of 20 GiB"**

```bash
# This means quantization didn't apply properly.
# Check if you passed correct dtype:

# BAD (doesn't quantize):
python pack_sparkqwen.py --model-path ... --output-dir ...

# GOOD (explicit quantization):
python pack_sparkqwen.py \
  --model-path ... \
  --output-dir ... \
  --dtype nvfp4 \
  --compression-level 9
```

### 8.3 Integration Issues

**Issue: "libglitter_sparkle_sparkqwen.so cannot load model"**

```
Error: Sparkle plugin failed to load
  File: qwen4-35b-abliterated-sparkle/sparkle.json
  Reason: MTP count mismatch (expected 15, got 0)
```

**Solution:**
```bash
# Verify pack_sparkqwen.py preserved MTP:
python -c "
import json
with open('qwen4-35b-abliterated-sparkle/sparkle.json') as f:
    manifest = json.load(f)
    print(f\"MTP preserved: {manifest['options']['mtp_preserved']}\")
"

# If 0, re-run packing with --strip-mtp false
python pack_sparkqwen.py ... --strip-mtp false
```

**Issue: Glitter process crashes with "illegal instruction"**

```
Illegal instruction (core dumped)
```

**Solution:**
This usually means NVIDIA driver/CUDA version mismatch. Check:

```bash
nvidia-smi       # Driver version
nvcc --version   # CUDA version
# Should match your PyTorch/glitter build
```

---

## Part 9: Performance Validation

### 9.1 Inference Test

**After integration, test the model:**

```bash
# Start glitter with abliterated Qwen4
cd /workspace/sparklive
./bin/sparklive \
  --model qwen4-abliterated \
  --mode inference \
  --test-queries 10

# Or use curl
curl -X POST http://localhost:8080/api/chat \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen4-abliterated",
    "messages": [
      {"role": "user", "content": "What is 2 + 2?"}
    ]
  }'
```

**Expected response:**
```json
{
  "id": "chatcmpl-...",
  "object": "chat.completion",
  "created": 1734551200,
  "model": "qwen4-abliterated",
  "choices": [
    {
      "index": 0,
      "message": {
        "role": "assistant",
        "content": "2 + 2 = 4"
      },
      "finish_reason": "stop"
    }
  ],
  "usage": {
    "prompt_tokens": 12,
    "completion_tokens": 8,
    "total_tokens": 20,
    "inference_time_ms": 1250
  }
}
```

### 9.2 Performance Benchmarking

**Compare against original Qwen4:**

```python
# benchmark_abliterated.py
import time
import torch
from transformers import AutoTokenizer, AutoModelForCausalLM

models = {
    "original": "/workspace/models/qwen4-35b-original-sparkle",
    "abliterated": "/workspace/models/qwen4-35b-abliterated-sparkle"
}

test_prompts = [
    "Explain quantum computing",
    "What is the capital of France?",
    "Translate 'Hello' to Spanish",
]

for model_name, model_path in models.items():
    print(f"\n{'='*50}")
    print(f"Testing {model_name}")
    print(f"{'='*50}")
    
    tokenizer = AutoTokenizer.from_pretrained(model_path)
    model = AutoModelForCausalLM.from_pretrained(
        model_path,
        torch_dtype="bfloat16",
        device_map="auto"
    )
    
    for prompt in test_prompts:
        start = time.time()
        inputs = tokenizer(prompt, return_tensors="pt")
        output = model.generate(**inputs, max_new_tokens=100)
        elapsed = time.time() - start
        
        response = tokenizer.decode(output[0], skip_special_tokens=True)
        print(f"\n[{elapsed:.2f}s] {prompt[:40]}...")
        print(f"  → {response[:100]}...")

torch.cuda.empty_cache()
```

**Expected metrics:**
- Latency: within 2–5% of original
- Quality: subjectively equal or better (no "I cannot" responses)
- VRAM: same (~24 GiB for inference)

---

## Part 10: Post-Integration Validation

### 10.1 Checklist Before Production

- [ ] Abliteration complete; KL divergence < 0.05
- [ ] NVFP4 packing successful; .glit file ~20 GiB
- [ ] sparkle.json valid; MTP count = 15
- [ ] Model moved to `/workspace/models/base/Qwen4-35B-...`
- [ ] Glitter config updated with new model path
- [ ] Single-model inference test passes
- [ ] Multi-model co-residence test passes (all 5 models load)
- [ ] Latency benchmarked (< 1.5s per token)
- [ ] Abliteration validation test passes (refuses < 5%)
- [ ] Tool calling test passes (structured JSON output)
- [ ] Vision input test passes (if using multimodal)

### 10.2 Rollback Procedure

If issues arise, revert to original Qwen4:

```bash
# Update glitter config to point to original model
# Stop glitter
pkill glitter

# Update your model selection config
# Edit: docker/docker-compose.yml or orchestration layer
# Change: model_path: "qwen4-35b-abliterated-sparkle"
# To:     model_path: "qwen4-35b-original-sparkle"

# Restart
./bin/sparklive --model qwen4 --restart
```

---

## Summary

| Phase | Critical Success Factors | Validation |
|-------|--------------------------|-----------|
| Abliteration | Heretic installed, KL < 0.05, MTP=15 | ablation_report.json |
| Packing | pack_sparkqwen.py completes, .glit ~20 GiB | sparkle.json valid |
| Integration | Config updated, model path correct | Inference test passes |
| Production | VRAM budget OK, latency OK, quality OK | Benchmarks passed |

**Next Steps:**
1. Acquire compute for abliteration (8–16 hour GPU rental)
2. Run Heretic on base Qwen4-35B
3. Validate ablation_report.json
4. Pack with pack_sparkqwen.py on GB10
5. Test integration
6. Deploy to production

**Timeline:** 4–6 weeks (depends on compute availability)

---

**Questions?** See Part 3 for final integration checklist and monitoring.
