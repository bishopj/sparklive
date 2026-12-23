# Avatar Export/Import Feature - Implementation Advisory (Part 2/2)

**Continuation**: Implementation details, code examples, and rollout plan.

---

## Detailed Code Examples

### Export Implementation (studio/export.py)

```python
import io
import json
import zipfile
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

@dataclass
class ExportResult:
    success: bool
    slug: str
    tier: str  # "studio" or "full"
    file_size_bytes: int
    file_count: int
    compression_ratio: float
    compilation_time_s: float | None
    warnings: list[str]
    error: str | None = None

def export_avatar_studio(
    slug: str,
    avatar_root: Path,  # /state/avatars/{slug}-avatar
) -> bytes:
    """
    Export avatar (studio tier) as ZIP.
    Returns ZIP bytes, ready to stream to client.
    """
    zip_buffer = io.BytesIO()
    
    with zipfile.ZipFile(zip_buffer, 'w', zipfile.ZIP_DEFLATED) as zf:
        # 1. Copy manifest, normalize paths
        manifest_path = avatar_root / "manifest.json"
        with open(manifest_path) as f:
            manifest = json.load(f)
        
        # Normalize paths: /state/avatars/{slug}-avatar/X → X
        manifest_normalized = _normalize_paths(manifest, slug)
        zf.writestr("manifest.json", json.dumps(manifest_normalized, indent=2))
        
        # 2. Copy identity/home.png
        home_path = avatar_root / "identity" / "home.png"
        if home_path.exists():
            zf.write(home_path, arcname="identity/home.png")
        
        # 3. Copy voice files
        voice_dir = avatar_root / "voice"
        if voice_dir.exists():
            # Reference WAV
            ref_wav = voice_dir / "reference.wav"
            if ref_wav.exists():
                zf.write(ref_wav, arcname="voice/reference.wav")
            
            # Voice registers
            registers_json = voice_dir / "registers" / "registers.json"
            if registers_json.exists():
                with open(registers_json) as f:
                    registers = json.load(f)
                
                # Normalize paths in registers
                registers_normalized = _normalize_paths(registers, slug)
                zf.writestr(
                    "voice/registers/registers.json",
                    json.dumps(registers_normalized, indent=2)
                )
            
            # Individual register WAVs
            registers_dir = voice_dir / "registers"
            for wav in registers_dir.glob("*.wav"):
                zf.write(wav, arcname=f"voice/registers/{wav.name}")
        
        # 4. Copy clips
        clips_dir = avatar_root / "clips"
        if clips_dir.exists():
            for mp4 in clips_dir.glob("*.mp4"):
                zf.write(mp4, arcname=f"clips/{mp4.name}")
        
        # 5. Create METADATA.json
        metadata = {
            "export_format_version": 1,
            "export_type": "studio",
            "exported_at": datetime.now(timezone.utc).isoformat(),
            "export_source": f"sparklive v{_get_version()}",
            "avatar": {
                "slug": slug,
                "displayName": manifest.get("displayName", slug),
                "created_at": manifest.get("created_at"),
                "pack_tier": manifest.get("pack_tier", "core"),
                "statistics": {
                    "total_motions": len(manifest.get("clips", [])),
                    "file_count": sum(1 for _ in zf.namelist()),
                    "total_size_bytes": sum(zf.getinfo(n).file_size for n in zf.namelist())
                }
            }
        }
        zf.writestr("METADATA.json", json.dumps(metadata, indent=2))
    
    zip_buffer.seek(0)
    return zip_buffer.getvalue()

def export_avatar_full(
    slug: str,
    avatar_root: Path,
) -> bytes:
    """
    Export avatar (full tier) with pre-compiled banks.
    Returns ZIP bytes.
    """
    zip_buffer = io.BytesIO()
    
    with zipfile.ZipFile(zip_buffer, 'w', zipfile.ZIP_DEFLATED) as zf:
        # 1-5. All files from studio tier
        _add_studio_files_to_zip(zf, slug, avatar_root)
        
        # 6. Add compiled banks (if present)
        bank_dir = avatar_root / "bank"
        if bank_dir.exists():
            for safetensors in bank_dir.glob("*.safetensors"):
                zf.write(safetensors, arcname=f"bank/{safetensors.name}")
            for json_file in bank_dir.glob("*.json"):
                zf.write(json_file, arcname=f"bank/{json_file.name}")
        
        # 7. Add dynamic_pack/.glitclip files
        dynamic_pack = avatar_root / "dynamic_pack" / "gestures"
        if dynamic_pack.exists():
            for glitclip in dynamic_pack.glob("*.glitclip"):
                zf.write(glitclip, arcname=f"dynamic_pack/gestures/{glitclip.name}")
        
        # 8. Create enhanced METADATA.json for full export
        metadata = {
            "export_format_version": 1,
            "export_type": "full",
            "exported_at": datetime.now(timezone.utc).isoformat(),
            "export_source": f"sparklive v{_get_version()}",
            "compiled_models": {
                "ltx": "2.5",
                "drama3": "1st-gen",
                "flashhead": "1.0"
            },
            "compatibility": {
                "min_glitter_version": "1.2.0",
                "tested_on": f"sparklive v{_get_version()}"
            },
            "avatar": {
                "slug": slug,
                "displayName": _get_avatar_displayname(avatar_root),
                "created_at": _get_avatar_created_at(avatar_root),
                "pack_tier": _get_pack_tier(avatar_root),
                "statistics": {
                    "total_motions": _count_motions(avatar_root),
                    "has_banks": bank_dir.exists(),
                    "has_glitclips": dynamic_pack.exists(),
                    "file_count": sum(1 for _ in zf.namelist()),
                }
            }
        }
        zf.writestr("METADATA.json", json.dumps(metadata, indent=2))
    
    zip_buffer.seek(0)
    return zip_buffer.getvalue()

def _normalize_paths(obj: Any, slug: str) -> Any:
    """Convert /state/avatars/{slug}-avatar/X → relative X"""
    if isinstance(obj, dict):
        return {
            k: _normalize_paths(v, slug)
            for k, v in obj.items()
        }
    elif isinstance(obj, list):
        return [_normalize_paths(item, slug) for item in obj]
    elif isinstance(obj, str):
        # Convert /state/avatars/{slug}-avatar/X → X
        prefix = f"/state/avatars/{slug}-avatar/"
        if obj.startswith(prefix):
            return obj[len(prefix):]
    return obj
```

### Import Implementation (studio/import.py)

```python
import asyncio
import hashlib
import json
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

@dataclass
class ImportResult:
    success: bool
    job_id: str
    entity: str
    status: Literal["processing", "ready", "failed"]
    created_at: str
    warnings: list[str]
    error: str | None = None

async def import_avatar_from_archive(
    zip_path: Path,
    avatar_root: Path,
    target_slug: str | None = None,
    conflict_strategy: str = "rename",  # "fail", "rename", "overwrite"
    auto_compile: bool = True,
) -> ImportResult:
    """
    Import avatar from .sparklive-{studio,full} archive.
    
    Flow:
    1. Extract ZIP
    2. Validate METADATA.json + manifest.json
    3. Check for slug conflicts
    4. Copy/compile as needed
    5. Register with engine
    """
    job_id = f"import-{datetime.now().strftime('%Y%m%d-%H%M%S')}"
    warnings = []
    
    try:
        with tempfile.TemporaryDirectory() as tmpdir:
            tmpdir = Path(tmpdir)
            
            # 1. Extract ZIP
            with zipfile.ZipFile(zip_path) as zf:
                zf.extractall(tmpdir)
            
            # 2. Load and validate metadata
            metadata_path = tmpdir / "METADATA.json"
            if not metadata_path.exists():
                raise ValueError("METADATA.json not found in archive")
            
            with open(metadata_path) as f:
                metadata = json.load(f)
            
            export_type = metadata.get("export_type", "unknown")
            if export_type not in ("studio", "full"):
                raise ValueError(f"Unknown export type: {export_type}")
            
            # 3. Load manifest
            manifest_path = tmpdir / "manifest.json"
            if not manifest_path.exists():
                raise ValueError("manifest.json not found")
            
            with open(manifest_path) as f:
                manifest = json.load(f)
            
            # 4. Determine target slug
            imported_slug = target_slug or manifest["slug"]
            target_avatar_dir = avatar_root / f"{imported_slug}-avatar"
            
            # 5. Check for conflicts
            if target_avatar_dir.exists():
                if conflict_strategy == "fail":
                    raise ValueError(f"Avatar '{imported_slug}' already exists")
                elif conflict_strategy == "rename":
                    imported_slug = f"{imported_slug}-import-{datetime.now().strftime('%Y%m%d')}"
                    target_avatar_dir = avatar_root / f"{imported_slug}-avatar"
                    warnings.append(f"Avatar renamed to '{imported_slug}' (conflict)")
                elif conflict_strategy == "overwrite":
                    shutil.rmtree(target_avatar_dir)
            
            # 6. Rewrite paths in manifest + registers
            manifest = _rewrite_paths(manifest, imported_slug, tmpdir)
            
            if (tmpdir / "voice" / "registers" / "registers.json").exists():
                with open(tmpdir / "voice" / "registers" / "registers.json") as f:
                    registers = json.load(f)
                registers = _rewrite_paths(registers, imported_slug, tmpdir)
                (tmpdir / "voice" / "registers" / "registers.json").write_text(
                    json.dumps(registers, indent=2)
                )
            
            # 7. Copy files
            target_avatar_dir.mkdir(parents=True, exist_ok=True)
            for item in tmpdir.rglob("*"):
                if item.is_file():
                    rel_path = item.relative_to(tmpdir)
                    target = target_avatar_dir / rel_path
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(item, target)
            
            # 8. If studio tier + auto_compile: compile in background
            if export_type == "studio" and auto_compile:
                loop = asyncio.get_running_loop()
                await loop.run_in_executor(
                    None,
                    lambda: _compile_avatar(imported_slug, target_avatar_dir)
                )
            
            # 9. Register with engine
            await _register_avatar_with_engine(imported_slug, target_avatar_dir)
            
            return ImportResult(
                success=True,
                job_id=job_id,
                entity=imported_slug,
                status="ready",
                created_at=datetime.now(timezone.utc).isoformat(),
                warnings=warnings,
            )
    
    except Exception as e:
        return ImportResult(
            success=False,
            job_id=job_id,
            entity=target_slug or "unknown",
            status="failed",
            created_at=datetime.now(timezone.utc).isoformat(),
            warnings=warnings,
            error=str(e),
        )

def _rewrite_paths(obj: Any, slug: str, base_dir: Path) -> Any:
    """
    Rewrite paths in manifest/registers from relative to absolute.
    
    voice/reference.wav → /state/avatars/{slug}-avatar/voice/reference.wav
    """
    avatar_dir = f"/state/avatars/{slug}-avatar"
    
    if isinstance(obj, dict):
        return {k: _rewrite_paths(v, slug, base_dir) for k, v in obj.items()}
    elif isinstance(obj, list):
        return [_rewrite_paths(item, slug, base_dir) for item in obj]
    elif isinstance(obj, str):
        # Only rewrite if it looks like a relative path
        if not obj.startswith("/") and ("/" in obj or obj.endswith(".wav") or obj.endswith(".mp4")):
            return f"{avatar_dir}/{obj}"
    return obj

def _compile_avatar(slug: str, avatar_dir: Path) -> None:
    """
    Run compile_entity_pack.py to generate .safetensors and .glitclip.
    This is a blocking call, runs in executor.
    """
    import subprocess
    result = subprocess.run(
        [
            sys.executable,
            "/workspace/sparklive/tools/compile_entity_pack.py",
            str(avatar_dir)
        ],
        capture_output=True,
        timeout=120,
    )
    if result.returncode != 0:
        raise RuntimeError(f"Compilation failed: {result.stderr.decode()}")

async def _register_avatar_with_engine(slug: str, avatar_dir: Path) -> None:
    """
    Call /v1/live/register_entity to register with Glitter engine.
    """
    # Uses existing motion_mgr or glitter_client
    # This is app-specific, adjust based on current registration flow
    pass
```

### API Endpoints (studio/api.py additions)

```python
async def api_export_avatar(req: web.Request) -> web.Response:
    """Stream avatar as .sparklive-{studio,full} file."""
    try:
        body = await req.json()
    except Exception:
        body = {}
    
    slug = str(body.get("entity") or body.get("slug") or "").lower()
    tier = str(body.get("tier", "studio")).lower()
    
    if not slug or tier not in ("studio", "full"):
        return web.json_response(
            {"ok": False, "error": "entity and tier required"},
            status=400
        )
    
    avatar_dir = Path("/state/avatars") / f"{slug}-avatar"
    if not avatar_dir.exists():
        return web.json_response(
            {"ok": False, "error": f"avatar '{slug}' not found"},
            status=404
        )
    
    loop = asyncio.get_running_loop()
    if tier == "studio":
        zip_bytes = await loop.run_in_executor(
            None,
            lambda: export_avatar_studio(slug, avatar_dir)
        )
    else:  # full
        zip_bytes = await loop.run_in_executor(
            None,
            lambda: export_avatar_full(slug, avatar_dir)
        )
    
    return web.Response(
        body=zip_bytes,
        content_type='application/octet-stream',
        headers={
            'Content-Disposition': f'attachment; filename="{slug}.sparklive-{tier}"'
        }
    )

async def api_import_avatar(req: web.Request) -> web.Response:
    """
    Upload .sparklive-{studio,full} file to import avatar.
    Returns job_id for async import.
    """
    reader = await req.multipart()
    field = await reader.next()
    
    if field.name != "file":
        return web.json_response(
            {"ok": False, "error": "file field required"},
            status=400
        )
    
    # Save uploaded file to temp
    with tempfile.NamedTemporaryFile(suffix=".zip", delete=False) as tmp:
        while True:
            chunk = await field.read_chunk()
            if not chunk:
                break
            tmp.write(chunk)
        tmp_path = Path(tmp.name)
    
    # Start import in background
    loop = asyncio.get_running_loop()
    job_id = f"import-{datetime.now().strftime('%Y%m%d-%H%M%S')}"
    
    # Fire and forget
    asyncio.create_task(
        import_avatar_from_archive_async(
            tmp_path,
            Path("/state/avatars"),
            job_id=job_id
        )
    )
    
    return web.json_response({
        "ok": True,
        "job_id": job_id,
        "status": "processing"
    })

async def api_import_status(req: web.Request) -> web.Response:
    """Check import job status."""
    job_id = req.match_info["job_id"]
    
    # Look up job in some store (Redis, in-memory dict, etc.)
    result = import_job_store.get(job_id)
    if not result:
        return web.json_response(
            {"ok": False, "error": "job not found"},
            status=404
        )
    
    return web.json_response({
        "ok": True,
        "job_id": job_id,
        "status": result.status,
        "entity": result.entity,
        "warnings": result.warnings,
        "error": result.error,
    })

# Register routes
app.router.add_post("/v1/studio/avatars/export", api_export_avatar)
app.router.add_post("/v1/studio/avatars/import", api_import_avatar)
app.router.add_get("/v1/studio/avatars/import/{job_id}", api_import_status)
```

---

## Versioning & Compatibility Strategy

### Version Matrix

```
Schema Version 1 (Current)
├── Avatar manifest schema v2
├── Voice registers schema v1
├── Export format v1
└── Supported by: sparklive 1.2.0+

Schema Version 2 (Future, if drama3 changes)
├── Avatar manifest schema v3
├── Glitclip format v2
└── Supported by: sparklive 1.3.0+
└── Import compat: Can import v1 (with warnings)
```

### On-Disk Versioning

**METADATA.json tracks**:
- `export_format_version`: 1 (can upgrade to 2, 3, etc.)
- `compiled_models.ltx`: "2.5" (can upgrade to "2.6", etc.)
- `compiled_models.drama3`: "1st-gen" (can upgrade to "2nd-gen", etc.)
- `min_glitter_version`: "1.2.0" (minimum version needed to import)

### Import Logic

```python
def check_compatibility(metadata: dict) -> tuple[bool, list[str]]:
    """
    Returns (compatible, warnings)
    
    compatible = True if can import without issues
    warnings = list of version mismatches
    """
    warnings = []
    compatible = True
    
    # Check format version
    if metadata.get("export_format_version", 0) > 1:
        warnings.append(f"Archive uses newer format v{metadata['export_format_version']}")
    
    # Check min glitter version
    min_version = metadata.get("compatibility", {}).get("min_glitter_version", "1.0.0")
    if version.parse(_get_glitter_version()) < version.parse(min_version):
        warnings.append(f"Glitter version too old: have {_get_glitter_version()}, need {min_version}")
        compatible = False
    
    # Check model versions (warnings only, not incompatible)
    if metadata.get("export_type") == "full":
        export_ltx = metadata.get("compiled_models", {}).get("ltx")
        current_ltx = _get_ltx_version()
        if export_ltx != current_ltx:
            warnings.append(f"LTX version mismatch: export={export_ltx}, current={current_ltx}")
    
    return compatible, warnings
```

---

## Testing Checklist

### Manual Testing

```bash
# 1. Export alice as studio
curl -X POST http://localhost:9000/v1/studio/avatars/export \
  -H "Content-Type: application/json" \
  -d '{"entity": "alice", "tier": "studio"}' \
  -o /tmp/alice.sparklive-studio

# 2. Verify ZIP structure
unzip -l /tmp/alice.sparklive-studio

# 3. Import into new instance
curl -X POST http://localhost:9000/v1/studio/avatars/import \
  -F "file=@/tmp/alice.sparklive-studio" \
  -o /tmp/import_response.json

# 4. Check job status
JOB_ID=$(jq -r '.job_id' /tmp/import_response.json)
curl http://localhost:9000/v1/studio/avatars/import/$JOB_ID

# 5. Verify avatar works
curl http://localhost:9000/v1/studio/motions/alice
```

### Automated Tests

- Roundtrip tests (export → import → verify identical)
- Compression ratio validation
- Path normalization tests
- Conflict detection + resolution tests
- Model version compatibility tests
- Corrupted ZIP handling
- Partial file extraction recovery

---

## Deployment Rollout

### Phase 1 (Week 1-2)
- Merge export/import code
- Beta test with internal team
- Gather feedback on UX

### Phase 2 (Week 2-3)
- Add UI for export/import in studio
- Batch export (multiple avatars)
- Publish docs

### Phase 3 (Week 3+)
- Monitor for issues
- Plan Phase 2 enhancements (merge strategy, format upgrades)

---

## Success Criteria

✅ Users can export any avatar and import on clean machine
✅ All files preserved (image, voice, motions, registers)
✅ Studio tier works without pre-compilation
✅ Full tier works immediately (no recompilation)
✅ Proper error messages for conflicts/corruption
✅ Roundtrip tests pass (export → import → verify identical)
✅ <30 seconds for studio import (with compilation)
✅ <10 seconds for full import (no compilation)

---

**Complete advisory ready for implementation.**

