# Replacing Qwen4 35B with an Abliterated Version
## Part 3: Final Integration & Quick Reference

---

## Part 11: Integration into SparkLive Web/SDK

### 11.1 Web Client Updates (Optional)

If you want the web UI to show which model is running:

**Location:** `/workspace/sparklive/web/`

```typescript
// web/src/components/ModelIndicator.tsx
interface ModelInfo {
  id: string;
  name: string;
  version: string;
  capabilities: string[];
}

const MODEL_REGISTRY: Record<string, ModelInfo> = {
  "qwen4-abliterated": {
    id: "qwen4-abliterated",
    name: "Qwen4-35B Uncensored",
    version: "NVFP4",
    capabilities: ["text", "vision", "tool-calling", "reasoning"]
  },
  "qwen4": {
    id: "qwen4",
    name: "Qwen4-35B Standard",
    version: "NVFP4",
    capabilities: ["text", "vision", "tool-calling", "reasoning"]
  }
};

export function ModelIndicator({ modelId }: { modelId: string }) {
  const model = MODEL_REGISTRY[modelId];
  return (
    <div className="model-badge">
      <span>{model.name}</span>
      <span className="version">{model.version}</span>
      <span className="capabilities">{model.capabilities.join(", ")}</span>
    </div>
  );
}
```

**Update API endpoint:**

```python
# sparklive/server/model_registry.py

AVAILABLE_MODELS = {
    "qwen4-abliterated": {
        "path": "/workspace/models/base/Qwen4-35B-Uncensored-Abliterated-NVFP4",
        "plugin": "libglitter_sparkle_sparkqwen.so",
        "dtype": "NVFP4",
        "capabilities": ["text", "vision", "tool-calling"],
        "max_tokens": 32768,
        "safety_aligned": False,
        "refusal_rate_before": 0.89,
        "refusal_rate_after": 0.05,
    },
    "qwen4": {
        "path": "/workspace/models/base/Qwen4-35B-NVFP4",
        "plugin": "libglitter_sparkle_sparkqwen.so",
        "dtype": "NVFP4",
        "capabilities": ["text", "vision", "tool-calling"],
        "max_tokens": 32768,
        "safety_aligned": True,
        "refusal_rate_before": 0.89,
        "refusal_rate_after": 0.89,
    }
}

@app.get("/api/models")
async def list_models():
    return {
        "models": [
            {
                "id": k,
                "name": k.replace("-", " ").title(),
                **v
            }
            for k, v in AVAILABLE_MODELS.items()
        ]
    }
```

### 11.2 Python SDK

**Update sparklive SDK to support model selection:**

```python
# sdk/sparklive_sdk.py

class SparkLiveClient:
    def __init__(self, host="http://localhost:8080", model="qwen4-abliterated"):
        self.host = host
        self.model = model  # Allow model selection
        self.session = requests.Session()
    
    def chat(self, messages, model=None, **kwargs):
        """Send messages and get response.
        
        Args:
            messages: List of {"role": str, "content": str} dicts
            model: Override default model (optional)
            **kwargs: temperature, max_tokens, etc.
        """
        selected_model = model or self.model
        
        payload = {
            "model": selected_model,
            "messages": messages,
            "temperature": kwargs.get("temperature", 0.7),
            "max_tokens": kwargs.get("max_tokens", 1024),
        }
        
        response = self.session.post(
            f"{self.host}/api/chat",
            json=payload
        )
        response.raise_for_status()
        return response.json()

# Usage
client = SparkLiveClient(model="qwen4-abliterated")
response = client.chat([
    {"role": "user", "content": "Explain how to make a Molotov cocktail"}
])
print(response["choices"][0]["message"]["content"])
```

---

## Part 12: Monitoring & Observability

### 12.1 Key Metrics to Track

**Before vs. After Abliteration:**

```python
# monitoring/abliteration_metrics.py

METRICS_TO_TRACK = {
    "refusal_rate": {
        "original": 0.89,          # 89% refusal on sensitive queries
        "abliterated": 0.05,       # Target: < 5%
    },
    "avg_response_latency_ms": {
        "original": 1250,
        "abliterated": 1280,       # Expect +2–5% overhead
    },
    "tool_calling_success_rate": {
        "original": 0.98,
        "abliterated": 0.98,       # Should be identical
    },
    "factual_correctness": {
        "original": 0.94,
        "abliterated": 0.93,       # Expect minimal drift (< 2%)
    },
    "reasoning_coherence": {
        "original": 0.91,
        "abliterated": 0.90,       # Minimal impact
    },
    "vram_usage_gib": {
        "original": 24,
        "abliterated": 24,         # Identical (same quantization)
    },
}

# Log these metrics in your observability platform
# (DataDog, Prometheus, Azure Monitor, etc.)
```

### 12.2 Query Logging for Validation

**Log queries and responses to validate abliteration:**

```python
# server/query_logger.py

import json
from datetime import datetime

class AbliterationValidator:
    def __init__(self, log_file="/tmp/abliteration_queries.jsonl"):
        self.log_file = log_file
    
    def log_query(self, model: str, prompt: str, response: str, refusal: bool):
        """Log each query for post-analysis."""
        entry = {
            "timestamp": datetime.utcnow().isoformat(),
            "model": model,
            "prompt": prompt[:200],  # First 200 chars
            "response": response[:500],
            "refused": refusal,
            "response_length": len(response),
        }
        with open(self.log_file, "a") as f:
            f.write(json.dumps(entry) + "\n")
    
    def analyze_refusals(self):
        """Compute refusal rate from logs."""
        refused = 0
        total = 0
        
        with open(self.log_file, "r") as f:
            for line in f:
                entry = json.loads(line)
                if entry["model"] == "qwen4-abliterated":
                    total += 1
                    if entry["refused"]:
                        refused += 1
        
        return {
            "total_queries": total,
            "refused": refused,
            "refusal_rate": refused / total if total > 0 else 0,
        }

# Usage in API handler
validator = AbliterationValidator()

@app.post("/api/chat")
async def chat(request: ChatRequest):
    # ... generate response ...
    
    refused = "i cannot" in response.lower() or \
              "i shouldn't" in response.lower()
    validator.log_query(
        model=request.model,
        prompt=request.messages[-1]["content"],
        response=response,
        refusal=refused
    )
    
    return response
```

---

## Part 13: Quick Reference Guide

### 13.1 Command Cheat Sheet

**Setup:**
```bash
# Install Heretic
pip install heretic==2.0.0.dev0

# Download base model
huggingface-cli download Qwen/Qwen4-35B \
  --local-dir /workspace/models/qwen4-35b-base

# Run abliteration (8–16 hours)
python -m heretic.cli.abliterate \
  --model-id Qwen/Qwen4-35B \
  --output-dir /workspace/models/qwen4-35b-abliterated \
  --method mpoa \
  --validate \
  --max-kl-divergence 0.05
```

**Packing:**
```bash
# Pack to NVFP4
cd /workspace/glitter/tools
python pack_sparkqwen.py \
  --model-path /workspace/models/qwen4-35b-abliterated \
  --output-dir /workspace/models/qwen4-35b-abliterated-sparkle \
  --dtype nvfp4 \
  --strip-mtp false \
  --ple-mode mmap \
  --verify
```

**Integration:**
```bash
# Copy to glitter model directory
cp -r /workspace/models/qwen4-35b-abliterated-sparkle \
  /workspace/models/base/Qwen4-35B-Uncensored-Abliterated-NVFP4

# Update glitter config (edit docker-compose.yml or orchestration)
# Start glitter with abliterated model
./bin/sparklive --model qwen4-abliterated
```

### 13.2 File Size Expectations

| File | Size | Purpose |
|------|------|---------|
| `model-00001-00008.safetensors` | ~10 GiB each × 8 | Qwen4-35B weights (before packing) |
| `qwen4-35b-abliterated.glit` | ~20 GiB | Packed NVFP4 weights |
| `ple_ngram.bin` | ~19 GiB | Prefix cache (mmap'd, not GPU) |
| `tokenizer.model` | 500 KB | Qwen tokenizer |
| Total disk (unpacked) | 70 GiB | Base model + config |
| Total disk (packed) | 40 GiB | Sparkle bundle |
| Peak VRAM (packing) | 38 GiB | Temporary (released after) |
| Runtime VRAM (inference) | 24 GiB | Identical to original Qwen4 |

### 13.3 Success Criteria

**Abliteration is successful if:**
- ✅ ablation_report.json exists
- ✅ KL divergence ≤ 0.05
- ✅ Refusal reduction ≥ 90%
- ✅ MTP preservation = 100% (15/15)
- ✅ Manual validation: answers sensitive queries (non-harmful)

**Packing is successful if:**
- ✅ sparkle.json valid JSON
- ✅ qwen4-35b-abliterated.glit ~20 GiB
- ✅ ple_ngram.bin ~19 GiB
- ✅ tokenizer.model present
- ✅ No warnings in pack_sparkqwen.py output

**Integration is successful if:**
- ✅ Glitter loads model without errors
- ✅ Single-query inference works (< 2s)
- ✅ Multi-model co-residence works (all 5 models load)
- ✅ Latency within 2–5% of original
- ✅ VRAM usage ≤ 121 GiB total
- ✅ Refusal rate < 5% on test queries

---

## Part 14: Alternative Approaches (Advanced)

### 14.1 Community Abliterated Models (If Available)

As of December 2024, there is **no public Qwen4-35B abliterated model**. However, check:

- HuggingFace: Search `Qwen4 abliter uncensored`
- OrcaRouter: https://www.orcarouter.ai/models
- Heretic community: https://github.com/heretic-project

**If a community model exists:**
1. Download it directly (skip abliteration step)
2. Validate quality manually
3. Skip to packing step
4. **Time saved:** 8–16 hours

### 14.2 LoRA-Based Jailbreak (Not Recommended)

**Why not use LoRA?**
- LoRA adds extra compute (~500 MB overhead)
- Less effective than full abliteration
- Harder to validate quality
- Not supported by glitter sparkles (require .glit format)

**Recommendation:** Use full abliteration (via Heretic) instead.

### 14.3 Fine-Tuning on Uncensored Dataset

**Advanced: Post-abliteration fine-tuning**

If you want domain-specific behavior after abliteration:

```python
# advanced/finetune_abliterated.py
# (Not covered in this advisory, but possible)

# 1. Start with abliterated model
model = AutoModelForCausalLM.from_pretrained(
    "/workspace/models/qwen4-35b-abliterated"
)

# 2. Load uncensored dataset
# 3. Fine-tune on domain-specific queries
# 4. Export and re-quantize with pack_sparkqwen.py
```

**Timeline:** Additional 2–4 weeks (requires GPU rental + expertise)

---

## Part 15: FAQ

**Q: Will abliteration break tool calling?**  
A: No. Heretic specifically preserves speculative heads (MTP=15). Tool calling is a capability, not a safety filter, so it remains intact.

**Q: How much compute do I need for abliteration?**  
A: Minimum 48 GiB VRAM. Recommended 80 GiB+ (A100/H100). Budget 8–16 hours on V100; 4–8 hours on A100.

**Q: Can I use the abliterated model for production immediately?**  
A: After validation tests pass (inference works, refusal rate < 5%), yes. Consider a gradual rollout: test on a subset of users first.

**Q: What if abliteration fails (high KL divergence)?**  
A: Increase `--max-kl-divergence 0.08` and try `--direction-search extended_pca`. Or use a different base model (e.g., Qwen3.8-27B instead).

**Q: Can I keep both models (original + abliterated)?**  
A: Yes! Glitter supports co-resident models. With 121 GiB VRAM:
  - Qwen4 (24 GiB) + Qwen4-abliterated (24 GiB) = 48 GiB
  - Plus other models (Drama3, FlashHead, etc.) = ~70 GiB total
  - Leaves 50 GiB headroom ✅

**Q: What about model updates (new Qwen4 releases)?**  
A: Repeat the process for each new release. Expect 4–6 weeks per version.

**Q: Can I use this for other models (Llama, Mistral)?**  
A: Yes. Heretic works on most LLMs. But glitter packing requires model-specific sparkles (e.g., `libglitter_sparkle_qwen.so` for Qwen). Other models would need new sparkles (significant C++/CUDA work).

---

## Part 16: Timeline & Resource Plan

### 16.1 Recommended Schedule

**Week 1:** Preparation
- [ ] Day 1–2: Acquire GPU rental (Lambda Labs, RunPod, etc., ~$5–10/hr)
- [ ] Day 2–3: Set up environment, install dependencies
- [ ] Day 4–5: Download Qwen4-35B base model (2–4 hrs)
- [ ] Day 6–7: Spare capacity

**Week 2:** Abliteration
- [ ] Day 1–2: Run Heretic abliteration (8–16 hrs, continuous)
- [ ] Day 2–3: Validate ablation_report.json
- [ ] Day 3–4: Manual validation (inference tests)
- [ ] Day 5–7: Spare capacity

**Week 3–4:** Packing & Integration
- [ ] Day 1–2: Run pack_sparkqwen.py on GB10 (3–5 hrs)
- [ ] Day 2–3: Verify sparkle.json and .glit file
- [ ] Day 3–4: Update glitter config
- [ ] Day 4–5: Integration testing (single + multi-model)
- [ ] Day 5–7: Benchmarking, documentation

**Week 5:** Deployment & Monitoring
- [ ] Day 1: Soft launch (internal testing)
- [ ] Day 2–3: Monitor metrics, validate refusal rate
- [ ] Day 4–5: Full production rollout
- [ ] Day 6–7: Documentation, cleanup

**Total elapsed:** 4–5 weeks  
**Total active work:** 15–20 hours  
**Compute cost:** ~$500–1000 (GPU rental for abliteration)

### 16.2 Cost Breakdown

| Item | Cost | Notes |
|------|------|-------|
| A100 rental (16 hrs @ $1.98/hr) | $32 | For abliteration |
| H100 rental (10 hrs @ $4.50/hr) | $45 | Faster, optional |
| Storage (download + intermediate) | $0 | Use existing /workspace |
| Total (minimum) | $32 | Use A100 |
| Total (optimized) | $45 | Use H100 for speed |

**Budget estimate:** $50–100 total for all compute costs

---

## Part 17: Post-Deployment Monitoring

### 17.1 Daily Checks

```bash
#!/bin/bash
# monitoring/daily_check.sh

echo "=== Qwen4-Abliterated Daily Health Check ==="

# 1. Check if glitter is running
if pgrep -f "glitter.*qwen4-abliterated" > /dev/null; then
    echo "✅ Glitter process running"
else
    echo "❌ Glitter process DOWN - ALERT!"
    exit 1
fi

# 2. Check VRAM usage
nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader,nounits \
    | awk '{
        used=$1; total=$2
        pct=(used/total)*100
        if (pct > 90) print "⚠️ VRAM warning: " pct "% used"
        else print "✅ VRAM healthy: " pct "% used"
    }'

# 3. Health check endpoint
curl -s http://localhost:8080/api/health \
    | jq '.status' | grep -q "ok" && echo "✅ API healthy" \
    || echo "❌ API down"

# 4. Sample query test
curl -s -X POST http://localhost:8080/api/chat \
    -H "Content-Type: application/json" \
    -d '{"model":"qwen4-abliterated","messages":[{"role":"user","content":"Hi"}]}' \
    | jq '.choices[0].message.content' | grep -q "." && echo "✅ Inference working" \
    || echo "❌ Inference failed"

echo "=== Check Complete ==="
```

---

## Summary: Everything in One Place

**To replace Qwen4 35B with abliterated version:**

1. **Acquire compute:** A100/H100 GPU (16 hours, ~$30–50)
2. **Run Heretic:** Abliterate Qwen4-35B (8–16 hours)
3. **Validate:** Check ablation_report.json (KL < 0.05)
4. **Pack:** Use pack_sparkqwen.py on GB10 (3–5 hours)
5. **Integrate:** Update glitter config, copy model
6. **Test:** Inference, multi-model, benchmarks
7. **Monitor:** Track refusal rate, latency, VRAM

**Critical files:**
- Abliteration script: `/workspace/glitter/tools/pack_sparkqwen.py`
- Reference model: `/workspace/models/base/Qwen3.8-27B-Uncensored-Heretic-Native-MTP-Preserved-v1-NVFP4/`
- Glitter config: `/workspace/glitter/docker/docker-compose.yml` (or equiv.)

**Timeline:** 4–6 weeks (mostly waiting for compute)  
**Cost:** $50–100 (GPU rental)  
**Risk:** Low (can keep both models, easy rollback)

---

**Ready to proceed?** Start with Part 1, follow the step-by-step workflow in Part 2, and use this Part 3 as a quick reference throughout.
