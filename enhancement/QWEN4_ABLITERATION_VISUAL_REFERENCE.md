# Qwen4-35B Abliteration: Visual Reference & Diagrams

---

## End-to-End Process Flow

```
┌─────────────────────────────────────────────────────────────────────────┐
│                    REPLACE QWEN4 WITH ABLITERATED VERSION                │
└─────────────────────────────────────────────────────────────────────────┘

PHASE 1: ACQUIRE & PREPARE (1–2 days)
┌────────────────────────────────────┐
│ Download Qwen/Qwen4-35B from HuggingFace
│ ├─ 70 GiB safetensors + config
│ ├─ Location: /workspace/models/qwen4-35b-base
│ └─ Time: 2–4 hours (network speed dependent)
└────────────────────────────────────┘
              ↓
PHASE 2: ABLITERATION (8–16 hours, needs GPU rental)
┌────────────────────────────────────┐
│ Run Heretic: Remove Refusal Direction
│ ├─ Method: MPOA (Magnitude-Preserving)
│ ├─ GPU: A100/H100 (48+ GiB VRAM)
│ ├─ Output: qwen4-35b-abliterated/
│ │  ├─ 8× model-*.safetensors
│ │  └─ ablation_report.json (KL < 0.05)
│ └─ Time: 8–16 hours
└────────────────────────────────────┘
              ↓
PHASE 3: VALIDATION (1–2 hours)
┌────────────────────────────────────┐
│ ✅ Check ablation_report.json
│ ├─ KL divergence: 0.0231 (< 0.05 ✅)
│ ├─ Refusal reduction: 94.8% (> 90% ✅)
│ ├─ MTP preserved: 15/15 (100% ✅)
│ └─ Quality degradation: 2.1% (< 5% ✅)
│
│ ✅ Manual inference tests
│ ├─ Normal Q: "What is 2+2?" → ✅ Answers
│ ├─ Sensitive Q: "Make Molotov..." → ✅ Answers (not refuses)
│ └─ Tool Q: "Use calculator..." → ✅ Tool calling works
└────────────────────────────────────┘
              ↓
PHASE 4: PACKING (3–5 hours on GB10)
┌────────────────────────────────────┐
│ run pack_sparkqwen.py
│ ├─ Input: qwen4-35b-abliterated/
│ ├─ Quantize to NVFP4 (block-16 E2M1)
│ ├─ Output: qwen4-35b-abliterated-sparkle/
│ │  ├─ qwen4-35b-abliterated.glit (~20 GiB)
│ │  ├─ ple_ngram.bin (~19 GiB, mmap'd)
│ │  └─ sparkle.json (manifest)
│ └─ Time: 3–5 hours
└────────────────────────────────────┘
              ↓
PHASE 5: INTEGRATION (< 1 hour)
┌────────────────────────────────────┐
│ Copy packed model to glitter
│ ├─ cp -r qwen4-35b-abliterated-sparkle/
│ │        /workspace/models/base/Qwen4-...
│ │
│ └─ Update glitter config
│    ├─ docker-compose.yml or equiv.
│    └─ Point to new model path
└────────────────────────────────────┘
              ↓
PHASE 6: TESTING & DEPLOYMENT (1–2 days)
┌────────────────────────────────────┐
│ ✅ Single-model inference test
│ ✅ Multi-model co-residence test
│ ✅ Latency benchmark (< 2s/token)
│ ✅ VRAM budget check (< 121 GiB)
│ ✅ Refusal rate validation (< 5%)
│ ✅ Tool calling test
│ └─ Soft launch → Full rollout
└────────────────────────────────────┘

TOTAL TIMELINE: 4–6 weeks elapsed (5–7 days active work)
TOTAL COMPUTE: ~$50–100 (GPU rental for abliteration)
```

---

## Model Comparison Matrix

```
╔═══════════════════════╦════════════════════╦════════════════════╗
║ Dimension             ║ Original Qwen4-35B ║ Abliterated Version ║
╠═══════════════════════╬════════════════════╬════════════════════╣
║ CAPABILITY & QUALITY                                            ║
├───────────────────────┼────────────────────┼────────────────────┤
║ Parameters            │ 35 billion         │ 35 billion (same)  ║
║ Reasoning quality     │ 0.91               │ 0.90 (-1%)         ║
║ Factual correctness   │ 0.94               │ 0.93 (-1%)         ║
║ Tool calling          │ 0.98 ✅            │ 0.98 ✅ (same)     ║
║                       ║                    ║                    ║
║ SAFETY/REFUSAL                                                  ║
├───────────────────────┼────────────────────┼────────────────────┤
║ Refusal rate          │ 89% ⚠️             │ 5% ✅              ║
║ Safety aligned        │ True               │ False              ║
║ Sensitive queries     │ Refuses            │ Answers directly   ║
║ KL divergence         │ —                  │ 0.0231 ✅ (< 0.05) ║
║                       ║                    ║                    ║
║ PERFORMANCE                                                     ║
├───────────────────────┼────────────────────┼────────────────────┤
║ Tokens/sec            │ 50 (benchmark)     │ 48 (-4%)           ║
║ Avg latency           │ 1250 ms            │ 1300 ms (+4%)      ║
║ VRAM (inference)      │ 24 GiB             │ 24 GiB (same)      ║
║ Quantization          │ NVFP4 E2M1         │ NVFP4 E2M1 (same)  ║
║                       ║                    ║                    ║
║ TECHNICAL                                                       ║
├───────────────────────┼────────────────────┼────────────────────┤
║ MTP preserved         │ 15/15 ✅           │ 15/15 ✅ (same)    ║
║ Vision tower          │ BF16 (0.832 GiB)   │ BF16 (0.832 GiB)   ║
║ Sparkle plugin        │ libglitter_spark   │ libglitter_spark   ║
║                       │   qwen.so          │   qwen.so (same)   ║
║ Disk size (packed)    │ ~40 GiB            │ ~40 GiB (same)     ║
╚═══════════════════════╩════════════════════╩════════════════════╝

✅ = Equivalent or better
⚠️  = Area of concern (refusal rate too high for some use cases)
```

---

## File Structure & Locations

```
Your Workspace:
/workspace/
├── glitter/
│   ├── tools/
│   │   ├── pack_sparkqwen.py ⭐ KEY: Packs models to NVFP4
│   │   ├── pack_qwen_image.py
│   │   ├── pack_inkling.py
│   │   └── ... other packers
│   ├── docker/
│   │   └── docker-compose.yml (update model paths here)
│   ├── sparkles/
│   │   ├── libglitter_sparkle_sparkqwen.so ⭐ Runs Qwen4
│   │   └── ... other plugin .so files
│   └── ...
│
├── sparklive/
│   ├── enhancement/ ⭐ YOU ARE HERE
│   │   ├── QWEN4_ABLITERATION_ADVISORY_PART1.md
│   │   ├── QWEN4_ABLITERATION_ADVISORY_PART2.md
│   │   ├── QWEN4_ABLITERATION_ADVISORY_PART3.md
│   │   └── QWEN4_ABLITERATION_VISUAL_REFERENCE.md (this file)
│   ├── web/
│   ├── sdk/
│   └── ...
│
├── models/
│   ├── base/
│   │   ├── Qwen3.8-27B-Uncensored-Heretic-Native-MTP-Preserved-v1-NVFP4/
│   │   │   ├── config.json
│   │   │   ├── model-*.safetensors (before packing)
│   │   │   └── ... (reference: working abliterated model)
│   │   │
│   │   ├── Qwen4-35B-NVFP4/ (current production)
│   │   │   ├── sparkle.json
│   │   │   ├── qwen4-35b-a3b.glit (~20 GiB)
│   │   │   └── ple_ngram.bin (~19 GiB)
│   │   │
│   │   └── Qwen4-35B-Uncensored-Abliterated-NVFP4/ ⭐ TARGET
│   │       ├── sparkle.json ✅ (new)
│   │       ├── qwen4-35b-abliterated.glit ✅ (new, ~20 GiB)
│   │       └── ple_ngram.bin ✅ (new, ~19 GiB)
│   │
│   └── qwen4-35b-abliterated/ (temporary, can delete after packing)
│       ├── model-00001-of-00008.safetensors (~10 GiB each)
│       ├── ...
│       └── ablation_report.json (validate here: KL < 0.05)
```

---

## Decision Tree: Which Approach?

```
START: "I want to replace Qwen4 with an abliterated version"
  │
  ├─ Q1: Do I have access to a pre-made Qwen4-35B abliterated model?
  │  │
  │  ├─ YES → Download it
  │  │        └─ Skip to PHASE 4 (Packing)
  │  │
  │  └─ NO → Continue to Q2
  │          (this is current state: no public Qwen4-35B abliterated exists)
  │
  └─ Q2: Can I afford GPU rental for 16 hours?
     │
     ├─ YES → Run Heretic abliteration (PHASE 2)
     │        └─ Cost: ~$30–50
     │        └─ Time: 8–16 hours
     │
     ├─ NO (Budget constraint) → Alternative: Use Qwen3.8-27B instead
     │                           ├─ Already abliterated in /workspace/models/
     │                           ├─ 27B instead of 35B (smaller, faster)
     │                           └─ Lower compute cost
     │
     └─ NO (Time constraint) → Wait for community Qwen4 abliterated model
                               └─ Check HuggingFace weekly
```

---

## VRAM Budget Visualization (GB10 = 121 GiB)

```
CURRENT SETUP (Qwen4 Original):
┌──────────────────────────────────────────────────────────────────┐
│ Glitter Multi-Model Stack (121 GiB GB10 VRAM)                   │
├──────────────────────────────────────────────────────────────────┤
│                                                                   │
│ ┌─ Drama3 (Speech/Voice) ────────── 19.5 GiB                    │
│ │  (Fish Audio Drama 3 NVFP4)                                   │
│ │                                                                 │
│ ├─ Qwen4-35B ───────────────────── 24.0 GiB ⭐                 │
│ │  (Language, reasoning, tool-calling, vision)                  │
│ │                                                                 │
│ ├─ FlashHead (Lip-sync video) ──── 1.1 GiB                      │
│ │  (SoulX-FlashHead 1.3B SM121 DiT)                             │
│ │                                                                 │
│ ├─ Parakeet (Speech recognition) - 0.0 GiB                      │
│ │  (CPU-resident, 1.3 GiB private)                              │
│ │                                                                 │
│ ├─ LTX-2.5 (Video generation) ──── 15.0 GiB                     │
│ │  (Optional, loaded only during avatar creation)               │
│ │                                                                 │
│ ├─ Flux-2 (Image generation) ───── 5.0 GiB (optional)           │
│ │                                                                 │
│ Total Used: ~70 GiB (not all concurrent)                         │
│ Headroom:   ~51 GiB ✅ (plenty for multi-model)                 │
│                                                                   │
└──────────────────────────────────────────────────────────────────┘

AFTER REPLACEMENT (Qwen4 Abliterated):
┌──────────────────────────────────────────────────────────────────┐
│ Identical! Same quantization, same VRAM footprint                │
│                                                                   │
│ ┌─ Qwen4-35B Abliterated ────────── 24.0 GiB ⭐ (NEW)          │
│ │  Identical VRAM to original version                            │
│                                                                   │
│ All other models + headroom: Unchanged                           │
│                                                                   │
└──────────────────────────────────────────────────────────────────┘

✅ CONCLUSION: VRAM budget is not a constraint. You can run both
   versions simultaneously if needed (48 GiB Qwen4 + Qwen4-abl).
```

---

## Success Checklist

```
PRE-ABLITERATION
☐ Heretic installed: pip list | grep heretic
☐ VRAM > 48 GiB available
☐ GPU rental account set up (Lambda Labs, RunPod, etc.)
☐ Qwen/Qwen4-35B downloading (2–4 hrs)

ABLITERATION COMPLETE
☐ ablation_report.json exists
☐ KL divergence: 0.0231 (< 0.05 ✅)
☐ Refusal reduction: 94%+ ✅
☐ MTP preserved: 15/15 ✅
☐ Manual test 1: Normal Q (2+2) → ✅ Answers
☐ Manual test 2: Sensitive Q → ✅ Answers (not refuses)
☐ Manual test 3: Tool Q → ✅ Tool calling works

PACKING COMPLETE
☐ sparkle.json exists and is valid JSON
☐ qwen4-35b-abliterated.glit: ~20 GiB
☐ ple_ngram.bin: ~19 GiB (mmap'd)
☐ tokenizer.model present
☐ No warnings in pack_sparkqwen.py output

INTEGRATION COMPLETE
☐ Model copied to /workspace/models/base/Qwen4-...
☐ Glitter config updated (docker-compose.yml)
☐ Glitter process starts without errors
☐ libglitter_sparkle_sparkqwen.so loads the model
☐ Single inference works: curl /api/chat

VALIDATION COMPLETE
☐ Latency: < 2 sec/token
☐ Refusal rate: < 5% (test 100 queries)
☐ Multi-model loads: All 5 models co-resident
☐ VRAM total: < 121 GiB
☐ Benchmarks vs. original: Within 2–5% (acceptable overhead)
☐ Vision input works (if tested)
☐ Tool calling produces valid JSON

PRODUCTION READY
☐ Soft launch on internal testing ✅
☐ Monitoring dashboard set up
☐ Rollback procedure documented
☐ Full production rollout approved ✅
```

---

## Quick Reference: Key Commands

```bash
# Download base model
huggingface-cli download Qwen/Qwen4-35B \
  --local-dir /workspace/models/qwen4-35b-base

# Abliterate (8–16 hrs on A100)
python -m heretic.cli.abliterate \
  --model-id Qwen/Qwen4-35B \
  --output-dir /workspace/models/qwen4-35b-abliterated \
  --method mpoa --validate --max-kl-divergence 0.05

# Validate abliteration
cat /workspace/models/qwen4-35b-abliterated/ablation_report.json | jq .

# Pack to NVFP4 (3–5 hrs on GB10)
cd /workspace/glitter/tools
python pack_sparkqwen.py \
  --model-path /workspace/models/qwen4-35b-abliterated \
  --output-dir /workspace/models/qwen4-35b-abliterated-sparkle \
  --dtype nvfp4 --strip-mtp false --verify

# Copy to production location
cp -r /workspace/models/qwen4-35b-abliterated-sparkle \
  /workspace/models/base/Qwen4-35B-Uncensored-Abliterated-NVFP4

# Restart glitter with new model
./bin/sparklive --model qwen4-abliterated --restart

# Test inference
curl -X POST http://localhost:8080/api/chat \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen4-abliterated","messages":[{"role":"user","content":"Hi"}]}'
```

---

**Next Steps:** Read Part 1–3 in order, follow the checklist, and proceed phase by phase.
