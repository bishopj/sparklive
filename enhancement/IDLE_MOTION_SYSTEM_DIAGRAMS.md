# Idle Motion Customization - Visual System Architecture

## Current Idle Motion Selection Flow

```
┌─────────────────────────────────────────────────────────────────────┐
│                        AVATAR DESIGN TIME                           │
└─────────────────────────────────────────────────────────────────────┘

Studio: motions.py (Developer defines)
┌────────────────────────────────────────┐
│ BASE IDLES (is_base_idle=true)         │
│ ├─ idle-warm      (warm mood, 3.5 sec) │
│ ├─ idle-curious   (curious mood)       │
│ ├─ idle-think     (think mood)         │
│ ├─ idle-breath    (warm mood)          │
│ ├─ idle-fidget    (fidget mood)        │
│ └─ ... (12 total base idles)           │
│                                        │
│ MOODS & FAMILIES                       │
│ idle_mood_families = {                 │
│   "neutral": ["warm"],                 │
│   "smile": ["warm", "curious"],        │
│   "think": ["warm", "curious"],        │
│   ...                                  │
│ }                                      │
└────────────────────────────────────────┘
         ↓ Compile
Pack Compiler: compile_entity_pack.py
┌────────────────────────────────────────┐
│ wander_manifest.json (Output)          │
│ ├─ clips[]  (all idles + moods)        │
│ │  └─ {id, mood, is_base_idle, ...}   │
│ ├─ idle_mood_families                  │
│ └─ idle_config (NEW - optional)        │
│    ├─ enabled: true/false              │
│    ├─ strategy: "weighted-random"      │
│    └─ per_mood: {                      │
│         warm: {idles: [...], weights}  │
│         smile: {idles: [...], weights} │
│       }                                │
└────────────────────────────────────────┘
         ↓ Stored with
wander_bank.safetensors (video latents)


┌─────────────────────────────────────────────────────────────────────┐
│                        RUNTIME: DURING CALL                         │
└─────────────────────────────────────────────────────────────────────┘

Avatar Server (C++)
avatar_server.cpp:2770
┌─────────────────────────────────────────┐
│ Speech ends → request_idle()            │
│ Message to FlashHead: "request_idle" {} │
└─────────────────────────────────────────┘
         ↓
FlashHead Idle Selection
sparkles/flashhead/flashhead.cpp:1627-1810
┌──────────────────────────────────────────────────────────────┐
│ select_next_idle_clip_id(mood="warm")                        │
│                                                              │
│ 1. Check pending_gestures_ (user clicked gesture)           │
│    └─ Found? Return that one-shot clip immediately         │
│                                                              │
│ 2. If idle_config.enabled = true:                           │
│    a. Load per_mood["warm"] config                          │
│    b. Filter available idles to config list                 │
│    c. Apply weights [1.0, 0.5, 0.3] → probabilities        │
│    d. Adjust accent_frequency (how often gestures appear)   │
│                                                              │
│ 3. Otherwise use default algorithm:                         │
│    a. Get allowed idles from idle_mood_families             │
│    b. Score by mood match (4 pts) + presence (2 pts)        │
│    c. Round-robin through scored idles                      │
│    d. Shuffle to avoid repetition                           │
│                                                              │
│ 4. Check rest cycle (45-75 sec) → show accent or rest?      │
│    └─ Rest: return base idle (continuous animation)         │
│    └─ Accent: return one-shot gesture (breaks monotony)     │
│                                                              │
│ RETURN: idle_clip_id (e.g., "idle-warm")                    │
└──────────────────────────────────────────────────────────────┘
         ↓
Display on Avatar
┌──────────────────────────────────────────┐
│ FlashHead decodes & streams video:       │
│ - Gets latent from wander_bank           │
│ - VAE decode 24-33 frame chunk           │
│ - Lip-sync audio (Parakeet zero-latency) │
│ - Lip-sync voice (Drama 3 prosody)       │
│ - 25 fps video stream to web client      │
└──────────────────────────────────────────┘
         ↓
Web Client (60 fps)
┌──────────────────────────────────────────┐
│ Render avatar video frame stream         │
│ Smooth gentle idle until next motion     │
└──────────────────────────────────────────┘
```

---

## State Machine: Idle Selection

```
                          ┌─────────────────┐
                          │  SPEECH ACTIVE  │
                          │ (Mouth moving)  │
                          └────────┬────────┘
                                   │
                        Speech ends (silent.length > 100ms)
                                   │
                                   ↓
                          ┌─────────────────┐
                   ┌──────│  IDLE REQUEST   │──────┐
                   │      │ Check pending   │      │
                   │      │  gestures first │      │
                   │      └─────────────────┘      │
                   │                               │
              Found         No pending              │
              gesture           gestures            │
                   │                               │
                   ↓                               ↓
            ┌──────────────┐          ┌────────────────────┐
            │ GESTURE MODE │          │  IDLE SELECTION    │
            │ (one-shot)   │          │ Activate config?   │
            └──────┬───────┘          └────────┬───────────┘
                   │                           │
                   │                      Yes  │
            ┌──────────────┐          ┌────────▼──────┐
            │   Return:    │          │  Filter idles  │
            │  gesture_id  │          │  Apply weights │
            └──────┬───────┘          └────────┬───────┘
                   │                           │
                   │        ┌──────────────────┘
                   │        │
                   │        ↓
                   │   ┌─────────────────┐
                   │   │ Score by mood   │
                   │   │ Shuffle pool    │
                   │   │ Check rest time │
                   │   └────────┬────────┘
                   │            │
                   │      ┌─────┴──────┐
                   │      │            │
                   │   REST      ACCENT
                   │   TIME      TIME
                   │      │            │
                   │      ↓            ↓
                   │  Return base  Return
                   │   idle (rpt)  one-shot
                   │      │            │
                   └──────┴────────┬───┘
                                   │
                                   ↓
                          ┌─────────────────┐
                          │  DISPLAY IDLE   │
                          │ 25fps video →   │
                          │  Web client     │
                          └────────┬────────┘
                                   │
                                   ↓
                          ┌─────────────────┐
                   ┌──────│ WAIT FOR NEXT   │
                   │      │  REQUEST        │
                   │      └─────────────────┘
                   │
                   │   New user input?
              ┌────┴──────┐
              │           │
          YES │           │ NO
              │           │
              ↓           └──────┐
         Process          Reque- │
         input            st next
              │            idle  │
              │                  │
              └────────┬─────────┘
                       │
                       ↓
                  Loop back
```

---

## Comparison: Before vs. After Custom Idle Config

### BEFORE: Automatic Selection Only

```
Avatar: Warm Mood                Avatar: Smile Mood
├─ Available idles:              ├─ Available idles:
│  ├─ idle-warm (always used)    │  ├─ smile (not warm, so...fallback)
│  ├─ idle-curious (unused)      │  ├─ idle-warm (falls back to warm)
│  ├─ idle-think (unused)        │  └─ idle-curious (unused)
│  └─ idle-shrug (unused)        │
│                                │
└─ Behavior:                     └─ Behavior:
   - Rotates: warm → warm →...      - Rotates: warm → warm →...
   - Every ~1 min: gesture          - Every ~1 min: gesture
   - User gets: Same idle loop!     - User gets: Same idle loop!
```

**Problem:** Only one idle showing (the mood-matched one). User finds it repetitive.

### AFTER: Custom Idle Config

```
Avatar: Warm Mood (Custom Config)      Avatar: Smile Mood (Custom Config)
├─ Configured idles:                   ├─ Configured idles:
│  ├─ idle-warm      (weight: 1.0)     │  ├─ smile         (weight: 1.0)
│  ├─ idle-breath    (weight: 0.5)     │  ├─ idle-curious  (weight: 0.6)
│  ├─ idle-shrug     (weight: 0.3)     │  └─ idle-warm     (weight: 0.4)
│  └─ idle-fidget    (weight: 0.2)     │
│                                      │
└─ Selection algorithm:               └─ Selection algorithm:
   - Normalize weights                   - Normalize weights
   - Calculate probabilities:            - Calculate probabilities:
     • idle-warm:   50% (1.0/2.0)        • smile:    50% (1.0/2.0)
     • idle-breath: 25% (0.5/2.0)        • curious:  30% (0.6/2.0)
     • idle-shrug:  15% (0.3/2.0)        • warm:     20% (0.4/2.0)
     • idle-fidget: 10% (0.2/2.0)        
   - Shuffle & rotate                   - Shuffle & rotate
   - User gets: Varied, natural idle    - User gets: Mood-matched variety
```

**Benefit:** More natural, less repetitive. Creator controls exact experience.

---

## Idle Selection Decision Tree

```
┌─────────────────────────────────────────────────────┐
│ Speech ended → request_idle() called                │
└─────────────┬───────────────────────────────────────┘
              │
              ↓
        ┌──────────────┐
        │ Pending      │
        │ gestures?    │
        └──┬────────┬──┘
           │        │
         YES        NO
           │        │
           ↓        ↓
      Return    Load avatar
      gesture   manifest
           │        │
           │        ↓
           │    ┌──────────────┐
           │    │ idle_config  │
           │    │ enabled?     │
           │    └──┬────────┬──┘
           │       │        │
           │      YES       NO
           │       │        │
           │       ↓        ↓
           │   Load per-  Use all idles
           │   mood cfg    for this mood
           │       │        │
           │       ↓        ↓
           │   Filter     Score by
           │   to custom  mood & style
           │   idles      │
           │       │      │
           │       ↓      │
           │   Normalize  │
           │   weights    │
           │       │      │
           │       ↓      │
           │   Build      │
           │   weighted   │
           │   pool       │
           │       │      │
           └───────┼──────┘
                   │
                   ↓
            ┌──────────────┐
            │ Accent time? │
            │ (Gesture now)│
            └──┬────────┬──┘
               │        │
              YES       NO
               │        │
               ↓        ↓
            Return   Return
            accent   base
            pool     idle
                     pool
               │        │
               └────┬───┘
                    │
                    ↓
            ┌──────────────┐
            │ Shuffle pool │
            │ Select next  │
            └──────┬───────┘
                   │
                   ↓
            ┌──────────────┐
            │ Return clip  │
            │ ID to video  │
            └──────────────┘
```

---

## Configuration File Structure

```json
{
  "schema_version": 2,
  "pack_tier": "core",
  "entity": "my_avatar",
  "display_name": "My Avatar",
  "fps": 25,
  "resolution": 512,
  
  "idle_mood_families": {
    "neutral": ["warm"],
    "warm": ["warm"],
    "curious": ["warm", "curious"],
    "smile": ["warm", "smile"],
    "think": ["warm", "curious"]
  },
  
  "idle_config": {
    "enabled": true,
    "strategy": "weighted-random",
    "default_fallback": "allow_all",
    
    "per_mood": {
      "warm": {
        "idles": [
          { "id": "idle-warm", "weight": 1.0 },
          { "id": "idle-breath", "weight": 0.5 },
          { "id": "idle-shrug", "weight": 0.3 },
          { "id": "idle-fidget", "weight": 0.2 }
        ],
        "accent_frequency": 0.5
      },
      
      "smile": {
        "idles": [
          { "id": "smile", "weight": 1.0 },
          { "id": "idle-curious", "weight": 0.6 },
          { "id": "idle-warm", "weight": 0.4 }
        ],
        "accent_frequency": 0.6
      },
      
      "curious": {
        "idles": [
          { "id": "idle-curious", "weight": 1.0 },
          { "id": "idle-breath", "weight": 0.4 }
        ],
        "accent_frequency": 0.7
      }
    }
  },
  
  "clips": [
    {
      "id": "idle-warm",
      "mood": "warm",
      "category": "idle",
      "one_shot": false,
      "is_base_idle": true,
      "bookended": true,
      "playback_style": "presence-tape",
      "duration_secs": 3.5,
      "num_frames_25fps": 88
    },
    // ... more clips ...
  ]
}
```

---

## Effort & Timeline Matrix

```
                   EFFORT        DURATION      RISK
                   ──────        ────────      ────

PHASE 1:
Schema & Storage   30 hrs        1-2 days      LOW
├─ Compiler        10 hrs
├─ Validation      10 hrs
└─ Tests           10 hrs

PHASE 2:
FlashHead Engine   80 hrs        3-5 days      MEDIUM
├─ Struct/member   10 hrs
├─ Config parser   15 hrs
├─ Selection logic 40 hrs        ← Complex weighting
├─ Weighted bag    10 hrs
└─ Tests           5 hrs

PHASE 3:
UI & API           60 hrs        2-3 days      MEDIUM
├─ Backend API     15 hrs
├─ Studio UI       30 hrs        ← Form validation
├─ Web UI update   10 hrs
└─ Tests           5 hrs

PHASE 4:
Testing & Rollout  40 hrs        2 days        LOW
├─ Unit tests      10 hrs
├─ Integration     15 hrs
├─ Performance     10 hrs
└─ Deployment      5 hrs

TOTAL:             210 hrs       8-12 days     LOW-MED
                   (~5-6 weeks   (can run      (Phase 1-2
                    if sequential) in parallel) is lowest risk)

PARALLEL PLAN:
Day 1-2:   Phase 1 (compiler, validation)
Day 1-6:   Phase 2 (FlashHead engine) ← Start while Phase 1 merging
Day 3-5:   Phase 3 (UI/API) ← Can start once Phase 2 structure defined
Day 6-8:   Phase 4 (testing, deployment)
```

---

## Success Metrics

| Metric | Baseline | Target | Why It Matters |
|--------|----------|--------|---|
| **Config adoption** | 0% | >50% in first month | Measure user interest |
| **Idle repetition complaints** | Baseline | -70% | Solve the core problem |
| **Selection latency** | <0.5 ms | <1.0 ms | No impact on 25 fps |
| **Fallback rate** | N/A | <1% | Config quality |
| **Performance overhead** | N/A | <0.5 ms | Negligible vs frame time |
| **Avatar re-creation** | Baseline | -20% | Less need to swap avatars |

---

## Risk Mitigation

| Risk | Probability | Impact | Mitigation |
|------|-------------|--------|-----------|
| Config parsing error | Medium | Medium | Strong validation + unit tests |
| Performance regression | Low | High | Benchmark before/after merge |
| Backward compat break | Low | High | Feature flag; extensive testing |
| UI complexity | Medium | Low | Simple form with inline help |
| Flaky weighted selection | Medium | Medium | Statistical tests (p-value > 0.95) |

---

## Rollout Strategy

**Week 1:** Beta (10% of avatars, internal team)
- Monitor performance
- Gather UI feedback
- Collect edge cases

**Week 2:** Staged (25% of avatars, trusted creators)
- Fix any issues
- Document best practices
- Create tutorial video

**Week 3:** General (100% available)
- UI visible in studio
- Help docs published
- Monitor adoption curve

**Week 4+:** Monitor & iterate
- Track metrics
- Plan Phase 2 enhancements (AI-assisted, named sets)
- Gather creator feedback

