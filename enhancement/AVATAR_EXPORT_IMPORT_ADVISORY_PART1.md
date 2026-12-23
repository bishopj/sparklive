# Avatar Export/Import Feature - Implementation Advisory (Part 1/2)

**Date**: 2026-12-18 | **Status**: Analysis Complete | **Effort Estimate**: 2-3 weeks

---

## Executive Summary

Implementing complete avatar export/import allows users to:
- **Export**: Package a complete avatar (image, voice, motions, metadata) → `.sparklive` file
- **Import**: Upload `.sparklive` file on another machine → Fully functional avatar
- **Portability**: Share avatars between instances without re-creating

**Key Architecture**: Two-tier system:
1. **Studio Tier** (sparklive): Source data (PNG, WAV, MP4 clips, manifest)
2. **Engine Tier** (glitter): Compiled formats (.safetensors banks, .glitclip, .plan)

**Core Complexity**: Medium. **Challenges**: Format versioning, model compatibility, symlink handling.

**Recommendation**: Implement in **2-3 weeks** (1 week core export/import, 1 week testing & versioning).

---

## Current Avatar Architecture

### Directory Structure

**Studio Tier** (source, in sparklive):
```
/workspace/sparklive/deploy/state/avatars/{slug}-avatar/
├── manifest.json                           # Avatar metadata (schema v2)
├── identity/
│   └── home.png                            # Portrait image (PNG/JPG)
├── voice/
│   ├── reference.wav                       # Voice seed (5-15 seconds)
│   └── registers/
│       ├── registers.json                  # Voice register metadata
│       ├── curious.wav                     # Emotional register (Drama 3)
│       ├── excited.wav
│       ├── playful.wav
│       ├── soft.wav
│       └── thoughtful.wav
└── clips/                                  # Motion video library
    ├── idle-warm.mp4                       # Standard idle (always present)
    ├── idle-warm-b.mp4
    ├── nod.mp4                             # Standard gestures (10-15)
    ├── wave.mp4
    ├── smile.mp4
    ├── laugh.mp4
    ├── thumbs-up.mp4
    ├── head-shake.mp4
    ├── idle-smile.mp4
    ├── idle-think.mp4
    └── ... (18 total motions in alice-avatar)
```

**Engine Tier** (compiled, in glitter or cached locally):
```
/workspace/sparklive/deploy/state/avatars/{slug}-avatar/
├── dynamic_pack/
│   └── gestures/
│       ├── idle-warm.glitclip              # Native Glitter format (Drama 3 latent)
│       ├── nod.glitclip
│       └── ...
└── bank/                                   # Optional: pre-compiled banks (from tools/compile_entity_pack.py)
    ├── {slug}_wander_bank.safetensors      # LTX2.5 anchor embeddings (32 MB)
    ├── {slug}_wander_manifest.json         # Bank metadata
    └── {slug}_voice_ref.json               # Fish DAC tokens (voice embeddings)
```

### Avatar Metadata

**manifest.json (Studio Tier)**:
```json
{
  "schema_version": 2,
  "entityId": "alice",
  "displayName": "Alice",
  "slug": "alice",
  "pack_tier": "core",                    // "minimal", "core", "full"
  "created_at": "2026-12-17T09:37:31+00:00",
  "home": "identity/home.png",
  "framing": {
    "faceCrop": [0.0, 0.0, 1.0, 1.0]     // For lip-sync positioning
  },
  "voice": {
    "refAudio": "voice/reference.wav",
    "refText": "Yeah, that sounds good to me..."
  },
  "clips": [
    {
      "id": "idle-warm",
      "title": "Warm Presence",
      "category": "idle",                 // "idle", "gesture", "reaction", "speech"
      "mood": "warm",
      "one_shot": false,
      "is_base_idle": true,
      "video": "clips/idle-warm.mp4",
      "bookended": true,                  // Drama 3: returns to start pose
      "prompt": "A calm, attentive person...",
      "updated_at": "2026-12-17T09:39:56+00:00"
    },
    ... (17 more)
  ]
}
```

**voice/registers/registers.json (Studio Tier)**:
```json
{
  "schema_version": 1,
  "entity": "alice",
  "minted_at": "2026-12-17T09:39:40+00:00",
  "registers": {
    "warm": {
      "wav": "/state/avatars/alice-avatar/voice/reference.wav",
      "text": "Yeah, that sounds good...",
      "source": "seed"
    },
    "curious": {
      "wav": "/state/avatars/alice-avatar/voice/registers/curious.wav",
      "text": "Wait, so how did you end up...",
      "duration_s": 8.87,
      "rms_db": -22.0,
      "pitch_range_st": 8.7,
      "pace_wps": 5.08,
      "fit": 8.7,
      "takes": 4,
      "source": "drama3-1st-gen"
    },
    ... (4 more registers)
  }
}
```

### Avatar Sizes (Typical)

| Component | Size | Count | Total |
|-----------|------|-------|-------|
| Portrait (home.png) | 500 KB | 1 | 500 KB |
| Voice reference.wav | 1 MB | 1 | 1 MB |
| Voice registers (6) | 1 MB each | 6 | 6 MB |
| Motion clips (MP4) | 400-600 KB | 18 | 9 MB |
| Manifest JSONs | 10-20 KB | 2 | 30 KB |
| **Studio Total** | | | **~16-17 MB** |
| dynamic_pack/.glitclip | 50-100 KB each | 18 | 1.5-3 MB |
| bank/.safetensors | 32-50 MB | 1 | 32-50 MB |
| bank/.json (voice_ref) | 70 KB | 1 | 70 KB |
| **Engine Total** | | | **~34-53 MB** |
| **Full Avatar** | | | **~50-70 MB** |

---

## Two-Tier Export Strategy

### Tier 1: "Studio Export" (Source-Only, Portable)

**What**: Just studio data (PNG, WAV, MP4, JSONs)
**Size**: 16-17 MB per avatar
**Format**: `.sparklive-studio` (ZIP archive)
**Portability**: 100% (no machine-specific paths)
**Compilation**: Required on import (10-15s per avatar)
**Use Case**: Sharing avatars, backups, version control

**Contents**:
```
alice.sparklive-studio (ZIP)
├── manifest.json
├── identity/home.png
├── voice/reference.wav
├── voice/registers/
│   ├── registers.json
│   ├── curious.wav
│   ├── excited.wav
│   ├── playful.wav
│   ├── soft.wav
│   └── thoughtful.wav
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
│   ├── ... (more)
│   └── MANIFEST.md                     # Export metadata
└── METADATA.json                       # Version, export date, source machine
```

**METADATA.json**:
```json
{
  "export_format_version": 1,
  "export_type": "studio",
  "exported_at": "2026-12-18T09:53:10+11:00",
  "export_source": "sparklive v1.2.0",
  "avatar": {
    "slug": "alice",
    "displayName": "Alice",
    "created_at": "2026-12-17T09:37:31+00:00",
    "pack_tier": "core",
    "statistics": {
      "total_motions": 18,
      "motions_standard": 13,
      "motions_custom": 5,
      "voice_registers": 6,
      "file_count": 28,
      "total_size_bytes": 16800000
    }
  }
}
```

**Pros**:
- Lightweight
- Portable across machines/models
- Always compilable (no binary compatibility issues)
- Good for version control
- Good for sharing/distribution

**Cons**:
- Must compile on import (slower)
- Requires Drama 3 available on import machine
- Requires FlashHead for image embedding (if present)

### Tier 2: "Full Export" (Pre-Compiled, Fast)

**What**: Studio + Engine data (includes .safetensors banks, .glitclip)
**Size**: 50-70 MB per avatar
**Format**: `.sparklive-full` (ZIP archive)
**Portability**: Limited (model/version dependent)
**Compilation**: Not needed (immediate use)
**Use Case**: Quick migration, same-model setups, production backup

**Contents** (Tier 1 + compiled):
```
alice.sparklive-full (ZIP)
├── [all from Tier 1]
├── bank/
│   ├── alice_wander_bank.safetensors    # LTX2.5 embeddings (32-50 MB)
│   ├── alice_wander_manifest.json
│   └── alice_voice_ref.json             # Fish DAC embeddings (70 KB)
├── dynamic_pack/
│   └── gestures/
│       ├── idle-warm.glitclip           # Drama 3 latents (1.5-3 MB total)
│       ├── nod.glitclip
│       └── ...
└── METADATA.json
    {
      "export_type": "full",
      "compiled_models": {
        "ltx": "2.5",
        "drama3": "1st-gen",
        "flashhead": "1.0"
      },
      "compatibility": {
        "min_glitter_version": "1.2.0",
        "tested_on": "sparklive v1.2.0"
      }
    }
```

**Pros**:
- Immediate use (no compilation)
- Fast import (copy files only)
- Full production ready
- Includes all voice embeddings

**Cons**:
- Large (50-70 MB)
- Tied to specific model versions
- May not work if target has different Drama 3/LTX version
- Harder to debug/modify

---

## Import Workflow

### Studio Export Import (Simple)

```
User: Upload alice.sparklive-studio

Flow:
1. Extract ZIP to temp directory
2. Validate manifest.json (schema_version, required fields)
3. Verify file integrity:
   - home.png exists and is valid PNG
   - reference.wav exists and is valid audio
   - All clips/*.mp4 exist and are valid video
   - registers.json present and valid
4. Create avatar directory:
   /state/avatars/{slug}-avatar/ ← extracted content
5. Trigger background compilation:
   - Run `tools/compile_entity_pack.py` on the extracted pack
   - Populate dynamic_pack/.glitclip files
   - Generate bank/*.safetensors (optional, for speed)
6. Register with engine via /v1/live/register_entity
7. Mark "ready" in UI
```

**Time**: ~30-60 seconds total (most is compilation)

### Full Export Import (Fast)

```
User: Upload alice.sparklive-full

Flow:
1. Extract ZIP to temp directory
2. Validate METADATA.json:
   - export_type == "full"
   - Check model version compatibility
   - Warn if versions mismatch target
3. Verify archive integrity (CRC checks)
4. Create avatar directory:
   /state/avatars/{slug}-avatar/ ← extracted content
5. Verify bank files exist and are valid:
   - Check .safetensors can be loaded
   - Check .glitclip files are readable
6. Register with engine via /v1/live/register_entity
7. Mark "ready" in UI
```

**Time**: ~5-10 seconds (mostly file copy + validation)

---

## Implementation Architecture

### New Endpoints

```
POST /v1/studio/avatars/export
{
  "entity": "alice",
  "tier": "studio"              // or "full"
}
Response:
  Content-Type: application/octet-stream
  Content-Disposition: attachment; filename="alice.sparklive-studio"
  [ZIP binary stream]

POST /v1/studio/avatars/import
  multipart/form-data:
    file: alice.sparklive-studio (or .sparklive-full)
Response (async):
{
  "ok": true,
  "job_id": "import-20261218-095310",
  "status": "processing",
  "entity": "alice"
}

GET /v1/studio/avatars/import/{job_id}
Response:
{
  "status": "ready",              // "processing", "ready", "failed"
  "entity": "alice",
  "created_at": "2026-12-18T09:53:10+11:00",
  "size_bytes": 16800000,
  "compilation_time_s": 45,
  "warnings": []
}
```

### Core Functions

**Export** (`studio/export.py`):
```python
def export_avatar_studio(
    slug: str,
    output_path: Path,
) -> ExportResult:
    """Export avatar (studio tier) to .sparklive-studio file."""
    # 1. Validate avatar exists
    # 2. Collect all studio files
    # 3. Create ZIP with METADATA.json
    # 4. Return stats

def export_avatar_full(
    slug: str,
    output_path: Path,
) -> ExportResult:
    """Export avatar (full tier) to .sparklive-full file."""
    # 1. Collect studio files
    # 2. Collect compiled files (bank/, dynamic_pack/)
    # 3. Create ZIP with METADATA.json + compatibility info
    # 4. Return stats
```

**Import** (`studio/import.py`):
```python
def import_avatar_from_archive(
    zip_path: Path,
    target_slug: str | None = None,  # Can rename on import
    auto_compile: bool = True,
) -> ImportResult:
    """Import avatar from .sparklive-{studio,full} file."""
    # 1. Extract ZIP
    # 2. Validate METADATA.json + manifest.json
    # 3. Verify file integrity
    # 4. Check for conflicts (avatar already exists?)
    # 5. If studio tier + auto_compile:
    #    - Run compile_entity_pack.py in background
    # 6. If full tier:
    #    - Just copy files
    # 7. Register with engine
    # 8. Return status/job_id
```

---

## Critical Considerations

### 1. Path Normalization

**Problem**: Manifests contain absolute paths:
```json
{
  "wav": "/state/avatars/alice-avatar/voice/reference.wav",
  "refAudio": "voice/reference.wav"
}
```

**Solution**: On export, convert to relative paths; on import, rewrite to target paths.

```python
# On export
def _normalize_paths(manifest: dict) -> dict:
    """Convert /state/avatars/{slug}-avatar/X → relative X"""
    if isinstance(manifest, dict):
        result = {}
        for k, v in manifest.items():
            if isinstance(v, str) and v.startswith("/state/avatars/"):
                # Extract relative path
                v = v.split(f"-avatar/", 1)[1] if "-avatar/" in v else v
            result[k] = _normalize_paths(v) if isinstance(v, (dict, list)) else v
        return result
    elif isinstance(manifest, list):
        return [_normalize_paths(item) for item in manifest]
    return manifest

# On import
def _rewrite_paths(manifest: dict, target_avatar_dir: Path) -> dict:
    """Convert relative paths → absolute /state/avatars/{target}/X"""
    # Rewrite only fields that look like paths
```

### 2. Model Version Compatibility

**Problem**: `.safetensors` banks depend on LTX2.5 version.

**Solution**: Store version info in METADATA.json; warn on import if mismatch.

```python
def check_compatibility(metadata: dict, target_config: dict) -> list[str]:
    """Return compatibility warnings."""
    warnings = []
    
    if metadata.get("compiled_models", {}).get("ltx") != target_config.get("ltx_version"):
        warnings.append(
            f"LTX version mismatch: export={metadata['compiled_models']['ltx']}, "
            f"target={target_config['ltx_version']}"
        )
    
    if metadata.get("compiled_models", {}).get("drama3") != target_config.get("drama3_version"):
        warnings.append(
            f"Drama 3 version mismatch: "
            f"export={metadata['compiled_models']['drama3']}, "
            f"target={target_config['drama3_version']}"
        )
    
    return warnings
```

### 3. Duplicate Avatar Names

**Problem**: Import alice.sparklive but alice already exists.

**Solution**: Offer options:
- Fail with error
- Auto-rename: alice → alice-import-20261218
- Overwrite existing
- Merge (new: use existing PNG but new motions)

```python
def import_avatar_from_archive(
    zip_path: Path,
    conflict_strategy: str = "rename",  # "fail", "rename", "overwrite", "merge"
) -> ImportResult:
    if avatar_exists and conflict_strategy == "rename":
        new_slug = f"{slug}-import-{datetime.now().strftime('%Y%m%d')}"
        # Rewrite manifest with new slug
```

### 4. Voice Registration

**Problem**: Voice registers are referenced by absolute paths in registers.json.

**Solution**: Rewrite on import; optionally re-register (Drama 3 may regenerate).

```json
// On export, convert:
{ "wav": "/state/avatars/alice-avatar/voice/registers/curious.wav" }
// To:
{ "wav": "voice/registers/curious.wav" }

// On import, rewrite to:
{ "wav": "/state/avatars/alice-avatar/voice/registers/curious.wav" }
```

### 5. .glitclip Format Stability

**Problem**: `.glitclip` (Drama 3 latent format) may change between versions.

**Solution**:
- For studio tier: Re-generate .glitclip on import (always works)
- For full tier: Verify compatibility; offer re-generation option
- Store Drama 3 version in METADATA.json

```python
def regenerate_glitclips(avatar_dir: Path) -> bool:
    """Re-generate all .glitclip from .mp4 clips using current Drama 3."""
    # This is "safe"—Drama 3 can re-process any MP4
    # Result: might have slight latent differences, but will work
```

---

## Testing Strategy (Part 1)

### Unit Tests

```python
# test_export.py
def test_export_studio_creates_zip():
    """Studio export creates valid ZIP with correct structure."""
    
def test_export_studio_normalizes_paths():
    """Relative paths in exported manifest."""
    
def test_export_full_includes_banks():
    """Full export includes .safetensors and .glitclip."""
    
def test_export_metadata_includes_versions():
    """METADATA.json has model version info."""

# test_import.py
def test_import_studio_extracts_files():
    """Studio import extracts all files to correct location."""
    
def test_import_studio_validates_manifest():
    """Import rejects ZIP with invalid manifest."""
    
def test_import_handles_duplicate_slug():
    """Rename strategy creates new slug for existing avatar."""
    
def test_import_full_skips_compilation():
    """Full import doesn't trigger compilation (uses bank files)."""
    
def test_import_path_rewriting():
    """Absolute paths rewritten to target avatar dir."""
```

### Integration Tests

```python
# test_export_import_roundtrip.py
async def test_export_import_roundtrip_studio():
    """Export alice → Import → Verify works identically."""
    # 1. Export alice as studio
    # 2. Import into clean instance
    # 3. Register with engine
    # 4. Call /v1/live/motion_clips → verify same motions
    # 5. Call /v1/studio/clip/*/idle-warm.mp4 → verify works
    
async def test_export_import_roundtrip_full():
    """Export alice full → Import → Verify no recompilation needed."""
    # 1. Export alice as full
    # 2. Import into clean instance
    # 3. Verify bank/*.safetensors present and loadable
    # 4. Verify dynamic_pack/.glitclip present
    # 5. Quick registration test
    
async def test_export_import_rename():
    """Export alice → Import as bob → Verify bob works."""
    # 1. Export alice
    # 2. Import with target_slug="bob"
    # 3. Verify manifest.slug == "bob"
    # 4. Verify engine can serve bob
```

---

## File Changes Summary

### New Files

| File | Lines | Purpose |
|------|-------|---------|
| `studio/export.py` | ~300 | Export logic (studio + full tiers) |
| `studio/import.py` | ~400 | Import logic + validation + path rewriting |
| `studio/avatar_archive.py` | ~200 | Shared ZIP handling (versioning, integrity) |
| `tests/test_export.py` | ~200 | Export unit tests |
| `tests/test_import.py` | ~300 | Import unit tests + integration |

### Modified Files

| File | Changes |
|------|---------|
| `studio/api.py` | Add `/v1/studio/avatars/export` and `/v1/studio/avatars/import` endpoints |
| `studio/builder.py` | Update avatar validation to handle renamed slugs |
| `studio/motions.py` | Possibly: improve avatar registration to handle reimports |

---

## Deployment Notes

### No New Dependencies

- Uses stdlib: `zipfile`, `json`, `pathlib`, `hashlib`
- Integrates with existing `compile_entity_pack.py`
- No new external packages required

### Storage Impact

- Export files are ephemeral (streamed, not saved)
- Import creates 1 avatar directory per import (~16-70 MB)
- No new quota needed

### Performance Impact

- Export: 1-2 seconds (studio), 2-3 seconds (full) — zipfile is fast
- Import studio: 30-60 seconds (mostly Drama 3 compilation)
- Import full: 5-10 seconds (file copy only)
- Compilation runs in background (doesn't block UI)

---

## Recommendation

**Phase 1 (Week 1): Core Export/Import**
- Implement export (both tiers)
- Implement basic import (studio only, with conflict detection)
- Add API endpoints
- Basic testing

**Phase 2 (Week 2): Full Tier + Versioning**
- Add full export (with banks)
- Enhance import validation (model compatibility warnings)
- Path rewriting + registers.json fixes
- Integration testing

**Phase 3 (Week 3): Polish + UI**
- Error messages + recovery flows
- UI for export/import in studio
- Batch export (multiple avatars)
- Advanced conflict resolution (merge strategy)

---

**Next**: See Part 2 for detailed code examples, versioning strategy, and rollout plan.

