# Avatar Image Display & Cropping Advisory

**Date**: 2026-12-18 | **Status**: Planning | **Complexity**: Low-Medium | **Effort**: 3-5 days

## Executive Summary

Currently, avatar portrait images sometimes get cropped at the top or bottom of the display due to a **mismatch between:**
1. The mask-image shape (ellipse-based vignette)
2. The image scaling/positioning (`object-fit: cover`)
3. The varying aspect ratios of source images

The image also **gently moves while idle** (floating animation), which can amplify cropping at the extremes.

**Recommendation**: Implement **dynamic framing** based on face detection to intelligently position and scale each image, while preserving the gentle idle animation and vignette mask.

---

## Current Architecture

### Web UI Image Display (`/workspace/sparklive/web/index.html`)

```html
<div id="stage">
  <div id="figure">
    <img id="still" alt="" />
    <video id="clip" playsinline muted loop></video>
    <video id="live" playsinline autoplay muted></video>
  </div>
  <!-- aura (glow/lighting effect) -->
  <!-- motes (particle effects) -->
</div>
```

### CSS Styling

```css
#stage {
  position: fixed;
  left: 50%;
  bottom: 0;
  width: var(--fig);              /* min(100vh, 118vw) */
  height: var(--fig);
  transform: translate(calc(-50% + var(--fx, 0vw)), var(--fy, 0vh)) 
             scale(var(--fs, 1));
  transform-origin: 50% 100%;
}

#figure {
  position: absolute;
  inset: 0;                       /* Stretches to fill #stage */
  -webkit-mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, 
                                       #000 54%, transparent 100%);
  mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, 
                               #000 54%, transparent 100%);
}

#figure img, #figure video {
  position: absolute;
  inset: 0;                       /* Stretches to fill #figure */
  width: 100%;
  height: 100%;
  object-fit: cover;              /* 🔴 KEY ISSUE: Crops to fill */
}
```

### The Vignette Mask

The mask-image creates an **ellipse-shaped vignette**:
- **Shape**: Ellipse (47% width, 76% height)
- **Center**: 50% horizontal, 63% vertical (slightly lower)
- **Feather**: Smooth transition from opaque (54%) to transparent (100%)
- **Effect**: Hides edges, focuses attention on center

**Works well for**: Head-and-shoulders avatars (designed for this)

**Problem**: Full-height or 3/4-height avatars have face at different position → Vignette doesn't align with actual face → Top/bottom of image gets clipped before reaching the vignette edge.

### The Gentle Idle Motion

**Currently**: The image moves gently while idle, implemented through:
1. **Stage transform** (line 32): `transform: translate(...) scale(...)`
2. **JavaScript-driven**? Or CSS animation?
3. **Result**: Image subtly floats in position

**Investigation needed**: Find where this animation is defined. Not obvious in CSS or main animation section.

### Avatar Manifest Structure

Each avatar's `manifest.json` includes:

```json
{
  "schema_version": 2,
  "slug": "alice",
  "name": "Alice",
  "home": "identity/home.png",
  "framing": {
    "faceCrop": [0.0, 0.0, 1.0, 1.0]  // [left, top, right, bottom]
  },
  "voice": {
    "refAudio": "voice/reference.wav"
  },
  ...
}
```

**Key Field**: `framing.faceCrop` — Defines which portion of the image contains the face
- Format: [left, top, right, bottom] as normalized coordinates (0.0-1.0)
- Example: [0.1, 0.2, 0.9, 0.8] = image crop, 10% margin on left/right, 20% on top, 20% on bottom
- **Currently**: Not used by web UI! The portal/face is in raw image coordinates.

---

## Problem Analysis

### Why Images Get Cropped

**Scenario 1: Full-Height Avatar (1200×1500 px, 0.8 aspect ratio)**
```
#stage dimensions: 118vw × 118vw (assume 1500px square)
#figure dimensions: 100% × 100% = 1500×1500

object-fit: cover (CSS default for images)
  → Scale image to FILL #figure while maintaining aspect ratio
  → Image 1200×1500 fits: scale to 1500×1500
  → Height matches, but width is insufficient
  → Image STRETCHES horizontally
  → OR image is CROPPED at top/bottom to fill the square

Actually object-fit: cover works differently:
  → Find smallest scale where image covers entire container
  → 1200×1500 in 1500×1500 container
  → Scale factor needed: max(1500/1200, 1500/1500) = 1.25
  → Scaled image: 1500×1875
  → Positioned at center: crop top 187.5 & bottom 187.5
  → Result: Face at center of full-height avatar gets cropped!
```

**Root Cause**: `object-fit: cover` always crops to fill. For non-square images, top/bottom are removed.

### Why Vignette Mask Isn't Helping

The mask-image creates a soft edge:
```
Ellipse at 50%, 63% (center, slightly low)
  → Hides ~24% from left, ~24% from right
  → Hides ~24% from top, ~37% from bottom
  → But if image is ALREADY CROPPED by object-fit,
     the mask doesn't restore the cropped pixels!
```

**Example**:
- Full-height avatar: face at 40-60% height
- object-fit: cover crops 15% from top, 15% from bottom
- Face now at 25-45% height (moved up)
- Mask expects face at 40-60%
- Result: Vignette misaligns, hides part of face or shows hair/shoulders

### Why Gentle Motion Amplifies It

If the image is animated to move gently:
```
Idle animation: translate(0, ±10px) over time
  → Pushes image up/down
  → Interacts with existing crop
  → Top may go off-screen (cropped by mask)
  → Or bottom goes off-screen
```

---

## Solution: Dynamic Framing System

### Architecture

```
Avatar Portrait Display Pipeline
├── 1. Load image + framing metadata
├── 2. Detect/extract face position (or use framing.faceCrop)
├── 3. Calculate optimal scale + position
│   └── Ensure face stays centered within vignette
├── 4. Apply CSS transforms (scale, translate)
├── 5. Animate gently (within safe bounds)
└── 6. Render with vignette mask

Result: Consistent face positioning, no cropping, retained animation
```

### Implementation Approaches

#### **Approach A: CSS-Only (Quickest)**

**Concept**: Change `object-fit: cover` → `object-fit: contain`

**Changes**:
```css
#figure img, #figure video {
  object-fit: contain;              /* Show entire image, may have letterbox */
  object-position: 50% 45%;         /* Position face center, slightly up */
  background: radial-gradient(...); /* Match vignette behind */
}
```

**Pros**:
- ✅ Zero backend changes
- ✅ 1 line CSS edit
- ✅ Works immediately
- ✅ Preserves animation

**Cons**:
- ❌ Image may not fill entire viewport (letterbox visible around vignette)
- ❌ Less immersive (not maximizing display)
- ⚠️ Works only if image aspect ratio is close to container

**Risk**: Low

---

#### **Approach B: Framing-Aware Scaling (Recommended)**

**Concept**: Read `framing.faceCrop` from manifest, calculate scale + position to keep face centered.

**Implementation**:

**1. Extend web UI to load metadata** (`/workspace/sparklive/web/index.html`):
```javascript
// Load avatar metadata when setting still image
async function setStill(url, forming = false, avatarSlug = null) {
  const img = $("still");
  $("figure").classList.toggle("has", Boolean(url));
  if (!url) {
    clearImageFraming();
    return;
  }
  
  if (img.getAttribute("src") !== url) img.src = url;
  img.classList.remove("form");
  
  // NEW: Load framing metadata
  if (avatarSlug) {
    await applyImageFraming(avatarSlug, img);
  } else {
    clearImageFraming();
  }
  
  if (forming) { void img.offsetWidth; img.classList.add("form"); }
}

async function applyImageFraming(slug, imgElement) {
  try {
    // Fetch avatar metadata from /v1/studio/avatars?entity={slug}
    const resp = await fetch(`/v1/studio/avatars?entity=${slug}`);
    const data = await resp.json();
    const avatar = data.avatars?.[0];
    
    if (!avatar?.framing?.faceCrop) {
      clearImageFraming();
      return;
    }
    
    const [left, top, right, bottom] = avatar.framing.faceCrop;
    
    // Calculate scale + position to fit face in vignette
    // Vignette center: 50%, 63%
    // Target: face crop region center at 50%, 63% of container
    
    const faceWidth = right - left;    // e.g., 0.8
    const faceHeight = bottom - top;   // e.g., 0.6
    const faceAspect = faceWidth / faceHeight;
    
    // Container is square (--fig = min(100vh, 118vw))
    const containerAspect = 1.0;
    
    // Calculate scale: fit face crop into center region
    const scale = containerAspect / faceAspect;  // e.g., 1.0 / 1.33 = 0.75
    
    // Calculate translation to center face crop at 50%, 63%
    const faceCenterX = left + faceWidth / 2;    // e.g., 0.5
    const faceCenterY = top + faceHeight / 2;    // e.g., 0.5
    
    // Target position (normalized to container):
    const targetX = 0.50;
    const targetY = 0.63;
    
    // Translation in pixels (assume 1500px container):
    const translateX = (targetX - faceCenterX) * 100 * scale;
    const translateY = (targetY - faceCenterY) * 100 * scale;
    
    // Apply via CSS custom properties
    imgElement.style.setProperty("--img-scale", scale.toFixed(3));
    imgElement.style.setProperty("--img-tx", `${translateX.toFixed(1)}px`);
    imgElement.style.setProperty("--img-ty", `${translateY.toFixed(1)}px`);
    
  } catch (err) {
    console.warn("Could not apply framing:", err);
    clearImageFraming();
  }
}

function clearImageFraming() {
  const img = $("still");
  img.style.removeProperty("--img-scale");
  img.style.removeProperty("--img-tx");
  img.style.removeProperty("--img-ty");
}
```

**2. Update CSS** to use framing transforms:
```css
#figure img, #figure video {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  object-fit: cover;
  
  /* Apply dynamic framing transform */
  transform: 
    scale(var(--img-scale, 1)) 
    translate(var(--img-tx, 0), var(--img-ty, 0));
  transform-origin: 50% 50%;
  transition: transform .4s ease;  /* Smooth when changing avatars */
}
```

**3. Update all `setStill()` calls to pass `slug`**:
```javascript
// In startCall() function:
await startCall(slug);
setStill(portraitOf(slug), false, slug);  // Pass slug

// In voice scene:
setStill(portraitOf(slug), false, slug);

// In face builder:
pickFace(index) {
  setStill(S.draft.portraits[i], forming, S.edit);  // May not have slug yet
}
```

**Pros**:
- ✅ Uses existing metadata (framing.faceCrop in manifest)
- ✅ No new files needed
- ✅ Works with new + existing avatars (graceful fallback)
- ✅ Fine-grained control per avatar
- ✅ Preserves animation (transform-based)
- ✅ Smooth transitions

**Cons**:
- ⚠️ Requires framing metadata in manifest (but already there!)
- ⚠️ Adds fetch call per avatar (small network cost)
- ⚠️ Needs update to all setStill() callsites

**Risk**: Low-Medium

---

#### **Approach C: AI Face Detection (Most Robust)**

**Concept**: Detect face bounding box at runtime using ML, adjust framing automatically.

**Implementation**:
```javascript
// Use ml5.js or face-api.js for face detection
import * as faceapi from "@vladmandic/face-api";

async function detectFaceAndFrame(imgElement) {
  const detections = await faceapi.detectAllFaces(imgElement);
  if (detections.length === 0) {
    clearImageFraming();  // Fallback to default
    return;
  }
  
  const bbox = detections[0].box;
  
  // Convert pixel coords to normalized coordinates
  const left = bbox.x / imgElement.width;
  const top = bbox.y / imgElement.height;
  const right = (bbox.x + bbox.width) / imgElement.width;
  const bottom = (bbox.y + bbox.height) / imgElement.height;
  
  // Apply framing (same logic as Approach B)
  const faceCrop = [left, top, right, bottom];
  applyFramingFromDetection(faceCrop, imgElement);
}
```

**Pros**:
- ✅ Works even if manifest framing is missing/wrong
- ✅ Adapts to any image automatically
- ✅ Robust to cropping artifacts

**Cons**:
- ❌ Requires new dependency (~100KB ml5 library)
- ❌ Adds 500ms+ latency per image (ML inference)
- ❌ May fail on artistic/stylized avatars
- ❌ Overkill for this use case

**Risk**: High (adds dependency, latency, potential misdetection)

---

### Preserving Gentle Idle Motion

The gentle motion should be preserved as a **secondary animation** applied AFTER framing:

```css
#figure img, #figure video {
  transform: 
    scale(var(--img-scale, 1)) 
    translate(var(--img-tx, 0), var(--img-ty, 0))
    translateY(var(--idle-sway, 0));  /* NEW: Idle animation */
  transition: ...;
}

/* Idle animation: gentle up/down motion */
@keyframes idle-sway {
  0%, 100% { --idle-sway: 0px; }
  50% { --idle-sway: 8px; }
}

#figure.idle img {
  animation: idle-sway 4s ease-in-out infinite;
}
```

**Result**: 
1. Framing positions face correctly
2. Idle animation applies gentle motion within safe bounds
3. Vignette mask hides extremes
4. No clipping!

---

### Preserving Vignette Mask

The mask-image should NOT change:

```css
#figure {
  -webkit-mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, 
                                       #000 54%, transparent 100%);
  mask-image: radial-gradient(ellipse 47% 76% at 50% 63%, 
                               #000 54%, transparent 100%);
}
```

The mask continues to hide edges and vignette the display. With proper framing, the face stays within the mask's opaque region.

---

## Recommendation: Phased Implementation

### Phase 1 (Quick): Approach A (1-2 days)
**Goal**: Immediate relief, test if the issue is `object-fit: cover`

**Changes**:
1. Change `object-fit: cover` → `object-fit: contain` in CSS
2. Test with 3-4 avatars of different aspect ratios
3. Adjust `object-position` as needed (e.g., 50% 45%)

**Risk**: Low
**Benefit**: Immediate visual improvement
**Next**: If letterboxing is unacceptable, move to Phase 2

### Phase 2 (Recommended): Approach B (3-5 days)
**Goal**: Optimal framing using manifest metadata

**Changes**:
1. Enhance `setStill()` to accept slug
2. Fetch avatar metadata when setting image
3. Calculate optimal scale + position from framing.faceCrop
4. Apply via CSS custom properties
5. Update callsites to pass slug

**Risk**: Low-Medium
**Benefit**: Perfect framing per avatar, no letterboxing
**Testing**: Roundtrip with 10+ avatars

### Phase 3 (Optional): Add AI Fallback
**Goal**: Handle avatars with missing/incorrect framing

**Changes**:
1. Add face detection library
2. If framing missing, detect face at runtime
3. Apply calculated framing

**Risk**: Medium
**Benefit**: Robustness for edge cases
**Timeline**: Can defer to future sprint

---

## Implementation Details

### Phase 1: CSS-Only Changes

**File**: `/workspace/sparklive/web/index.html` (line 46)

**Current**:
```css
#figure img, #figure video { 
  position: absolute; inset: 0; width: 100%; height: 100%; 
  object-fit: cover; 
}
```

**Change to**:
```css
#figure img, #figure video { 
  position: absolute; inset: 0; width: 100%; height: 100%; 
  object-fit: contain;
  object-position: 50% 45%;
  background: radial-gradient(ellipse 47% 76% at 50% 63%, 
                               rgba(10,12,20,.8), transparent);
}
```

**Testing**:
```
1. Load home scene with avatar cards
2. Click avatar to enter voice/mind scene
3. Portrait displays without cropping
4. Scroll through 5+ avatars, verify consistency
5. Test with custom-uploaded portrait (various aspect ratios)
```

---

### Phase 2: Dynamic Framing (Detailed)

#### File 1: Enhance `setStill()` function

**Location**: `/workspace/sparklive/web/index.html` (~line 610)

**Before**:
```javascript
function setStill(url, forming = false) {
  const img = $("still");
  $("figure").classList.toggle("has", Boolean(url));
  if (!url) return;
  if (img.getAttribute("src") !== url) img.src = url;
  img.classList.remove("form");
  if (forming) { void img.offsetWidth; img.classList.add("form"); }
}
```

**After**:
```javascript
function setStill(url, forming = false, entitySlug = null) {
  const img = $("still");
  $("figure").classList.toggle("has", Boolean(url));
  if (!url) {
    clearImageFraming();
    return;
  }
  
  if (img.getAttribute("src") !== url) img.src = url;
  img.classList.remove("form");
  
  // Load and apply framing if slug provided
  if (entitySlug && S.health?.portraits?.[entitySlug]) {
    applyImageFraming(entitySlug, img);
  } else {
    clearImageFraming();
  }
  
  if (forming) { void img.offsetWidth; img.classList.add("form"); }
}

async function applyImageFraming(slug, imgElement) {
  try {
    // Skip if avatar doesn't have metadata yet
    const meta = S.health?.meta?.[slug];
    if (!meta?.framing?.faceCrop) {
      clearImageFraming();
      return;
    }
    
    const [left, top, right, bottom] = meta.framing.faceCrop;
    
    // Calculate optimal scale/position to fit face in vignette
    const faceWidth = right - left;
    const faceHeight = bottom - top;
    
    if (faceWidth <= 0 || faceHeight <= 0) {
      clearImageFraming();
      return;
    }
    
    const faceAspect = faceWidth / faceHeight;
    const containerAspect = 1.0;  // Vignette container is square
    
    // Scale to fit face crop into display
    const scale = Math.min(1.0, containerAspect / faceAspect);
    
    // Calculate translation to center face at vignette center (50%, 63%)
    const faceCenterX = left + faceWidth / 2;
    const faceCenterY = top + faceHeight / 2;
    
    // Target in normalized coords
    const targetX = 0.50;
    const targetY = 0.63;
    
    // Translation in pixels (assume container width from CSS variable)
    const containerWidth = parseFloat(
      getComputedStyle(document.documentElement).getPropertyValue("--fig")
    ) || 1500;
    
    const translateXPx = (targetX - faceCenterX) * containerWidth * scale;
    const translateYPx = (targetY - faceCenterY) * containerWidth * scale;
    
    imgElement.style.setProperty("--img-scale", scale.toFixed(3));
    imgElement.style.setProperty("--img-tx", `${translateXPx.toFixed(1)}px`);
    imgElement.style.setProperty("--img-ty", `${translateYPx.toFixed(1)}px`);
    
  } catch (err) {
    console.warn(`Could not apply framing for ${slug}:`, err);
    clearImageFraming();
  }
}

function clearImageFraming() {
  const img = $("still");
  img.style.removeProperty("--img-scale");
  img.style.removeProperty("--img-tx");
  img.style.removeProperty("--img-ty");
}
```

#### File 2: Update CSS for framing transforms

**Location**: `/workspace/sparklive/web/index.html` (line 46)

**Current**:
```css
#figure img, #figure video { 
  position: absolute; inset: 0; width: 100%; height: 100%; 
  object-fit: cover; 
}
```

**Update to**:
```css
#figure img, #figure video { 
  position: absolute; inset: 0; width: 100%; height: 100%; 
  object-fit: cover;
  
  /* Dynamic framing via CSS custom properties */
  transform: 
    scale(var(--img-scale, 1)) 
    translate(var(--img-tx, 0), var(--img-ty, 0));
  transform-origin: 50% 50%;
  transition: transform .4s ease;
}
```

#### File 3: Update all `setStill()` callsites

**Location**: `/workspace/sparklive/web/index.html`

**Find & update** (5-6 locations):

1. **Line ~692** (home scene):
```javascript
setStill("");  // No change needed
```

2. **Line ~702** (start new):
```javascript
setStill("");  // No change needed
```

3. **Line ~719** (pick face in builder):
```javascript
// Before:
setStill(S.draft.portraits[i], forming);

// After:
setStill(S.draft.portraits[i], forming, S.edit);  // Pass current edit slug if available
```

4. **Line ~1201** (voice scene):
```javascript
// Before:
setStill(portraitOf(slug));

// After:
setStill(portraitOf(slug), false, slug);
```

5. **Line ~1367** (call scene):
```javascript
// Before:
setStill(portraitOf(slug));

// After:
setStill(portraitOf(slug), false, slug);
```

---

## Testing Checklist

### Phase 1 Testing (CSS-Only)
- [ ] Load web UI
- [ ] Navigate to home scene (cards visible)
- [ ] Click avatar to voice scene
- [ ] Portrait displays with proper aspect ratio (no cropping)
- [ ] No letterbox visible (or acceptable letterbox)
- [ ] Switch between 5+ avatars, verify consistency
- [ ] Upload custom portrait via face builder, test display
- [ ] Check on mobile (responsive)
- [ ] Verify vignette mask still works

### Phase 2 Testing (Dynamic Framing)
- [ ] Metadata loaded correctly (check console)
- [ ] Framing transforms applied (check computed styles)
- [ ] Face positioned at center of vignette
- [ ] No cropping at top/bottom
- [ ] Smooth transition when changing avatars
- [ ] Fallback to default if metadata missing
- [ ] Test with avatars of different aspect ratios:
  - [ ] Square (1:1)
  - [ ] Portrait (3:4)
  - [ ] Full-height (1:1.5)
  - [ ] Wide (4:3)
- [ ] Browser console: no errors
- [ ] Performance: <100ms latency for framing calc

### Animation Testing
- [ ] Idle gentle motion still works
- [ ] Motion animates within safe bounds (no visible cropping at extremes)
- [ ] Vignette mask edges smooth and consistent
- [ ] Speaking/aura animation unaffected

---

## Files to Modify (Phase 2)

```
web/
  └── index.html
      ├── Line 46: Update #figure img CSS to use transforms
      ├── Line 610: Enhance setStill() signature + implementation
      ├── Line 625: Add applyImageFraming() function
      ├── Line 650: Add clearImageFraming() function
      ├── Line 719: Update pickFace() callsite
      ├── Line 1201: Update voice scene setStill() call
      └── Line 1367: Update call scene setStill() call
```

**Total changes**: ~200 lines of code

---

## Migration for Existing Avatars

**Current avatars**: Most have `framing.faceCrop` already defined
- Sample manifest: `[0.0, 0.0, 1.0, 1.0]` (full image is face crop)
- Means: entire image is used as face region

**New avatars**: Should define more precise crops
- Example for head-and-shoulders: `[0.1, 0.15, 0.9, 0.85]`
- Example for full-height: `[0.15, 0.1, 0.85, 0.9]`

**Fallback**: If framing missing, default to [0.0, 0.0, 1.0, 1.0] (use entire image)

---

## Gentle Idle Motion: Implementation

**Current State**: Not found in CSS or obvious animations. Needs investigation.

**Hypothesis 1**: Motion applied via WebRTC stream (engine sends video with subtle bob)
- **If true**: No web UI changes needed, motion is built-in

**Hypothesis 2**: Motion applied via CSS animation (needs search)
- **If true**: May need to adjust bounds to prevent crop

**Hypothesis 3**: Motion applied via JavaScript requestAnimationFrame
- **If true**: Needs bounds checking or integration with framing

**Action**: Search bridge/gateway code for idle/sway/gentle/wave animations.

---

## Risk Assessment

| Aspect | Phase 1 | Phase 2 | Phase 3 |
|--------|---------|---------|---------|
| **Breaking change** | ❌ No | ❌ No | ❌ No |
| **New dependencies** | ❌ No | ❌ No | ⚠️ ML5.js |
| **Performance impact** | ✅ None | ⚠️ 1 fetch/avatar | ⚠️ 500ms+ ML |
| **User experience** | ✅ Better | ✅ Optimal | ✅ Robust |
| **Effort** | ✅ 1-2 days | ✅ 3-5 days | ⚠️ 1 week |
| **Testing complexity** | ✅ Low | ⚠️ Medium | ⚠️ High |

---

## Decision Matrix

**Choose Phase 1 if:**
- You need a quick fix this week
- Letterboxing is acceptable
- Most avatars are close to 1:1 aspect ratio

**Choose Phase 2 if:**
- You want perfect framing for all avatars
- You have time for 3-5 days
- You want to maintain existing metadata

**Choose Phase 3 if:**
- You want maximum robustness
- Incorrect framing is a recurring problem
- ML latency is acceptable

---

## Recommendation

**→ Implement Phase 1 (CSS) + Phase 2 (Framing)**

**Timeline**: 4-6 days total
1. Day 1-2: Phase 1 (CSS-only), test, verify improvement
2. Day 3-5: Phase 2 (dynamic framing), test with 10+ avatars
3. Day 6: Polish, edge cases, documentation

**Result**: Optimal framing per avatar, no cropping, retained animation, smooth transitions.

---

## Open Questions

1. **Idle motion source**: Where does the gentle floating motion come from?
   - WebRTC stream (engine-side)?
   - CSS animation?
   - JavaScript requestAnimationFrame?

2. **Framing data quality**: How many existing avatars have accurate `framing.faceCrop` values?
   - Are they manually set, auto-detected, or defaulted to [0, 0, 1, 1]?
   - Should we add a migration script to auto-detect?

3. **Performance preference**: Is <100ms latency acceptable for framing calculations?
   - Current load: image display is instant
   - New load: +1 fetch + JS calculations
   - Acceptable trade-off?

4. **Mobile experience**: Should framing adapt to viewport size?
   - Current: responsive via CSS
   - New: may need viewport-aware calculations

---

**Document ready for implementation!** Which phase should we start with?

