# Idle Motion Customization System Design

## Executive Summary

The SparkLive architecture currently selects idle motions (animations avatars display while waiting/not speaking) through a sophisticated algorithmic approach in FlashHead's `select_next_idle_clip_id()` function. The system prioritizes base idles (marked with `is_base_idle=true`), rotates through available moods, and intersperses accent clips (one-shot gestures) every 45-75 seconds based on energy levels.

This advisory covers how to extend this system to support **per-avatar customizable idle motion lists** with optional **weighting/probability control**, allowing creators to:
1. Define which idles appear for each avatar
2. Control how often specific idles are shown (optional weighting)
3. Randomly or sequentially cycle through custom idle lists
4. Set "always show" idles vs. weighted selections

---

## Current Idle Motion Architecture

### 1. Idle Metadata and Selection Criteria

**Where idle definitions live:**
- **Studio creation:** `/workspace/sparklive/studio/motions.py:92-135` — Defines base idles (marked with `is_base_idle=True`)
- **Pack compilation:** `/workspace/sparklive/tools/compile_entity_pack.py:220-280` — Encodes idle clips into `wander_bank.safetensors` and `wander_manifest.json`
- **Avatar manifest:** `<entity>_wander_manifest.json` contains:
  ```json
  {
    "schema_version": 2,
    "pack_tier": "core" | "full" | "minimal",
    "idle_mood_families": {
      "neutral": ["warm"],
      "smile": ["warm", "curious"],
      "think": ["warm"]
    },
    "clips": [
      {
        "id": "idle-warm",
        "mood": "warm",
        "category": "idle",
        "is_base_idle": true,
        "one_shot": false,
        "bookended": true,
        "playback_style": "presence-tape",
        "duration_secs": 3.5,
        "num_frames_25fps": 88,
        "num_latents": 4,
        "num_chunks": 1
      },
      // ... more clips
    ]
  }
  ```

**Current idle selection algorithm** (FlashHead: `/workspace/glitter/sparkles/flashhead/flashhead.cpp:1627-1810`):
1. **Pending gestures first:** Check explicit motion requests (user clicked a gesture button)
2. **Dynamic clips:** If forged LTX-2.5 clips exist, consider them alongside static bank
3. **Mood family prioritization:** Get allowed idles for current mood from `idle_mood_families`
4. **Rest cycles:** Determine how many frames to hold the same base idle (45-75 seconds based on energy)
5. **Accent placement:** Every cycle, decide whether to show an accent (one-shot gesture) or rest (repeating idle)
6. **Clip pool scoring:** Among available base idles, score by:
   - `mood == primary` (4 points)
   - `playback_style == "presence-tape"` or contains "presence" (2 points)
   - Highest scoring idles get sampled with rotation (round-robin)
7. **Shuffled order:** `base_bag_.next()` and `accent_bag_.next()` use a shuffled random selector to avoid repetition

**Key state tracking:**
- `idle_clip_cursor_`: Index that cycles through selected pool
- `base_cycles_remaining_`: How many frames until next accent
- `last_idle_was_accent_`: Prevents consecutive accents
- `dynamic_idle_mood_`: Current mood for dynamic clip selection
- `pace_rng_`: Random generator seeded by user energy level

### 2. How Motion Requests Flow

```
User clicks gesture in web UI
  ↓
/v1/live/{id}/motion POST → clip ID + mood
  ↓
Bridge/gateway queues gesture → pending_gestures_ deque
  ↓
FlashHead.select_next_idle_clip_id() checks pending_gestures_ first
  ↓
If pending, pop and return that clip (one-shot)
  ↓
Otherwise proceed with idle selection algorithm
```

### 3. Where Idle Selection Happens

| Component | File | Role |
|-----------|------|------|
| Studio | `studio/motions.py` | Define base idles with metadata |
| Pack Compiler | `tools/compile_entity_pack.py` | Encode videos, build manifest with `is_base_idle` flags |
| Avatar Manifest | `<entity>_wander_manifest.json` | Static list of available idles + mood families |
| FlashHead Engine | `sparkles/flashhead/flashhead.cpp:1627-1810` | **Runtime idle selection algorithm** |
| Gateway/Bridge | `bridge/embodiment.py` | Stream emotions/moods that influence `mood_` parameter |
| Avatar Server | `src/avatar_server.cpp:2770` | Request idle from FlashHead when speech ends |

---

## Design: Per-Avatar Idle Customization

### Option 1: Minimal Change — Avatar Config Extension (Recommended)

**Concept:** Add an optional `idle_config` section to the avatar manifest that specifies which idles to use and their weights.

**Manifest extension:**
```json
{
  "schema_version": 2,
  "pack_tier": "core",
  "idle_mood_families": {
    "neutral": ["warm"],
    "smile": ["warm", "curious"]
  },
  "idle_config": {
    "enabled": true,
    "strategy": "weighted-random" | "sequential" | "smart",
    "per_mood": {
      "warm": {
        "idles": [
          { "id": "idle-warm", "weight": 1.0 },
          { "id": "idle-breath", "weight": 0.5 },
          { "id": "idle-shrug", "weight": 0.3 }
        ],
        "accent_frequency": 0.5
      },
      "smile": {
        "idles": [
          { "id": "smile", "weight": 1.0 },
          { "id": "idle-warm", "weight": 0.7 }
        ],
        "accent_frequency": 0.6
      }
    },
    "default_fallback": "allow_all"
  }
}
```

**Behavior:**
- If `idle_config.enabled = false`, use current algorithm (backward compatible)
- If enabled, only idles listed in `idle_config.per_mood[mood_name].idles` are shown
- `weight` controls probability (normalized across the list; `weight: 1.0` is 2x more likely than `weight: 0.5`)
- `accent_frequency` modifies how often accents (one-shot gestures) break up rest cycles (0.5 = half as often)
- `default_fallback: "allow_all"` means if a mood has no custom config, fall back to all available idles
- `default_fallback: "none"` means if a mood has no custom config, don't show idles (error/warning only)

**Where to modify:**
1. Update pack compiler to preserve `idle_config` if present in source manifest (or create empty stub)
2. Update studio builder to allow editing idle config (UI form in motions panel)
3. Update FlashHead's `select_next_idle_clip_id()` to:
   - Load `idle_config` from avatar manifest
   - If enabled, filter available pool to only listed idles
   - Apply weighting when picking from pool (instead of pure rotation)

### Option 2: Named Idle Lists (Advanced)

**Concept:** Allow creators to define named idle "sets" and assign them to moods or avatar states.

```json
{
  "idle_config": {
    "enabled": true,
    "idle_sets": {
      "calm": {
        "idles": [
          { "id": "idle-warm", "weight": 1.0 },
          { "id": "idle-breath", "weight": 0.4 }
        ]
      },
      "energetic": {
        "idles": [
          { "id": "idle-fidget", "weight": 1.0 },
          { "id": "idle-shrug", "weight": 0.8 },
          { "id": "idle-nod", "weight": 0.6 }
        ]
      },
      "thoughtful": {
        "idles": [
          { "id": "idle-think", "weight": 1.0 },
          { "id": "idle-breath", "weight": 0.5 }
        ]
      }
    },
    "mood_to_set": {
      "warm": "calm",
      "curious": "thoughtful",
      "playful": "energetic",
      "smile": "energetic"
    }
  }
}
```

**Benefit:** Reusable sets (useful if many moods should share idles), easier to tweak globally.
**Drawback:** Adds indirection; schema becomes larger.

### Option 3: AI-Assisted Idle Selection (Speculative)

**Concept:** Use Qwen or FlashHead to decide which idle fits best given conversation context.

**Flow:**
1. Gateway captures last N chat messages + current mood + topic
2. Passes to Qwen: "Given conversation about [topic], current mood [mood], which idle would fit best? Choose from: [idle list]"
3. Qwen returns top 3 recommendations + weighting
4. FlashHead uses that weighting for next idle cycle

**Requires:** Qwen integration with low latency (100 ms decision window); may add complexity; best for premium avatars only.

---

## Implementation Strategy (Option 1 Recommended)

### Phase 1: Schema & Manifest Storage

**Changes:**
1. **Compiler:** Update `/workspace/sparklive/tools/compile_entity_pack.py` around line 280:
   - Preserve `idleConfig` from source pack manifest if present
   - Validate that referenced idle IDs exist in clips
   - Merge into output `_wander_manifest.json`

2. **Builder/Studio:** Update `/workspace/sparklive/studio/builder.py`:
   - Add UI form in motions panel to edit `idle_config`
   - Validate selections (all idles must exist in bank)
   - Update manifest on save

3. **Validation:** Add helper function:
   ```python
   def validate_idle_config(manifest: dict, idle_config: dict) -> list[str]:
       """Return list of errors if idle_config references non-existent clips."""
       errors = []
       available_ids = {c["id"] for c in manifest.get("clips", [])}
       for mood, cfg in idle_config.get("per_mood", {}).items():
           for idle in cfg.get("idles", []):
               if idle["id"] not in available_ids:
                   errors.append(f"Mood '{mood}' references unknown idle '{idle['id']}'")
           if not (0.0 < cfg.get("accent_frequency", 0.5) <= 1.0):
               errors.append(f"Mood '{mood}' has invalid accent_frequency")
       return errors
   ```

### Phase 2: FlashHead Integration

**Changes to `/workspace/glitter/sparkles/flashhead/flashhead.cpp`:**

1. **Add member variables** (around line 300 of class definition):
   ```cpp
   struct IdleConfig {
     bool enabled = false;
     float accent_frequency = 0.5;
     std::map<std::string, std::vector<std::pair<std::string, float>>> per_mood_idles;
     std::string strategy = "weighted-random";  // or "sequential"
   };
   IdleConfig idle_config_;
   ```

2. **Load config** in `load_entity_manifest()`:
   ```cpp
   if (const auto* cfg = manifest_json.FindMember("idle_config"); 
       cfg && cfg->value.IsObject()) {
     idle_config_.enabled = cfg->value.FindMember("enabled")->value.GetBool();
     // Parse per_mood_idles from cfg->value...
   }
   ```

3. **Modify `select_next_idle_clip_id()`** around line 1700:
   ```cpp
   // After filtering to `pool` but before calling base_bag_.next():
   if (idle_config_.enabled) {
     std::vector<std::string> custom_pool;
     const auto& mood_idles = idle_config_.per_mood_idles[primary];  // e.g., "warm"
     
     // Filter `pool` to only include idles in custom_pool
     for (const auto& [idle_id, weight] : mood_idles) {
       if (std::find(pool.begin(), pool.end(), idle_id) != pool.end()) {
         custom_pool.push_back(idle_id);
       }
     }
     
     if (!custom_pool.empty()) {
       pool = custom_pool;
       // Apply weighting if strategy == "weighted-random"
       // base_bag_.next() already does weighted selection if we prepare pool correctly
     }
     
     // Adjust accent frequency
     if (idle_config_.strategy == "sequential") {
       base_cycles_remaining_ -= accent_pace(energy_) * idle_config_.accent_frequency;
     }
   }
   ```

4. **Weighted selection:** Extend `ShuffledBag<T>::next()` to handle weights:
   ```cpp
   class WeightedShuffledBag {
     void add(const std::string& id, float weight);
     std::string next(std::mt19937& rng);
   };
   
   // In select_next_idle_clip_id():
   WeightedShuffledBag custom_bag;
   for (const auto& [idle_id, weight] : idle_config_.per_mood_idles[primary]) {
     if (std::find(pool.begin(), pool.end(), idle_id) != pool.end()) {
       custom_bag.add(idle_id, weight);
     }
   }
   return custom_bag.next(pace_rng_);
   ```

### Phase 3: Web UI & API

**Changes:**

1. **Studio motions panel** (`/workspace/sparklive/studio/motions.py` → web UI):
   - Add "Idle Customization" section below motion list
   - Per-mood checkboxes or multi-select for which idles show
   - Slider or input for each idle's weight (0.1–2.0)
   - Toggle "Use custom idle config" on/off

2. **API endpoints** (extend existing `/v1/studio/motion` APIs):
   - `POST /v1/studio/{slug}/idle-config` — Update idle config
   - `GET /v1/studio/{slug}/idle-config` — Fetch current config
   - Validate on save (server-side)

3. **Web display** (`/workspace/sparklive/web/index.html`):
   - Show current idle config in info panel
   - Allow quick toggle of which moods use custom idles
   - Preview text: "Using 3 custom idles for Warm mood"

### Phase 4: Testing & Validation

**Test cases:**

1. **Backward compatibility:** Avatar with no `idle_config` → behaves as before ✓
2. **Empty idle list:** Mood with no custom idles → falls back to all available ✓
3. **Weight normalization:** Weights [1, 0.5, 0.25] → 50%, 25%, 12.5% probability ✓
4. **Accent frequency:** 0.3 → accents appear 70% less often ✓
5. **Mixed:** Some moods custom, others default → custom moods use config, others use all idles ✓
6. **Missing idle:** `idle_config` references deleted idle → gracefully fall back ✓
7. **Persistence:** Create avatar, set idle config, reload studio → config preserved ✓

---

## Data Flow Diagram

```
Avatar Created/Modified
  ↓
Studio UI: motions.py form
  ↓
User defines idle_config (per mood, weights, frequency)
  ↓
Builder saves to manifest
  ↓
Pack compiler encodes to wander_manifest.json
  ↓
FlashHead loads manifest on startup
  ↓
During call:
  - User speaks → mood set to "warm"
  - Speech ends → request_idle() triggered
  - select_next_idle_clip_id() called
  - Checks idle_config.per_mood["warm"]
  - Filters available idles to custom list
  - Samples from list with weights
  - Returns idle clip ID
  ↓
Avatar displays selected idle
```

---

## UI Mockup (Studio Motions Panel)

```
┌─── MOTIONS PANEL ────────────────────────┐
│                                          │
│ [Motion List] [Express] [Idle Config]    │
│                                          │
│ ✓ Use Custom Idle Config                 │
│                                          │
│ WARM MOOD                                │
│  ☐ idle-warm       [━━━━━━━━ 1.0x]      │
│  ☐ idle-breath     [━━━━ 0.5x]          │
│  ☐ idle-shrug      [━━ 0.3x]            │
│  Accent frequency: [━━━━━━━━ 50%]       │
│                                          │
│ SMILE MOOD                               │
│  ☐ smile           [━━━━━━━━ 1.0x]      │
│  ☐ idle-warm       [━━━━━ 0.7x]         │
│  Accent frequency: [━━━━━━━━ 60%]       │
│                                          │
│ ⊕ Add mood  [Reset to Defaults]          │
│                                          │
└──────────────────────────────────────────┘
```

---

## Considerations & Trade-offs

| Aspect | Option 1 (Config) | Option 2 (Named Sets) | Option 3 (AI) |
|--------|-------------------|----------------------|---------------|
| **Complexity** | Low | Medium | High |
| **Performance** | No overhead | No overhead | 100 ms latency |
| **Flexibility** | Per-mood control | Reusable sets | Context-aware |
| **User UX** | Simple form | Slightly more complex | Invisible to user |
| **Storage** | ~200 bytes/avatar | ~300 bytes/avatar | Requires inference |
| **Recommended** | ✓ Start here | Advanced feature | Future enhancement |

---

## Questions for Implementation

1. **Weight interpretation:** Should weights be probabilities (sum to 1) or just relative ratios? (Recommend: relative ratios, normalized at runtime)
2. **Fallback behavior:** If mood has no custom idles, should we show ANY idle or NO idle? (Recommend: show all available)
3. **Accent control:** Should `accent_frequency` be per-mood or global? (Recommend: per-mood for maximum control)
4. **Persistence:** Should idle config survive avatar edits (like motion additions)? (Recommend: yes, persist unless explicitly reset)
5. **UI location:** Should idle config be in studio (batch edit) or in gallery/avatar settings (quick toggle)? (Recommend: both — studio for detailed, gallery for quick)

---

## Migration Path

1. **Day 0:** Merge Phase 1 (schema + compiler) — no behavior change, backward compatible
2. **Day 1-7:** Implement Phase 2 (FlashHead logic) — toggle with `idle_config.enabled`
3. **Day 8-14:** Add Phase 3 (UI) — initially hidden; opt-in via settings flag
4. **Day 15+:** Monitor telemetry; expose UI to all users if stable

---

## References

- **Idle metadata:** `/workspace/sparklive/studio/motions.py:92-135`
- **Selection algorithm:** `/workspace/glitter/sparkles/flashhead/flashhead.cpp:1627-1810`
- **Manifest format:** `/workspace/sparklive/tools/compile_entity_pack.py:220-280`
- **Avatar server requests:** `/workspace/glitter/src/avatar_server.cpp:2770`
- **Mood tracking:** `/workspace/sparklive/bridge/embodiment.py:40-110`
- **Pack structure:** `/workspace/sparklive/tools/compile_entity_pack.py` (complete encoder)

