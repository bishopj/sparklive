# Avatar Mouth Detection & Lip-Sync Positioning Advisory

**Problem**: Lip-sync mouth positioning misses the actual mouth when avatars are:
- Smaller than expected (not filling frame)
- Positioned higher on screen (not centered)
- Full-height or 3/4-height instead of head-and-shoulders only

**Current Status**: Expressions work perfectly; talking mouth misses because mouth detection logic is baked into static assumptions.

---

## Current Architecture

### 1. **Mask-Based Display (Web Client)**

[/workspace/sparklive/web/index.html:42-46]

```css
#figure { position: absolute; inset: 0; opacity: 0; transition: opacity .8s ease;
  -webkit-mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, #000 54%, transparent 100%);
  mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, #000 54%, transparent 100%); }
#figure.has { opacity: var(--fo, 1); }
#figure img, #figure video { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
```

**What this does:**
- `#figure` is positioned `inset: 0` (fills entire stage container)
- `object-fit: cover` scales/crops the image to fill the container while maintaining aspect ratio
- **Hardcoded radial-gradient mask**: `ellipse 47% 76% at 50% 63%`
  - Ellipse width: 47% of container width
  - Ellipse height: 76% of container height
  - Center point: 50% horizontal, 63% vertical (shifted DOWN from center)
  - Soft edge: 54% opacity threshold, fades to transparent at 100%

**Problem:** This mask is **static and assumes head-and-shoulders framing**.

---

### 2. **Stage Scaling Variables** [/workspace/sparklive/web/index.html:31-33, 54-57]

```css
#stage { position: fixed; left: 50%; bottom: 0; width: var(--fig); height: var(--fig);
  transform: translate(calc(-50% + var(--fx, 0vw)), var(--fy, 0vh)) scale(var(--fs, 1));
  transform-origin: 50% 100%; transition: transform 1s var(--ease); }

body[data-scene=home] { --fs: .5; --fo: 0; --ao: 0; }
body[data-scene=face] { --fs: .56; --fy: -27vh; }
body[data-scene=voice], body[data-scene=mind] { --fx: -15vw; }
body[data-scene=build] { --fs: .7; --fy: -16vh; }
body[data-scene=call].drawer { --fx: -13vw; }
```

**Variables:**
- `--fs` (scale): 0.5 to 0.7 depending on scene
- `--fx` (horizontal shift): -15vw in call scene
- `--fy` (vertical shift): -27vh to -16vh in some scenes
- `--fig`: `min(100vh, 118vw)` — the stage square size

**Problem:** These scale/position the entire **stage container**, not individual avatar features. The mouth mask stays static relative to the scaled image.

---

### 3. **Avatar Creation Assumptions** [/workspace/glitter/src/avatar_server.cpp:4562-4563]

When creating avatars, the prompt specifies:

```
"head filling the center, shoulders spanning the full bottom edge"
```

**This is the root assumption:**
- Avatar image is specifically framed as HEAD+SHOULDERS
- Head is centered horizontally
- Shoulders fill the bottom
- Mouth is roughly at the vertical center ± some offset

---

### 4. **Expressions Work Perfectly**

Expressions are applied via **different mechanism:**
- Stored as separate pre-rendered motion clips (idle, smile, laugh, nod, etc.)
- Applied as full-video overlays
- Loaded from `/v1/studio/avatars/{slug}/motions`
- Blended/faded in cleanly

**Why they work:** Expression clips ARE pre-framed correctly for their specific avatar. They already have the mouth in the right position because they were rendered with that avatar in mind.

**Why lip-sync fails:** Lip-sync is applied frame-by-frame to live video stream WITHOUT knowing where the mouth actually is in the current frame.

---

## The Lip-Sync Pipeline

### Where Lip-Sync Happens

**Glitter (C++): `/workspace/glitter/src/avatar_server.cpp:1285, 3064`**

```
"avatar stays alive, blinking, and lip-syncing instead of freezing"
"Smoothly glide mouth shut onto home via settle chunk"
"real-time lip-sync if speaking!"
```

This is FlashHead + Drama 3 combination:
- **FlashHead**: Generates 25 fps avatar video with facial expressions/blinking
- **Drama 3**: Generates voice audio with **viseme markers** (phonetic mouth shapes)
- **Lip-sync**: FlashHead receives viseme timing and applies mouth shapes to match

**Current assumption:** FlashHead renders at HEAD+SHOULDERS scale and knows where the mouth region is.

**Problem area:** When you use a full-height or 3/4-height avatar, the mouth becomes a DIFFERENT SIZE and DIFFERENT POSITION in the frame. FlashHead doesn't know this.

### How Visemes Are Applied

Visemes are phonetic mouth shapes (phonetic approximations):
- `/ə/` (schwa): Neutral/closed mouth
- `/i/` (see): Lips spread, teeth showing
- `/u/` (oo): Lips rounded
- `/ɑ/` (ah): Mouth wide open
- `/ɛ/` (eh): Mouth medium open
- etc.

FlashHead applies visemes to a **hardcoded mouth region** in its latent space. When you change avatar scale/position, that region is now pointing at the WRONG pixel coordinates.

---

## What Needs to Change

### **Phase 0: Avatar Metadata Detection** (Foundation)

**Goal:** Determine actual mouth dimensions and position for each avatar.

#### Option A: Manual Metadata (Simplest, User-Provided)

When creating/uploading an avatar, capture:

```json
{
  "avatar_id": "...",
  "framing": "head-and-shoulders" | "3/4-height" | "full-height",
  "head_position": {
    "left": 0.45,     // 0-1 normalized, 0 = left edge, 1 = right edge
    "top": 0.25,      // 0-1 normalized, 0 = top edge, 1 = bottom edge
    "width": 0.10,    // relative width of head (normalized)
    "height": 0.25    // relative height of head (normalized)
  },
  "mouth_position": {
    "left": 0.48,     // normalized X center
    "top": 0.42,      // normalized Y center (relative to image)
    "width": 0.04,    // mouth region width (normalized)
    "height": 0.03    // mouth region height (normalized)
  },
  "eye_distance": 0.07  // pupil-to-pupil distance (for expression scaling)
}
```

**Where captured:**
- During avatar creation in `/workspace/sparklive/studio.html` or via UI
- User uploads avatar image
- System shows the image with an interactive overlay
- User clicks/drags to define: head bounds, mouth bounds, eye distance
- Saved to avatar metadata

#### Option B: Automatic Detection (Complex, Server-Side)

Use image analysis when avatar is uploaded:
- MediaPipe Face Mesh (Python, runs on gateway)
- Detect 468 face landmarks including mouth corners
- Calculate mouth bounding box
- Extract head region bounds

**Code location:** New Python module in `/workspace/sparklive/bridge/avatar_analysis.py`

```python
import mediapipe as mp
from mediapipe.tasks import python

def analyze_avatar_face(image_path: str) -> dict:
    """
    Detect facial landmarks and return normalized bounds.
    Returns:
      {
        "head": {"left", "top", "width", "height"},
        "mouth": {"left", "top", "width", "height"},
        "eyes": {"left_x", "right_x", "y", "distance"},
        "face_orientation": "frontal" | "partial" | "not_detected"
      }
    """
```

---

### **Phase 1: Store Mouth Dimensions**

**Location:** Avatar metadata storage

Each avatar needs stored mouth information. Options:

**Option 1A: SQLite/Database**
Add table:
```sql
CREATE TABLE avatar_face_metrics (
  avatar_id TEXT PRIMARY KEY,
  framing TEXT,  -- "head-and-shoulders" | "3/4-height" | "full-height"
  head_left REAL, head_top REAL, head_width REAL, head_height REAL,
  mouth_left REAL, mouth_top REAL, mouth_width REAL, mouth_height REAL,
  eye_distance REAL,
  detected_at TIMESTAMP,
  manual_override BOOLEAN
);
```

**Option 1B: JSON Metadata File**
Store with avatar:
```
/workspace/sparklive/studio/avatars/{avatar_id}/metadata.json
```

**Option 1C: Extend Existing Glitter Avatar Bank**
Modify glitter's avatar manifest to include face metrics.

**Recommendation:** Option 1B (JSON files in avatar directories) is simplest and doesn't require DB schema changes.

---

### **Phase 2: Pass Mouth Position to Web Client**

**Current flow:**
```
Avatar image URL → Web client → Display with static mask
```

**New flow:**
```
Avatar image URL + mouth metadata → Web client → Display with dynamic mask
```

**Where to add metadata:**
- `/v1/studio/avatars` endpoint (list avatars)
- Each avatar object now includes:
  ```json
  {
    "slug": "...",
    "name": "...",
    "image_url": "...",
    "face_metrics": {
      "framing": "head-and-shoulders",
      "mouth": {"left": 0.48, "top": 0.42, "width": 0.04, "height": 0.03},
      "head": {"left": 0.45, "top": 0.25, "width": 0.10, "height": 0.25}
    }
  }
  ```

**Implementation:**
1. Gateway endpoint `/v1/studio/avatars` loads `metadata.json` from each avatar
2. Returns face_metrics with each avatar object
3. Web client receives this during load

---

### **Phase 3: Dynamic Mask Generation (Web Client)**

**Current:** Static CSS mask

```css
mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, #000 54%, transparent 100%);
```

**New:** Generate CSS mask from metadata

**Code location:** `/workspace/sparklive/web/index.html` script section

```javascript
function generateMouthMask(faceMetrics) {
  if (!faceMetrics?.mouth) {
    // Fallback to default if no metrics
    return "radial-gradient(ellipse 47% 76% at 50% 63%, #000 54%, transparent 100%)";
  }
  
  const { mouth, head } = faceMetrics;
  
  // mouth.left/top are normalized (0-1), convert to percentage
  const mouthCenterX = (mouth.left * 100).toFixed(2);
  const mouthCenterY = (mouth.top * 100).toFixed(2);
  const mouthWidth = (mouth.width * 100).toFixed(2);  // as % of image
  const mouthHeight = (mouth.height * 100).toFixed(2);
  
  // Create radial gradient centered on mouth
  return `radial-gradient(
    ellipse ${mouthWidth}% ${mouthHeight}% 
    at ${mouthCenterX}% ${mouthCenterY}%, 
    #000 54%, 
    transparent 100%
  )`;
}

// When avatar loads:
const faceMetrics = currentAvatar.face_metrics;
const maskValue = generateMouthMask(faceMetrics);
document.getElementById('figure').style.maskImage = maskValue;
document.getElementById('figure').style.webkitMaskImage = maskValue;
```

**Result:** Instead of static `at 50% 63%`, mask center moves to actual mouth position (e.g., `at 48% 42%`).

---

### **Phase 4: Account for Stage Scaling**

**Problem:** Even with correct mouth mask, when stage scales (--fs: .5, etc.), the mask scales WITH the image but `object-fit: cover` might reposition the image inside the container.

**Current rendering:**
1. Avatar image: 1024×1024 pixels
2. #figure container: fills #stage
3. #stage container: scaled by --fs, --fx, --fy
4. Image inside: positioned via `object-fit: cover` (may crop/shift)
5. Mask applied: static radial gradient

**Problem:** `object-fit: cover` might shift the image horizontally or vertically depending on aspect ratio mismatch.

**Solution: Use `object-fit: contain` OR `object-position`**

```css
#figure img, #figure video {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: contain;  /* Don't crop, fit entire image */
  object-position: center;  /* Center it within container */
}
```

**Trade-off:**
- `object-fit: cover`: Fills container but crops edges (current)
- `object-fit: contain`: Shows full avatar but adds letterbox (proposed)

**Alternative:** Keep `object-fit: cover` but adjust mask to account for it. This is complex; `contain` is simpler.

---

### **Phase 5: FlashHead Configuration**

**Location:** `/workspace/glitter` configuration or Glitter API calls

When calling FlashHead to generate avatar video, need to provide:

```json
{
  "avatar_id": "...",
  "mouth_region": {
    "center_x": 0.48,
    "center_y": 0.42,
    "width": 0.04,
    "height": 0.03,
    "framing": "head-and-shoulders" | "3/4-height" | "full-height"
  },
  "viseme_config": {
    "scale_to_framing": true,  // Scale viseme effects by framing type
    "sensitivity": 1.0
  }
}
```

**Current assumption in FlashHead:**
- Mouth region is always at some hardcoded offset
- Viseme application assumes head-and-shoulders

**What needs to change:**
- When rendering avatar video, FlashHead should scale its viseme application based on actual mouth dimensions
- Full-height avatar mouth visemes should be SMALLER (apply to smaller region)
- 3/4-height mouth visemes should be MEDIUM
- Head-and-shoulders mouth visemes should be LARGE (default)

**Investigation needed:** Check if FlashHead has configuration for this, or if it's hardcoded.

---

## Implementation Strategy

### **Minimal Viable Approach (Recommended)**

**Effort:** ~3-5 days

1. **Day 1:** Implement Option 1B + 1A (manual metadata entry in studio)
   - Add interactive overlay in studio to click/drag mouth bounds
   - Save to `avatar_metadata.json`

2. **Day 2:** Implement Phase 2 (endpoint returns metadata)
   - Modify `/v1/studio/avatars` to load and return metadata
   - Test with curl

3. **Day 3:** Implement Phase 3 (dynamic mask generation)
   - JavaScript to generate CSS mask from metadata
   - Test with different avatar sizes

4. **Day 4:** Implement Phase 4 (fix object-fit)
   - Change `object-fit: cover` → `object-fit: contain`
   - Test framing across scenes

5. **Day 5:** Test + refinement
   - Full-height avatars
   - 3/4-height avatars
   - Different screen sizes

### **Advanced Approach (Future)**

After MVP works, add:
- Automatic detection (Phase 1B with MediaPipe)
- FlashHead configuration (Phase 5)
- Per-scene mouth scaling (adaptive based on --fs variable)
- Mouth region smoothing (avoid jitter)

---

## Implementation Location Map

| Component | File | Change |
|-----------|------|--------|
| **Avatar Metadata** | `/workspace/sparklive/studio/avatars/{id}/metadata.json` | CREATE new files |
| **Metadata Load** | `/workspace/sparklive/bridge/minds.py` or new `avatar_analysis.py` | ADD metadata loading function |
| **API Endpoint** | `/workspace/sparklive/bridge/adapters.py` or existing API | MODIFY `/v1/studio/avatars` response |
| **Mask Generation** | `/workspace/sparklive/web/index.html` (script section) | ADD generateMouthMask() function |
| **CSS** | `/workspace/sparklive/web/index.html` (style section) | CHANGE object-fit, ADD dynamic mask update |
| **FlashHead Config** | `/workspace/glitter/src/avatar_server.cpp` | INVESTIGATE if configurable, MODIFY if needed |

---

## Key Questions & Assumptions

**Q1: Does FlashHead have configurable mouth region settings?**
- Need to investigate glitter API for FlashHead calls
- May already support mouth region configuration
- If not, viseme scaling happens at web client level (mask adjustment only)

**Q2: Should object-fit be `contain` or `cover`?**
- `contain`: Shows full avatar, adds letterbox, mouth always visible
- `cover`: Fills container, may crop sides, more "cinematic"
- **Recommendation:** Use `contain` for reliability, then revisit

**Q3: How to handle avatar aspect ratio mismatch?**
- If avatar is very wide or very tall
- Mouth position changes if aspect ratio doesn't match container
- Solution: Normalize coordinates to account for aspect ratio

**Q4: Can we detect mouth automatically with MediaPipe?**
- Yes, but requires library dependency
- Good for validation and fallback
- Can be added in Phase 2 (after MVP)

**Q5: Should mouth scaling be linear or exponential?**
- Full-height mouth viseme: 100% size
- 3/4-height mouth: ~75% size
- Head-and-shoulders mouth: ~50% size
- **Linear scaling probably sufficient**

---

## Why Expressions Work But Lip-Sync Doesn't

**Expressions (Work):**
- Pre-rendered full-body motion clips
- Each expression (smile, laugh, nod) was recorded with THAT avatar
- Mouth position is already baked into the video
- Just overlay and blend
- **No detection needed**

**Lip-Sync (Broken):**
- Real-time viseme application to live video
- System assumes specific mouth region (from head-and-shoulders assumption)
- When avatar is different size/position, visemes apply to wrong pixels
- Mouth looks correct in expression clips (which are pre-recorded) but wrong during speech
- **Detection of actual mouth position is ESSENTIAL**

---

## Testing Plan

### Desktop Testing

**Test 1: Head-and-Shoulders Avatar**
- Load existing avatar
- Generate mouth metadata with defaults
- Verify lip-sync works (baseline)
- Verify no regression

**Test 2: Full-Height Avatar**
- Create avatar with full body visible
- Capture mouth metadata (smaller position, smaller size)
- Verify mask is generated correctly (mouth region shows)
- Verify lip-sync mouth movement is confined to mouth region
- Verify expressions still work

**Test 3: 3/4-Height Avatar**
- Create avatar with 3/4 body
- Verify intermediate positioning
- Verify lip-sync scale is proportional

**Test 4: Small Avatar**
- Scale avatar down (--fs: .3)
- Verify mask scales correctly
- Verify mouth moves appropriately
- No drift or jitter

### Edge Cases

**Test 5: Aspect Ratio Mismatch**
- Very wide avatar (16:9) in square container
- Verify mouth position accounts for letterbox
- Mouth should still be centered

**Test 6: Very Tall Avatar**
- Narrow avatar (3:4) in square container
- Verify mouth position is correct vertically
- No vertical offset

---

## Rollout & Fallback

**Rollout:**
1. Add optional `metadata.json` per avatar (backward compatible)
2. If metadata missing, use default mask (current behavior)
3. When metadata present, use dynamic mask
4. No breaking changes

**Fallback:**
- If mouth metadata not available, use original static mask
- Expressions always work (no metadata needed)
- Lip-sync degrades gracefully

---

## Notes

- **This is a UI/rendering issue, not an audio issue.** The mouth visemes are correct; the display region is wrong.
- **Expressions work because they're pre-recorded.** Lip-sync fails because it's real-time.
- **Mask-based approach is clean.** No need to modify avatar video encoding; just adjust display mask.
- **Metadata can be manual or automatic.** Manual is faster to implement; automatic is more robust.
- **Consider user experience: Some users may upload avatars expecting "auto-detect" but that requires MediaPipe.**
