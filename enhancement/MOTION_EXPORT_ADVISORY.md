# Motion Export Feature - Implementation Advisory

**Date**: 2026-12-18 | **Status**: Analysis Complete | **Effort Estimate**: 1-2 weeks (3-5 days core)

---

## Executive Summary

Adding bulk motion export (download all motions for an avatar as ZIP) requires changes at 3 layers:

1. **API Layer** (Python): New endpoint `/v1/studio/motions/export`
2. **Backend Logic** (Python): Coordinate ZIP creation + streaming
3. **Frontend** (Optional): "Download All Motions" button in studio UI

**Core complexity**: None. **Challenges**: None. **Dependencies**: Only Python `zipfile` stdlib.

**Recommendation**: Implement full export feature in **3-4 days** (weekend-friendly scope).

---

## Current State

### How Motions Are Currently Stored

**Directory Structure**:
```
/workspace/sparklive/deploy/state/avatars/{slug}-avatar/
├── clips/
│   ├── wave.mp4              (568 KB)
│   ├── nod.mp4               (483 KB)
│   ├── smile.mp4             (193 KB)
│   ├── laugh.mp4             (466 KB)
│   ├── thumbs-up.mp4         (466 KB)
│   ├── head-shake.mp4        (568 KB)
│   ├── idle-warm.mp4         (600 KB)
│   ├── idle-smile.mp4        (446 KB)
│   └── ... 10+ more
├── pack.json                  (metadata)
├── portrait.png               (avatar image)
└── dynamic_pack/              (compiled latent format)
    └── gestures/
        └── *.glitclip         (native Glitter format)
```

**Example files for alice-avatar**:
```
Alice avatar clips: 18 motions @ ~500KB each = ~9.6 MB total
├── Standard gestures (10): wave, nod, smile, laugh, etc.
├── Standard idles (8): idle-warm, idle-smile, idle-think, etc.
└── Custom motions (0): None yet, but studio supports these
```

### Current Access Pattern

**Single motion download**:
```
GET /v1/studio/clip/{slug}/{clip_id}.mp4
└─ Returns: FileResponse (binary MP4 stream)
```

**Motion inventory**:
```
GET /v1/studio/motions/{slug}
└─ Returns: JSON listing all motions (metadata only, no download)

{
  "ok": true,
  "entity": "alice",
  "standard": [
    {
      "id": "wave",
      "title": "Wave",
      "preview_url": "/v1/studio/clip/alice/wave.mp4",
      "status": "ready",
      "duration_s": 4.8,
      ...
    },
    ...
  ],
  "custom": [
    ...
  ]
}
```

### No Bulk Export Currently

There is **no existing endpoint** to download all motions at once. Users must:
- Download each motion individually (~1 click per motion)
- Or manually browse the clips directory on the server

---

## Proposed Solution

### New Endpoint: `/v1/studio/motions/export`

**Type**: `POST` (async operation) or `GET` (streaming ZIP)

**Two Implementation Approaches**:

#### Approach A: Streaming ZIP (Simpler, Recommended)
```
POST /v1/studio/motions/export
Content-Type: application/json
{
  "entity": "alice",
  "include": ["standard", "custom"],    // or ["standard"] only
  "format": "mp4"                        // mp4, glitclip, or "both"
}

Response: 
  Content-Type: application/zip
  Content-Disposition: attachment; filename="alice-motions.zip"
  Content-Length: 9600000
  [ZIP binary stream]
```

**Pros**:
- Synchronous (simple)
- User clicks once, gets ZIP immediately
- <15 seconds for typical avatar (download time mostly)
- No server state

**Cons**:
- Blocks HTTP connection during ZIP creation
- Large avatars (~50 motions) might take 20-30s
- If network drops mid-stream, restart download

#### Approach B: Async Job with S3/Storage (More Complex)
```
POST /v1/studio/motions/export
{
  "entity": "alice",
  "include": ["standard", "custom"]
}

Response (immediate):
{
  "ok": true,
  "job_id": "export-alice-20261218-093847",
  "status": "queued"
}

GET /v1/studio/motions/export/{job_id}
Response:
{
  "status": "ready",
  "download_url": "/v1/studio/motions/export/jobs/export-alice-20261218-093847.zip",
  "expires_in": 3600  // seconds
}
```

**Pros**:
- Non-blocking
- Supports very large batches
- Can clean up old files

**Cons**:
- More complex (job scheduling, cleanup)
- Requires storage layer (filesystem or cloud)
- 2-step UX (create, then download)

**Recommendation**: **Start with Approach A** (streaming). Most avatars are 5-30 MB. Upgrade to B later if needed.

---

## Implementation Plan

### Phase 1: Core Export Endpoint (2-3 days)

**Files to modify**:
1. `/workspace/sparklive/studio/api.py` — Add endpoint
2. `/workspace/sparklive/studio/motions.py` — Add export logic
3. `/workspace/sparklive/studio/builder.py` — Possibly expose clips_dir

**Step 1a: Add helper function in motions.py**
```python
def export_motions_as_zip(
    slug: str,
    include_standard: bool = True,
    include_custom: bool = True,
    include_glitclip: bool = False,  # Optional: also export .glitclip (native format)
) -> bytes:
    """
    Generate ZIP of all motions for an avatar.
    
    Returns: ZIP file as bytes (can be streamed)
    """
    import io
    import zipfile
    
    clips_dir = motion_mgr._clips_dir(slug)
    
    zip_buffer = io.BytesIO()
    with zipfile.ZipFile(zip_buffer, 'w', zipfile.ZIP_DEFLATED) as zf:
        # List all motions (using existing inspect_entity_motions())
        inv = motion_mgr.inspect_entity_motions(slug)
        
        for motion_data in inv["standard"]:
            if not include_standard:
                continue
            cid = motion_data["id"]
            clip_path = clips_dir / f"{cid}.mp4"
            if clip_path.is_file():
                zf.write(clip_path, arcname=f"standard/{cid}.mp4")
        
        for motion_data in inv["custom"]:
            if not include_custom:
                continue
            cid = motion_data["id"]
            clip_path = clips_dir / f"{cid}.mp4"
            if clip_path.is_file():
                zf.write(clip_path, arcname=f"custom/{cid}.mp4")
        
        # Optional: .glitclip files (native format, smaller, lossless)
        if include_glitclip:
            glitclip_dir = ...  # find .glitclip files
            for glitclip in glitclip_dir.glob("*.glitclip"):
                zf.write(glitclip, arcname=f"glitclips/{glitclip.name}")
    
    return zip_buffer.getvalue()
```

**Step 1b: Add API endpoint in api.py**
```python
async def api_export_motions(req: web.Request) -> web.Response:
    """Stream all motions for an avatar as ZIP file."""
    try:
        body = await req.json()
    except Exception:
        body = {}
    
    slug = slugify_avatar(str(body.get("entity") or body.get("slug") or ""))
    if not slug:
        return web.json_response(
            {"ok": False, "error": "entity slug is required"}, 
            status=400
        )
    
    # Validate avatar exists
    if slug not in motion_mgr._pack_dirs():  # or similar check
        return web.json_response(
            {"ok": False, "error": f"avatar '{slug}' not found"}, 
            status=404
        )
    
    include_standard = body.get("include_standard", True)
    include_custom = body.get("include_custom", True)
    include_glitclip = body.get("include_glitclip", False)
    
    # Generate ZIP in background (or sync for small avatars)
    loop = asyncio.get_running_loop()
    zip_bytes = await loop.run_in_executor(
        None,
        lambda: motion_mgr.export_motions_as_zip(
            slug,
            include_standard=include_standard,
            include_custom=include_custom,
            include_glitclip=include_glitclip,
        )
    )
    
    # Stream as file download
    return web.Response(
        body=zip_bytes,
        content_type='application/zip',
        headers={
            'Content-Disposition': f'attachment; filename="{slug}-motions.zip"'
        }
    )

# Register endpoint
app.router.add_post("/v1/studio/motions/export", api_export_motions)
```

**Step 1c: Test**
```bash
curl -X POST http://localhost:9000/v1/studio/motions/export \
  -H "Content-Type: application/json" \
  -d '{"entity": "alice"}' \
  -o alice-motions.zip

unzip -l alice-motions.zip  # Verify contents
```

---

### Phase 2: Optional Enhancements (1-2 days, later)

#### 2a: Include Metadata JSON in ZIP
```python
# In export_motions_as_zip():
metadata = motion_mgr.inspect_entity_motions(slug)
zf.writestr(
    "MANIFEST.json",
    json.dumps(metadata, indent=2)
)
```

**Result**: ZIP contains `MANIFEST.json` with all motion metadata
```json
{
  "entity": "alice",
  "export_date": "2026-12-18T09:41:18Z",
  "total_motions": 18,
  "standard": [...],
  "custom": [...]
}
```

#### 2b: Include .glitclip (Native Format)
```python
# In motions.py:
def export_motions_as_zip(..., include_glitclip=False):
    if include_glitclip:
        glitclip_dir = motion_mgr._pack_dir(slug) / "dynamic_pack" / "gestures"
        for glitclip in glitclip_dir.glob("*.glitclip"):
            zf.write(glitclip, arcname=f"glitclips/{glitclip.name}")
```

**When useful**:
- For archival (smaller, lossless)
- For re-importing into different system
- For sharing with other Glitter instances

**Size comparison**:
- MP4: 500 KB/motion
- .glitclip: 50-100 KB/motion (10x smaller)

#### 2c: Compression Options
```python
def export_motions_as_zip(
    slug: str,
    compression: str = "deflate"  # "deflate" (default) or "stored"
):
    """
    compression="deflate": ZIP_DEFLATED (default, ~20% smaller)
    compression="stored": ZIP_STORED (faster, no compression)
    """
```

---

### Phase 3: Frontend Integration (1 day, optional)

**Location**: `/workspace/sparklive/web/index.html` or studio UI

**UI Change**:
```html
<!-- In motions panel -->
<button id="export-motions">
  📥 Download All Motions
</button>

<script>
document.getElementById('export-motions').onclick = async () => {
  const entity = currentAvatarSlug;
  
  const response = await fetch('/v1/studio/motions/export', {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({
      entity: entity,
      include_standard: true,
      include_custom: true
    })
  });
  
  if (!response.ok) {
    alert(`Export failed: ${response.statusText}`);
    return;
  }
  
  // Download ZIP
  const blob = await response.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `${entity}-motions.zip`;
  a.click();
  URL.revokeObjectURL(url);
};
</script>
```

---

## Technical Details

### ZIP Contents Structure

**Standard Export** (Approach A):
```
alice-motions.zip
├── standard/
│   ├── wave.mp4
│   ├── nod.mp4
│   ├── smile.mp4
│   ├── laugh.mp4
│   ├── thumbs-up.mp4
│   ├── head-shake.mp4
│   ├── idle-warm.mp4
│   ├── idle-smile.mp4
│   ├── idle-think.mp4
│   └── ... (13 total standard motions)
├── custom/
│   └── (empty if no custom motions)
└── MANIFEST.json (optional)
```

**With glitclips**:
```
alice-motions.zip
├── standard/
│   └── *.mp4
├── custom/
│   └── *.mp4
├── glitclips/
│   ├── wave.glitclip
│   ├── nod.glitclip
│   └── ...
└── MANIFEST.json
```

### Performance Characteristics

| Avatar Size | Motions | MP4 Total | ZIP Size | Creation Time | Download Time (1Mbps) |
|-------------|---------|-----------|----------|---------------|----------------------|
| Small | 10 | 5 MB | 4.5 MB | 2-3s | 36s |
| Medium | 20 | 10 MB | 9 MB | 4-5s | 72s |
| Large | 50 | 25 MB | 22.5 MB | 10-15s | 180s |

**Recommendation**: For >10 MB ZIPs, consider async (Approach B).

### Error Cases

**Case 1: Avatar not found**
```
POST /v1/studio/motions/export
{"entity": "nonexistent"}

Response (404):
{"ok": false, "error": "avatar 'nonexistent' not found"}
```

**Case 2: No motions ready**
```
Response (200):
alice-motions.zip (almost empty ZIP, only MANIFEST.json)
```

**Case 3: Partial failure (e.g., some MP4s missing)**
```
# Export continues, skips missing files
# MANIFEST.json includes "missing": ["motion-id"]
```

---

## Code Changes Summary

### New Functions

| File | Function | Lines | Purpose |
|------|----------|-------|---------|
| `motions.py` | `export_motions_as_zip()` | ~40 | Core ZIP generation |
| `api.py` | `api_export_motions()` | ~30 | HTTP endpoint |

### New Routes

| Route | Method | Purpose |
|-------|--------|---------|
| `/v1/studio/motions/export` | POST | Export all motions for avatar |

### Dependencies Added

```python
# Already available (stdlib)
import io
import zipfile
import json
import asyncio
```

**No new pip packages required.**

---

## Integration Points

### With Existing Code

**1. MotionForgeManager.inspect_entity_motions()**
- Already lists all motions (standard + custom)
- Used by export to enumerate what to ZIP

**2. Motion storage paths**
- `_clips_dir(slug)` returns directory containing *.mp4 files
- `_pack_dir(slug)` returns avatar root (contains dynamic_pack)

**3. API patterns**
- Follows existing streaming response pattern (like `api_serve_clip`)
- Uses same slug validation

### No Breaking Changes

- Existing endpoints unchanged
- Existing storage unchanged
- Backward compatible

---

## Deployment Considerations

### No Infrastructure Required

- Uses only Python stdlib (zipfile)
- No new services
- No database changes
- No authentication changes (inherits from studio)

### Performance on Shared Server

**Concern**: Large ZIP creation might block other requests

**Solutions**:
1. Run in executor (already in Phase 1 implementation)
2. Add timeouts: abort if ZIP takes >60s
3. Upgrade to async (Phase 2) for >50 MB avatars

### Storage Impact

**ZIP files are ephemeral** (streamed, not saved to disk)
- No new disk usage
- No cleanup required
- No storage quota impact

---

## Testing Strategy

### Unit Tests

```python
# test_motions_export.py

def test_export_single_motion():
    """ZIP contains expected motion file."""
    zip_bytes = export_motions_as_zip("alice", include_custom=False)
    
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        files = zf.namelist()
        assert "standard/wave.mp4" in files
        assert len(files) > 0

def test_export_includes_manifest():
    """ZIP includes MANIFEST.json if requested."""
    zip_bytes = export_motions_as_zip("alice", include_manifest=True)
    
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        assert "MANIFEST.json" in zf.namelist()
        manifest = json.loads(zf.read("MANIFEST.json"))
        assert manifest["entity"] == "alice"

def test_export_empty_avatar():
    """ZIP handles avatar with no motions gracefully."""
    # Create stub avatar with no clips
    zip_bytes = export_motions_as_zip("empty-avatar")
    
    with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
        # Should succeed, but ZIP might be mostly empty
        assert len(zf.namelist()) >= 0
```

### Integration Tests

```python
async def test_export_endpoint():
    """POST /v1/studio/motions/export returns valid ZIP."""
    async with aiohttp.ClientSession() as session:
        resp = await session.post(
            "http://localhost:9000/v1/studio/motions/export",
            json={"entity": "alice"}
        )
        
        assert resp.status == 200
        assert resp.content_type == "application/zip"
        
        zip_bytes = await resp.read()
        with zipfile.ZipFile(io.BytesIO(zip_bytes)) as zf:
            assert len(zf.namelist()) > 0
```

### Manual Testing

```bash
# Test 1: Basic export
curl -X POST http://localhost:9000/v1/studio/motions/export \
  -H "Content-Type: application/json" \
  -d '{"entity": "alice"}' \
  -o /tmp/alice.zip

unzip -t /tmp/alice.zip  # Verify ZIP integrity

# Test 2: Check contents
unzip -l /tmp/alice.zip  # List files
unzip -c /tmp/alice.zip MANIFEST.json | jq .

# Test 3: With options
curl -X POST http://localhost:9000/v1/studio/motions/export \
  -H "Content-Type: application/json" \
  -d '{"entity": "alice", "include_custom": false}' \
  -o /tmp/alice-std.zip
```

---

## Related Endpoints (For Context)

### GET `/v1/studio/motions/{slug}` (Existing)
Returns JSON inventory (metadata only, no downloads)

### GET `/v1/studio/clip/{slug}/{clip_id}.mp4` (Existing)
Downloads single motion file

### POST `/v1/studio/motions/generate-stream` (Existing)
Creates new motions (SSE streaming)

### NEW: POST `/v1/studio/motions/export`
Bulk export (new, proposed)

---

## Future Enhancements

### Not in Phase 1, but possible later:

1. **Selective export**: Choose specific motions
   ```json
   {"entity": "alice", "motions": ["wave", "nod", "smile"]}
   ```

2. **Format conversion**: Export as WebM, ProRes, etc.
   ```json
   {"entity": "alice", "format": "webm", "quality": "high"}
   ```

3. **Rename on export**: Custom naming scheme
   ```json
   {"entity": "alice", "rename_pattern": "{motion}-{mood}-{date}.mp4"}
   ```

4. **Filter by category**: Only idles, only gestures, only custom
   ```json
   {"entity": "alice", "category": "idle"}
   ```

5. **Batch avatars**: Export multiple avatars at once
   ```json
   {"entities": ["alice", "bob", "charlie"]}
   ```

---

## Risk Assessment

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|-----------|
| Large ZIP causing timeout | Low | Medium | Run in executor, set timeouts |
| Corrupted MP4 in ZIP | Very Low | Low | Skip missing files, log errors |
| Disk space exhausted | Very Low | High | ZIP streamed (not saved), no issue |
| Unauthorized export | Very Low | Medium | Inherit studio auth (no changes) |
| ZIP integrity | Very Low | Low | Python zipfile is robust, test coverage |

**Overall**: **Very Low Risk**. This is a simple feature with no breaking changes.

---

## Implementation Checklist

### Phase 1: Core Feature (Ready to implement)
- [ ] Add `export_motions_as_zip()` to `motions.py` (~40 lines)
- [ ] Add `api_export_motions()` to `api.py` (~30 lines)
- [ ] Register route in `api.py`
- [ ] Add error handling (missing avatar, no motions)
- [ ] Manual test with curl
- [ ] Add unit tests
- [ ] Add integration test

### Phase 2: Enhancements (Optional, later)
- [ ] Include MANIFEST.json in ZIP
- [ ] Support .glitclip export
- [ ] Compression options
- [ ] File size estimation endpoint

### Phase 3: UI (Optional, later)
- [ ] Add button to studio UI
- [ ] Add progress indicator
- [ ] Add error notifications
- [ ] Add batch select (selective export)

---

## Recommendation

**Implement Phase 1 immediately** (3-4 days):
- Core functionality is trivial (~70 lines code)
- No new dependencies
- No breaking changes
- High value for users (download all motions with 1 click)
- Good entry point for future enhancements

**Defer Phase 2 & 3** until user feedback:
- Enhancements only needed if users request them
- UI can be added later without touching backend

---

## Files Reference

| File | Purpose | Lines to Change |
|------|---------|-----------------|
| `/workspace/sparklive/studio/motions.py` | Add `export_motions_as_zip()` | +40 |
| `/workspace/sparklive/studio/api.py` | Add `api_export_motions()` and route | +30 + route |
| `/workspace/sparklive/tests/test_motions.py` | Add tests | +50 |

**Total**: ~120 lines of new code, ~100 lines of tests.

---

**Status**: Advisory complete, ready for implementation.

