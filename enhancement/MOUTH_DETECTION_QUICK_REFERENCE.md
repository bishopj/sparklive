# Avatar Mouth Detection: Quick Reference Checklist

## The Problem in 3 Sentences

1. **Expressions work perfectly** because they're pre-rendered videos with the mouth baked in
2. **Lip-sync fails** because it assumes the mouth is at a fixed position (50%, 63% of screen)
3. **When avatars are full-height or 3/4-height**, the mouth is in a different position, so visemes apply to the wrong pixels

---

## Current Implementation: Static Everything

**Where lip-sync currently happens:**
- Glitter (C++): `avatar_server.cpp:1285, 3064` — FlashHead + Drama 3 render 25 fps video
- Web Client (JavaScript): `index.html:42-46` — Apply hardcoded CSS mask

**The hardcoded mask:**
```css
mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, #000 54%, transparent 100%);
```

This assumes:
- Mouth is at 50% horizontal (center)
- Mouth is at 63% vertical (lower-center)
- Full-width head (47%)
- Full-height face (76%)

**Problem:** This works for HEAD-AND-SHOULDERS only. For other framing, it points at the wrong place.

---

## What Needs to Happen: 5 Phases

### Phase 0️⃣: Detect Mouth Position

```
When user creates/uploads avatar:

Option A (Manual - Recommended for MVP):
  Avatar Image ──→ Studio shows interactive overlay ──→ User clicks to define:
                     • Head region bounds
                     • MOUTH region (this is the key!)
                     • Eye positions
                       └─→ Save to metadata.json

Option B (Auto - Add later):
  Avatar Image ──→ MediaPipe face detection ──→ Extract mouth bounding box
                     └─→ Save to metadata.json

Result: metadata.json per avatar
{
  "framing": "head-and-shoulders" | "3/4-height" | "full-height",
  "mouth": {
    "left": 0.48,    // 0 = left edge, 1 = right edge, 0.48 = 48%
    "top": 0.42,     // 0 = top edge, 1 = bottom edge, 0.42 = 42%
    "width": 0.04,   // 4% of image width
    "height": 0.03   // 3% of image height
  },
  "head": { ... },
  "eye_distance": 0.07
}
```

---

### Phase 1️⃣: Store Metadata

```
Location: /workspace/sparklive/studio/avatars/{avatar_id}/metadata.json

Each avatar gets ONE metadata.json file containing face metrics.

If not present, system uses default (backward compatible).
If present, system uses it for dynamic mask.
```

**Files to create:**
- Mechanism to load `metadata.json` per avatar (Python function)

**Files to modify:**
- `/workspace/sparklive/bridge/minds.py` or new `avatar_analysis.py`
  - Add function: `load_avatar_face_metrics(avatar_id) -> dict`

---

### Phase 2️⃣: Pass to Web Client

```
Before:
GET /v1/studio/avatars
Response: {
  "avatars": [
    { "slug": "...", "name": "...", "image_url": "..." }
  ]
}

After:
GET /v1/studio/avatars
Response: {
  "avatars": [
    {
      "slug": "...",
      "name": "...",
      "image_url": "...",
      "face_metrics": {        // ← NEW
        "framing": "head-and-shoulders",
        "mouth": {
          "left": 0.48,
          "top": 0.42,
          "width": 0.04,
          "height": 0.03
        }
      }
    }
  ]
}
```

**Files to modify:**
- `/workspace/sparklive/bridge/adapters.py` (or existing avatar endpoint)
  - Load `metadata.json` for each avatar
  - Add to response object

---

### Phase 3️⃣: Generate Dynamic Mask

```
Current (Static):
#figure { mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, ...); }

New (Dynamic):
function generateMouthMask(faceMetrics) {
  if (!faceMetrics?.mouth) {
    return "radial-gradient(ellipse 47% 76% at 50% 63%, ...)";  // fallback
  }
  
  const m = faceMetrics.mouth;
  const centerX = (m.left * 100).toFixed(2);
  const centerY = (m.top * 100).toFixed(2);
  const w = (m.width * 100).toFixed(2);
  const h = (m.height * 100).toFixed(2);
  
  return `radial-gradient(ellipse ${w}% ${h}% at ${centerX}% ${centerY}%, #000 54%, transparent 100%)`;
}

// When avatar loads:
const metrics = currentAvatar.face_metrics;
const mask = generateMouthMask(metrics);
document.getElementById('figure').style.maskImage = mask;
document.getElementById('figure').style.webkitMaskImage = mask;
```

**Files to modify:**
- `/workspace/sparklive/web/index.html`
  - Add `generateMouthMask()` function in `<script>` section
  - Add mask update when avatar loads

---

### Phase 4️⃣: Fix Rendering Issues

```
Current:
#figure img, #figure video { object-fit: cover; }

Problem: "cover" can crop or shift the image, changing where the mouth appears.

Solution (probably):
#figure img, #figure video { object-fit: contain; }

Benefit: Entire avatar visible, mouth position stays consistent.
Trade-off: Adds black letterbox if aspect ratio doesn't match container.

Alternative:
#figure img, #figure video { object-fit: cover; object-position: center; }

Benefit: Still crops, but always centered.
Trade-off: More complex, still might miss mouth for extreme aspect ratios.

Recommendation: Try `contain` first (simpler, more reliable).
```

**Files to modify:**
- `/workspace/sparklive/web/index.html`
  - Change `object-fit: cover;` to `object-fit: contain;` (or similar)
  - Test to verify mouth stays centered

---

### Phase 5️⃣: Test Everything

```
Regression Tests (Must Pass):
  ✓ Default avatars still work (static mask fallback)
  ✓ Expressions (smile, laugh, nod) still work
  ✓ No visual regressions on existing avatars

New Avatar Tests:
  ✓ Full-height avatar
    - Mouth movement confined to mouth region (not shoulders)
    - Viseme shapes (open, closed, shapes) match lips

  ✓ 3/4-height avatar
    - Mouth movement appropriate scale
    - No drift when avatar moves/scales

  ✓ Small avatar (--fs: 0.3)
    - Mask scales proportionally
    - No jitter

Edge Cases:
  ✓ Wide avatar (16:9) in square container
    - Mouth position correct (accounts for letterbox)

  ✓ Tall avatar (3:4) in square container
    - Mouth position correct vertically
    - No vertical offset error
```

---

## Implementation Checklist

### Pre-Implementation: Plan
- [ ] Decide: Manual metadata entry (A) or auto-detection (B)?
- [ ] Check if FlashHead has mouth region config (investigate glitter)
- [ ] Determine: `object-fit: cover` → `contain`? Or keep `cover`?

### Phase 0: Metadata Detection (1-2 days)
- [ ] Create interactive UI in studio to click/drag mouth region
  - [ ] Show avatar image on canvas
  - [ ] User defines: head bounds, mouth bounds, eye positions
  - [ ] Real-time visual feedback (red box around mouth)
  - [ ] Save button exports to JSON

### Phase 1: Storage (0.5 days)
- [ ] Create `/workspace/sparklive/studio/avatars/{id}/metadata.json` files
- [ ] Add Python function to load metadata
- [ ] Handle missing metadata gracefully (fallback to default)

### Phase 2: API (0.5 days)
- [ ] Modify `/v1/studio/avatars` endpoint
- [ ] Load `metadata.json` for each avatar
- [ ] Add `face_metrics` to response
- [ ] Test with curl

### Phase 3: Web Client (1 day)
- [ ] Add `generateMouthMask()` function
- [ ] Hook to load event (when avatar changes)
- [ ] Apply dynamic mask to `#figure`
- [ ] Test in browser console

### Phase 4: Rendering (0.5 days)
- [ ] Decide: `object-fit` strategy
- [ ] Update CSS
- [ ] Test aspect ratio handling

### Phase 5: Testing (1 day)
- [ ] Regression: Default avatars
- [ ] Regression: Expressions
- [ ] New: Full-height avatar
- [ ] New: 3/4-height avatar
- [ ] New: Small avatar
- [ ] Edge: Aspect ratios

### Phase 6: Documentation (0.5 days)
- [ ] Update studio README
- [ ] Document metadata.json format
- [ ] Add troubleshooting guide

**TOTAL: 5-6 days**

---

## Key Files to Modify/Create

```
CREATE:
  /workspace/sparklive/studio/avatars/{id}/metadata.json  (many files)
  /workspace/sparklive/enhancement/MOUTH_DETECTION_*.md   (documentation)

MODIFY:
  /workspace/sparklive/web/index.html                     (CSS + JS)
    - Change object-fit (optional)
    - Add generateMouthMask() function
    - Apply mask on avatar load

  /workspace/sparklive/bridge/minds.py                    (or new file)
    - Add load_avatar_face_metrics() function
    - Load metadata.json per avatar

  /workspace/sparklive/bridge/adapters.py                 (or existing endpoint)
    - Add face_metrics to /v1/studio/avatars response

INVESTIGATE:
  /workspace/glitter/src/avatar_server.cpp                (no changes expected)
    - Check if FlashHead has mouth region config
    - Verify viseme scaling options
```

---

## Decision: What to Implement First?

**Minimal MVP (Fastest, Recommended):**
1. Manual metadata entry (UI to click mouth region)
2. Store as JSON per avatar
3. Dynamic CSS mask generation
4. No FlashHead changes
5. Time: 3-4 days

**Complete Solution (Best):**
1. Auto-detect (MediaPipe) + manual override
2. Store as JSON + database
3. Dynamic mask + FlashHead config
4. Full integration
5. Time: 1-2 weeks

**Recommendation: Start with MVP, add auto-detect later.**

---

## Why This Solution Works

| Problem | Root Cause | Solution |
|---------|-----------|----------|
| Lip-sync mouth misses | Static mask at 50%, 63% | Dynamic mask from metadata |
| Expressions work | Pre-rendered per avatar | No change needed |
| Full-height avatar broken | Mouth now at 30%, 40% | Metadata captures actual position |
| Scaling issues | object-fit: cover crops | Switch to contain (or account for it) |
| Backward compat? | Old avatars have no metadata | Fallback to default mask |

---

## Success Criteria

✅ When you can speak and the mouth movement appears ON THE MOUTH (not shoulders, not chest)  
✅ For head-and-shoulders avatars  
✅ For full-height avatars  
✅ For 3/4-height avatars  
✅ Expressions still work (smile, laugh, nod, etc.)  
✅ No visual regressions  
✅ Fallback to default for missing metadata  

---

## Notes

- **This is a UI/rendering issue**, not audio (the visemes are correct, the display region is wrong)
- **Expressions work because they're pre-recorded** (mouth is baked in)
- **Lip-sync fails because it's real-time** (needs to know where the mouth is)
- **The solution is elegant**: Just change where the mask points (no video encoding changes)
- **Backward compatible**: Old avatars work with default mask
- **Incremental implementation**: Can add auto-detect later without changing anything else
