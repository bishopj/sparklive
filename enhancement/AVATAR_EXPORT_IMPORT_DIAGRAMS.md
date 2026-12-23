# Avatar Export/Import Architecture Diagrams

## Export Workflow

### Studio Tier Export

```
┌─────────────────────────────────────────────────────────────────┐
│                     Source Avatar Directory                     │
│  /state/avatars/alice-avatar/                                   │
├─────────────────────────────────────────────────────────────────┤
│ ├── manifest.json          (absolute paths)                     │
│ ├── identity/home.png                                           │
│ ├── voice/reference.wav                                         │
│ ├── voice/registers/                                            │
│ │   ├── registers.json     (absolute paths)                     │
│ │   ├── curious.wav                                             │
│ │   ├── excited.wav                                             │
│ │   └── ...                                                      │
│ └── clips/                                                       │
│     ├── idle-warm.mp4                                           │
│     ├── nod.mp4                                                 │
│     └── ... (18 total)                                          │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ Normalize paths:
                              │ /state/.../X → X
                              │
                              ▼
        ┌──────────────────────────────────────┐
        │  Create ZIP with METADATA.json       │
        │  - export_type: studio               │
        │  - export_date: 2026-12-18           │
        │  - avatar stats                      │
        └──────────────────────────────────────┘
                              │
                              ▼
        ┌──────────────────────────────────────┐
        │  alice.sparklive-studio (16-17 MB)   │
        │  ZIP with:                           │
        │  - manifest.json (normalized paths)  │
        │  - identity/home.png                 │
        │  - voice/reference.wav               │
        │  - voice/registers/ (6 WAVs)         │
        │  - clips/ (18 MP4s)                  │
        │  - METADATA.json                     │
        └──────────────────────────────────────┘
                              │
                              ▼
                   Stream to client
                   (1-2 seconds)
```

### Full Tier Export

```
     Source Avatar Directory
              │
              │ Collect all files:
              │ - Studio files (16 MB)
              │ - dynamic_pack/.glitclip (1-3 MB)
              │ - bank/*.safetensors (32-50 MB)
              │
              ▼
   Create ZIP with enhanced METADATA.json
   - export_type: full
   - compiled_models: {ltx: 2.5, drama3: 1st-gen}
   - compatibility: {min_glitter_version: 1.2.0}
              │
              ▼
   alice.sparklive-full (50-70 MB)
   Contains everything for immediate use
   (no recompilation needed)
```

---

## Import Workflow

### Studio Tier Import

```
┌──────────────────────┐
│ alice.sparklive-     │
│ studio (16-17 MB)    │
│ Upload ZIP           │
└──────────────────────┘
         │
         ▼
   Extract to temp/
   Validate METADATA.json
   Load manifest.json
         │
         ▼
   Check for conflicts:
   ├─ Fail? Return error
   ├─ Rename? alice → alice-import-20261218
   └─ Overwrite? Remove existing
         │
         ▼
   Normalize paths:
   - voice/reference.wav → /state/avatars/{slug}-avatar/voice/reference.wav
   - Rewrite in registers.json
   - Rewrite in manifest.json
         │
         ▼
   Copy all files to:
   /state/avatars/{slug}-avatar/
         │
         ▼
   [Background Job] Compile avatar:
   └─ run tools/compile_entity_pack.py
      ├─ Generate .safetensors banks (5-10s)
      ├─ Generate .glitclip files (Drama 3 latents) (10-20s)
      ├─ Update dynamic_pack/ (5-10s)
      └─ Done
         │
         ├─ 30-60 seconds total
         │
         ▼
   Register with engine:
   POST /v1/live/register_entity
         │
         ▼
   ✅ Avatar Ready for use
      • /v1/studio/motions/{slug}
      • /v1/studio/clip/{slug}/*
      • /v1/live/motion_clips
```

### Full Tier Import

```
┌──────────────────────┐
│ alice.sparklive-     │
│ full (50-70 MB)      │
│ Upload ZIP           │
└──────────────────────┘
         │
         ▼
   Extract to temp/
   Validate METADATA.json
   Load manifest.json
   Check model versions
   (warn if LTX version differs)
         │
         ▼
   Check for conflicts
   (same as studio tier)
         │
         ▼
   Normalize paths in
   manifest/registers
         │
         ▼
   Copy all files:
   • Studio files (voice, clips)
   • bank/*.safetensors
   • dynamic_pack/.glitclip
         │
         ▼
   Verify .safetensors can be loaded
   (quick validation, 1-2s)
         │
         ▼
   Register with engine:
   POST /v1/live/register_entity
   (uses pre-compiled banks)
         │
         ├─ 5-10 seconds total
         │
         ▼
   ✅ Avatar Ready immediately
      • No compilation needed
      • All banks pre-computed
      • Banks may differ slightly from local compile
         (depends on Drama 3 version at export time)
```

---

## File Structure Transformations

### Path Normalization (Export)

```
BEFORE (absolute paths):
{
  "home": "identity/home.png",
  "voice": {
    "refAudio": "voice/reference.wav"
  },
  "clips": [{
    "video": "clips/idle-warm.mp4"
  }]
}
↓
└─ Already relative! These stay as-is.

BUT in registers.json:
{
  "registers": {
    "curious": {
      "wav": "/state/avatars/alice-avatar/voice/registers/curious.wav"
    }
  }
}
↓
NORMALIZE TO:
{
  "registers": {
    "curious": {
      "wav": "voice/registers/curious.wav"
    }
  }
}
```

### Path Rewriting (Import)

```
BEFORE (relative paths from ZIP):
{
  "refAudio": "voice/reference.wav"
}
↓
REWRITE TO:
{
  "refAudio": "/state/avatars/alice-avatar/voice/reference.wav"
}
```

---

## Directory Layout After Import

```
Target Machine:
/state/avatars/alice-avatar/
├── manifest.json                          (rewritten with absolute paths)
├── identity/
│   └── home.png
├── voice/
│   ├── reference.wav
│   └── registers/
│       ├── registers.json                 (rewritten with absolute paths)
│       ├── curious.wav
│       ├── excited.wav
│       ├── playful.wav
│       ├── soft.wav
│       └── thoughtful.wav
├── clips/
│   ├── idle-warm.mp4
│   ├── idle-warm-b.mp4
│   ├── nod.mp4
│   ├── wave.mp4
│   ├── smile.mp4
│   ├── laugh.mp4
│   ├── thumbs-up.mp4
│   ├── head-shake.mp4
│   ├── idle-smile.mp4
│   ├── idle-think.mp4
│   └── ... (18 total)
├── dynamic_pack/                          (if full tier)
│   └── gestures/
│       ├── idle-warm.glitclip
│       ├── nod.glitclip
│       └── ...
└── bank/                                  (if full tier)
    ├── alice_wander_bank.safetensors
    ├── alice_wander_manifest.json
    └── alice_voice_ref.json
```

---

## Conflict Resolution Strategies

```
Scenario: alice-avatar already exists on target machine

┌──────────────────────────────────────────┐
│          Conflict Detected                │
│  alice-avatar already exists              │
└──────────────────────────────────────────┘
         │
         ├─ Strategy: "fail"
         │  └─ Error: "Avatar 'alice' already exists"
         │     (import aborted)
         │
         ├─ Strategy: "rename"
         │  └─ Create: alice-import-20261218-avatar
         │     Rewrite manifest.slug → alice-import-20261218
         │     (proceed with new slug)
         │
         └─ Strategy: "overwrite"
            └─ Delete existing: alice-avatar/
               Extract new alice-avatar/
               (proceed with same slug)
```

---

## Compilation Pipeline (Studio Tier Only)

```
Input: Extracted ZIP with:
  • manifest.json + clips/*.mp4
  • voice/ files
  • No .safetensors, no .glitclip

   │
   ▼
┌──────────────────────────────────────────┐
│ tools/compile_entity_pack.py              │
│ (runs in background, 30-60 seconds)       │
├──────────────────────────────────────────┤
│ 1. Load manifest.json                    │
│ 2. For each clip/*.mp4:                  │
│    └─ Run Drama 3 inference               │
│       Generate latent .glitclip           │
│    └─ Store in dynamic_pack/gestures/    │
│                                           │
│ 3. Generate LTX2.5 embeddings             │
│    for all clips + base idle              │
│    └─ Store in bank/alice_wander_bank    │
│       .safetensors                        │
│                                           │
│ 4. Generate Fish DAC tokens               │
│    for voice/reference.wav                │
│    └─ Store in bank/alice_voice_ref.json │
│                                           │
│ 5. Create bank manifests                  │
│    └─ Store metadata in bank/             │
│       *_wander_manifest.json              │
└──────────────────────────────────────────┘
   │
   ▼
Output: Compiled avatar ready for engine
  • dynamic_pack/gestures/*.glitclip
  • bank/*.safetensors
  • bank/*.json

✅ Now engine can use avatar for
   real-time rendering
```

---

## Export/Import API Endpoints

```
┌─────────────────────────────────────────────────────────────┐
│                      Client                                 │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  ┌────────────────────────────────────────────────────────┐ │
│  │ POST /v1/studio/avatars/export                         │ │
│  ├────────────────────────────────────────────────────────┤ │
│  │ Body: { "entity": "alice", "tier": "studio" }          │ │
│  │ Response: Content-Type: application/octet-stream       │ │
│  │           [ZIP binary]                                 │ │
│  │ Time: 1-3 seconds (async executor)                    │ │
│  └────────────────────────────────────────────────────────┘ │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐ │
│  │ POST /v1/studio/avatars/import                         │ │
│  ├────────────────────────────────────────────────────────┤ │
│  │ Body: multipart/form-data { file: ... }               │ │
│  │ Response: { "ok": true, "job_id": "...", ...}        │ │
│  │ Time: Immediate (queues background job)               │ │
│  └────────────────────────────────────────────────────────┘ │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐ │
│  │ GET /v1/studio/avatars/import/{job_id}                │ │
│  ├────────────────────────────────────────────────────────┤ │
│  │ Response: { "status": "ready", "entity": "alice", ... } │ │
│  │ Time: Immediate (polls job state)                      │ │
│  └────────────────────────────────────────────────────────┘ │
│                                                              │
└─────────────────────────────────────────────────────────────┘
```

---

## Model Version Compatibility Matrix

```
                   Studio Export    Full Export
                   ─────────────    ───────────
LTX 2.5            ✅ Always works  ✅ Works if target has 2.5
LTX 2.6            (future)         ⚠️ Warning: LTX version mismatch
                                    (may need re-compile)

Drama 3 1st-gen    ✅ Always works  ✅ Works with 1st-gen
Drama 3 2nd-gen    (future)         ⚠️ Warning: Drama 3 version mismatch
                                    (may need re-compile)

FlashHead 1.0      ✅ Always works  ✅ Works with 1.0

Legend:
✅ = Import succeeds, avatar works as expected
⚠️ = Import succeeds with warnings, may need re-compile for best results
❌ = Import fails, incompatible
```

---

**Visual reference complete. See advisory docs for detailed implementation.**
