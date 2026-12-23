# Idle Motion Customization - Quick Reference & Implementation Checklist

## TL;DR

**Current behavior:** SparkLive automatically cycles through available "base idles" (resting animations) for each mood, with accents (one-shot gestures) every 45-75 seconds based on energy levels. Idle selection is algorithmic (round-robin with smart scoring).

**Desired behavior:** Allow avatar creators to:
- Define which idles appear for each mood (not all available idles)
- Control how often each idle is shown (optional weighting)
- Optionally reduce or increase how often accent gestures break up the rest cycle

**Solution:** Add optional `idle_config` section to avatar manifest with per-mood idle lists and weighting.

---

## 4-Phase Implementation Plan (Effort: ~8-12 days)

### Phase 1: Schema & Storage (1-2 days)

**Goal:** Extend avatar manifest format to support idle customization without breaking existing avatars.

**Tasks:**
- [ ] Update pack compiler to preserve/create `idle_config` stub in output manifest
- [ ] Add Python validation function to check idle config validity
- [ ] Document manifest schema change (backward compatible)
- [ ] Add unit tests for validation logic

**Key files:**
- `/workspace/sparklive/tools/compile_entity_pack.py` (lines 220-280)
- `/workspace/sparklive/studio/builder.py` (add validation function)

**Expected result:**
```json
{
  "schema_version": 2,
  "idle_config": {
    "enabled": false,
    "per_mood": {}
  }
}
```

---

### Phase 2: FlashHead Engine Integration (3-5 days)

**Goal:** Modify C++ idle selection algorithm to honor custom idle configs.

**Tasks:**
- [ ] Add `IdleConfig` struct to FlashHead model slot
- [ ] Parse `idle_config` from avatar manifest JSON in `load_entity_manifest()`
- [ ] Extend `select_next_idle_clip_id()` to filter pool based on config
- [ ] Implement weighted random selection (modify or extend `ShuffledBag<T>`)
- [ ] Add accent frequency modifier support
- [ ] Test with 5+ avatars (varying config sizes)
- [ ] Measure performance overhead (should be negligible)

**Key files:**
- `/workspace/glitter/sparkles/flashhead/flashhead.cpp` (class definition ~300 lines, algorithm ~1627-1810)
- `/workspace/glitter/sparkles/flashhead/flashhead.hpp` (member variable declarations)

**Algorithm changes:**
```cpp
// In select_next_idle_clip_id(), after filtering to candidate pool:
if (idle_config_.enabled && !idle_config_.per_mood_idles.empty()) {
  auto it = idle_config_.per_mood_idles.find(primary_mood);
  if (it != idle_config_.per_mood_idles.end()) {
    // Filter pool to only custom idles
    // Apply weighting
    // Adjust accent frequency
  }
}
```

**Expected result:**
- Avatars with `idle_config.enabled = true` show only specified idles
- Weighted selection produces expected probability distribution
- Accent frequency adjustments reduce/increase gesture breaks

---

### Phase 3: Studio UI & API (2-3 days)

**Goal:** Provide creators with intuitive control over idle customization.

**Tasks:**
- [ ] Add "Idle Customization" tab to studio motions panel
- [ ] Create UI form for per-mood idle selection (checkboxes or multi-select)
- [ ] Add weight slider/input for each idle (0.1 to 2.0x)
- [ ] Add accent frequency control (0.1 to 1.0, default 0.5)
- [ ] Implement save/load logic (POST/GET API endpoints)
- [ ] Add validation on save (server-side)
- [ ] Show preview text: "Using 3 custom idles for Warm mood"

**Key files:**
- `/workspace/sparklive/studio/motions.py` (backend API)
- `/workspace/sparklive/web/index.html` (frontend UI)
- `/workspace/sparklive/studio/builder.py` (manifest persistence)

**New API endpoints:**
```
POST   /v1/studio/{slug}/idle-config      — Update idle config
GET    /v1/studio/{slug}/idle-config      — Fetch current config
DELETE /v1/studio/{slug}/idle-config      — Reset to defaults
```

**Expected result:**
- Studio shows idle customization UI only if avatar has clips
- Save/load persists config in manifest
- Validation prevents invalid references

---

### Phase 4: Testing & Deployment (2 days)

**Goal:** Verify correctness, performance, and backward compatibility.

**Test cases:**
- [ ] **Backward compat:** Avatar with no `idle_config` → behaves as before
- [ ] **Empty config:** `idle_config.enabled = false` → all idles available
- [ ] **Custom list:** Only 3 idles checked → only those 3 appear in idle cycle
- [ ] **Weight normalization:** [1, 0.5, 0.25] → 50%, 25%, 12.5% probability (statistically)
- [ ] **Accent frequency:** 0.3 → accents 70% less often than 1.0
- [ ] **Mixed moods:** Warm custom, Smile default → Warm respects config, Smile uses all
- [ ] **Missing idle:** Config references deleted idle → graceful fallback
- [ ] **Persistence:** Create avatar, set config, reload → config preserved
- [ ] **Performance:** 100 avatars with custom configs → <1ms overhead per idle selection
- [ ] **API validation:** POST invalid idle ID → 400 error with helpful message

**Performance benchmark:**
- Baseline (no config): `select_next_idle_clip_id()` ≤ 0.5 ms
- With config (enabled): ≤ 1.0 ms (worst case: 50 idles in pool)

**Load test:**
- 10 concurrent calls, each selecting idle 100x → measure tail latency (p99)

**Expected result:**
- All test cases pass
- No performance regression
- Clear error messages for invalid configs

---

## Implementation Code Sketches

### C++ Idle Config Struct (flashhead.hpp)

```cpp
namespace flashhead {

struct IdleWeighting {
  std::string idle_id;
  float weight = 1.0f;  // relative weight; normalized at runtime
};

struct IdleConfigPerMood {
  std::vector<IdleWeighting> idles;
  float accent_frequency = 0.5f;  // 0.0-1.0; 0.5 = default frequency
};

struct IdleConfig {
  bool enabled = false;
  std::string strategy = "weighted-random";  // or "sequential"
  std::map<std::string, IdleConfigPerMood> per_mood;
  std::string default_fallback = "allow_all";  // or "none"
};

class FlashHeadModelSlot {
  // ... existing members ...
  IdleConfig idle_config_;
  
  // Load from manifest
  void load_idle_config(const nlohmann::json& config_json);
  
  // Modified selection algorithm
  std::string select_next_idle_clip_id_with_config(
    const std::string& primary_mood,
    std::vector<std::string>& pool);
};

}  // namespace flashhead
```

### Weighted Selection Helper (flashhead.cpp)

```cpp
// Extend or replace ShuffledBag for weighted selection
class WeightedRandomBag {
 public:
  void add_weighted(const std::vector<IdleWeighting>& items) {
    weighted_items_.clear();
    weighted_items_ = items;
    // Normalize weights: sum to max_weight (or 1.0)
    float sum = 0.0f;
    for (const auto& item : weighted_items_) {
      sum += item.weight;
    }
    if (sum > 0.0f) {
      for (auto& item : weighted_items_) {
        item.weight /= sum;  // Now in [0, 1]
      }
    }
  }
  
  std::string next(std::mt19937& rng) {
    std::uniform_real_distribution<float> dist(0.0f, 1.0f);
    float u = dist(rng);
    float cumsum = 0.0f;
    for (const auto& item : weighted_items_) {
      cumsum += item.weight;
      if (u < cumsum) return item.idle_id;
    }
    return weighted_items_.empty() ? "" : weighted_items_.back().idle_id;
  }
  
 private:
  std::vector<IdleWeighting> weighted_items_;
};
```

### FlashHead Selection Logic (flashhead.cpp)

```cpp
std::string FlashHeadModelSlot::select_next_idle_clip_id(bool& is_oneshot_out) {
  is_oneshot_out = false;
  
  // ... existing logic (pending gestures, dynamic clips) ...
  
  // After filtering to `pool` and scoring by mood/playback_style:
  if (idle_config_.enabled) {
    auto mood_config_it = idle_config_.per_mood.find(primary);
    if (mood_config_it != idle_config_.per_mood.end()) {
      const auto& cfg = mood_config_it->second;
      
      // Filter pool to custom idles
      std::vector<std::string> custom_pool;
      for (const auto& idle_w : cfg.idles) {
        if (std::find(pool.begin(), pool.end(), idle_w.idle_id) != pool.end()) {
          custom_pool.push_back(idle_w.idle_id);
        }
      }
      
      if (!custom_pool.empty()) {
        pool = custom_pool;
        
        // Apply weighted selection
        if (idle_config_.strategy == "weighted-random") {
          WeightedRandomBag wbag;
          wbag.add_weighted(cfg.idles);
          return wbag.next(pace_rng_);
        }
      } else if (idle_config_.default_fallback == "none") {
        // Error: no custom idles available, fall back to empty
        return {};
      }
      // else default_fallback == "allow_all": continue with full pool
      
      // Apply accent frequency modifier
      if (cfg.accent_frequency > 0.0f && cfg.accent_frequency < 1.0f) {
        base_cycles_remaining_ -= accent_pace(energy_) * cfg.accent_frequency;
      }
    }
  }
  
  // Continue with existing round-robin/shuffled selection:
  return base_bag_.next(pool, pace_rng_);
}
```

### Python Studio API (studio/motions.py)

```python
def get_idle_config(slug: str, banks_dir: Path) -> dict:
    """Fetch idle config for avatar."""
    manifest = _studio_bank_manifest(banks_dir, slug)
    return manifest.get("idle_config", {"enabled": False}) if manifest else {}

def update_idle_config(slug: str, banks_dir: Path, config: dict) -> bool:
    """Save idle config to manifest."""
    manifest = _studio_bank_manifest(banks_dir, slug)
    if not manifest:
        return False
    
    # Validate config
    errors = validate_idle_config(manifest, config)
    if errors:
        raise ValueError(f"Invalid idle config: {errors}")
    
    manifest["idle_config"] = config
    mf_path = banks_dir / f"{slug}_wander_manifest.json"
    mf_path.write_text(json.dumps(manifest, indent=2) + "\n")
    return True

def validate_idle_config(manifest: dict, config: dict) -> list[str]:
    """Validate that all referenced idle IDs exist."""
    errors = []
    if not isinstance(config, dict):
        return ["idle_config must be a dict"]
    
    available_ids = {c["id"] for c in manifest.get("clips", [])}
    
    for mood, mood_cfg in config.get("per_mood", {}).items():
        if not isinstance(mood_cfg, dict):
            errors.append(f"Config for mood '{mood}' must be a dict")
            continue
        
        for idle in mood_cfg.get("idles", []):
            idle_id = idle.get("id", "")
            if idle_id not in available_ids:
                errors.append(f"Mood '{mood}' references unknown idle '{idle_id}'")
            weight = idle.get("weight", 1.0)
            if not (0.0 < weight <= 10.0):
                errors.append(f"Idle '{idle_id}' has invalid weight {weight}")
        
        freq = mood_cfg.get("accent_frequency", 0.5)
        if not (0.0 < freq <= 1.0):
            errors.append(f"Mood '{mood}' has invalid accent_frequency {freq}")
    
    return errors
```

---

## Decision Matrix: When to Use Each Strategy

| Scenario | Strategy | Why |
|----------|----------|-----|
| "Show only calm idles for this avatar" | Filtered list (Option 1) | Simple, direct control |
| "80% warm, 20% curious idles" | Weighted random (Option 1) | Weights handle probability |
| "Reuse same idle set across 5 moods" | Named sets (Option 2) | Reduces duplication |
| "Pick idles based on conversation topic" | AI-assisted (Option 3) | Context-aware, premium feature |
| "Gradually introduce new idles" | Sequential (Option 1 variant) | Predictable order for testing |

**Recommendation:** Start with **Option 1 (filtered + weighted)**. It covers 95% of use cases. Add Option 2 (named sets) if many avatars share idle patterns. Option 3 (AI) is a future enhancement for premium avatars.

---

## Fallback Behavior

**What happens if config references a missing idle?**
- Graceful fallback: That idle is skipped; other configured idles are still used
- If ALL configured idles are missing: Fall back to default algorithm (use all available idles)
- Logged as warning so creator is notified to update config

**What if no idle config exists?**
- Current algorithm runs unchanged (backward compatible)

**What if config is malformed JSON?**
- Logged as error; default algorithm runs; user sees "Config error" in UI

---

## User Flow (Studio UI)

```
1. Creator opens Studio → Avatar Design → Motions tab
2. Sees new "Idle Customization" section (collapsed by default)
3. Clicks "Enable Custom Idle Selection"
4. Sees list of moods (warm, curious, smile, etc.)
5. For each mood, sees checkboxes for available idles:
   ☐ idle-warm       [━━━━━ 1.0x]  ← weight slider
   ☐ idle-breath     [━━ 0.5x]
   ☐ idle-shrug      [━ 0.3x]
   
   Accent frequency: [━━━━━ 50%]  ← controls how often gestures break up rest
   
6. Clicks "Save" → Avatar manifest updated with idle_config
7. When avatar goes live, FlashHead reads config and respects it
8. Creator can toggle on/off or reset to defaults at any time
```

---

## Common Questions

**Q: Will adding idle config slow down idle selection?**
A: No. Filtering + weighting adds <0.5 ms per selection (negligible vs 40 ms frame time).

**Q: Can I change idle config while avatar is live?**
A: Not recommended (would take effect on next idle request). Best practice: change during design phase.

**Q: What if I remove an idle but config still references it?**
A: Graceful fallback. That idle is skipped; other configured idles continue. Creator gets warning to update config.

**Q: Can I use accents (one-shot gestures) in idle config?**
A: Not directly. Accents are controlled by `accent_frequency` (how often they interrupt rest). To guarantee an accent plays, use the motion request API (user clicks gesture button).

**Q: How do I export/import idle configs with avatars?**
A: Idle config is part of avatar manifest, so it's included in full avatar export (see AVATAR_EXPORT_IMPORT_ADVISORY.md).

**Q: Can multiple users customize the same avatar's idles?**
A: Yes, in the future. For now, only avatar creator can edit idles. Would need permission system (see AVATAR_VISIBILITY_CONTROL_ADVISORY.md).

---

## Monitoring & Telemetry

**Track during deployment:**
- Number of avatars with custom idle configs
- Average config size (idles per mood)
- Idle selection latency (p50, p95, p99)
- Fallback rate (config references missing idle)

**Success criteria:**
- <1% fallback rate after 2 weeks
- P99 idle selection latency ≤ 1 ms
- >50% of active creators enable feature within 1 month

---

## Files to Change

| File | Lines | Purpose |
|------|-------|---------|
| `/workspace/sparklive/tools/compile_entity_pack.py` | 220-280 | Preserve idle config during compilation |
| `/workspace/sparklive/studio/builder.py` | +50 | Add validation; save to manifest |
| `/workspace/sparklive/studio/motions.py` | +100 | API endpoints for get/update idle config |
| `/workspace/sparklive/web/index.html` | +200 | UI form for idle customization |
| `/workspace/glitter/sparkles/flashhead/flashhead.hpp` | +30 | IdleConfig struct, member variable |
| `/workspace/glitter/sparkles/flashhead/flashhead.cpp` | +150 | Load config, modify selection logic, weighted bag |

**Total code changes:** ~700 lines (mostly in FlashHead C++, some Python UI)

---

## Next Steps

1. **Review this plan** with team (1 day)
2. **Implement Phase 1** (schema) → Merge behind feature flag (1-2 days)
3. **Implement Phase 2** (FlashHead) → Internal testing (3-5 days)
4. **Implement Phase 3** (UI) → Staged rollout (2-3 days)
5. **Phase 4** (testing) → Production deployment (2 days)

**Timeline:** ~2 weeks for full feature (can parallelize phases 1-2 and 2-3).

