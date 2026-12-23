# New Advisories Summary (2026-12-18)

## What's New

Three comprehensive advisory documents were created to address:
1. **Avatar mouth detection & lip-sync positioning** (3 documents)
2. **Web UI layout changes** (1 document - created earlier)

**Status**: Advisory only (no code changes made)

---

## The Problem: Avatar Mouth Detection

### Why Lip-Sync Misses the Mouth

**Current situation:**
- Avatar displayed with **hardcoded CSS mask**: `radial-gradient(ellipse 47% 76% at 50% 63%...)`
- Mask assumes mouth is at **50% horizontal, 63% vertical**
- Mask assumes **head-and-shoulders framing**

**What happens with full-height avatar:**
- Head now only 25% of image height
- Mouth now at ~30% vertical (not 63%)
- Mask still points at 63% → **WRONG LOCATION**
- Lip-sync mouth movement appears on shoulders or chest
- **User sees mouth moving in the wrong place!**

### Why Expressions Work But Lip-Sync Doesn't

| Aspect | Expressions | Lip-Sync |
|--------|-------------|----------|
| **Applied as** | Pre-rendered video | Real-time viseme |
| **Mouth position** | Baked into video | Assumed (static) |
| **Per-avatar?** | Yes (custom for each) | No (generic) |
| **Detection needed?** | No | YES (but missing!) |
| **Result** | Always correct | Often wrong |

**Root cause:** Static CSS mask doesn't know actual mouth location per avatar.

---

## The Solution: 5-Phase Approach

### Phase 0: Detect Mouth Position
User uploads avatar → Interactive UI lets user click/drag to define mouth region → Save normalized coordinates

### Phase 1: Store Metadata
Create `metadata.json` per avatar with mouth dimensions

### Phase 2: Pass to Web Client
Gateway loads metadata, adds to `/v1/studio/avatars` response

### Phase 3: Generate Dynamic Mask
JavaScript generates CSS mask at ACTUAL mouth position (not hardcoded position)

### Phase 4: Fix Rendering
Account for `object-fit` behavior and scaling

### Phase 5: Test
Full-height, 3/4-height, expressions, regressions

**Total Effort:** 5-6 days

---

## Documentation Provided

### 1. MOUTH_DETECTION_QUICK_REFERENCE.md (10 KB)
**Start here for a quick overview**
- Problem in 3 sentences
- Current implementation breakdown
- 5 phases explained
- Implementation checklist
- Key files to modify
- Success criteria

**Read time:** 10 minutes

### 2. MOUTH_DETECTION_VISUAL_SUMMARY.md (13 KB)
**Visual learner? Start here**
- ASCII diagrams (problem visualization)
- Current vs proposed flow
- Decision tree (manual vs auto)
- Technical comparison
- Implementation timeline
- Risk assessment

**Read time:** 20 minutes

### 3. AVATAR_MOUTH_DETECTION_ADVISORY.md (18 KB)
**Complete implementation guide**
- Full problem analysis
- Why expressions work
- Why lip-sync fails
- Complete 5-phase breakdown
- Implementation strategy (2 paths analyzed)
- File locations to modify
- Pseudo-code examples
- Testing plan
- Troubleshooting

**Read time:** 25 minutes

### 4. WEB_UI_LEFT_LAYOUT_GUIDE.md (5.5 KB - created earlier)
**For moving call controls to left side**
- 4 essential CSS changes
- 1 optional change
- Code examples
- Testing checklist
- Risk assessment (LOW)

**Read time:** 15 minutes

---

## Key Decisions Made

### Path A: Manual Metadata (Recommended for MVP)
- ✅ Faster (3-4 days)
- ✅ No ML library needed
- ✅ User controls precision
- ⚠️ Requires user interaction per avatar

### Path B: Auto-Detection (Add later)
- ✅ Automatic (but +2-3 days)
- ✅ Faster for users
- ⚠️ Needs MediaPipe library
- ⚠️ Possible misdetection

**Recommendation:** Start with Path A, add Path B in phase 2

---

## Complexity & Risk Assessment

| Aspect | Rating | Notes |
|--------|--------|-------|
| **Complexity** | LOW ⭐ | No model changes, pure UI/CSS |
| **Risk** | LOW ⭐ | Backward compatible, gradual rollout |
| **Impact** | HIGH ✓ | Fixes full-height avatar lip-sync |
| **Effort** | 5-6 days | MVP with manual detection |

---

## Implementation Locations

**Files to CREATE:**
- `/workspace/sparklive/studio/avatars/{id}/metadata.json` (many files)

**Files to MODIFY:**
- `web/index.html` — Add `generateMouthMask()` function, change `object-fit`
- `bridge/minds.py` — Add `load_avatar_face_metrics()` function
- `bridge/adapters.py` — Load metadata, add to API response

**Files to INVESTIGATE:**
- `glitter/src/avatar_server.cpp` — Check FlashHead mouth config (likely no changes needed)

---

## Testing Strategy

### Before (Baseline - Broken):
- ✗ Full-height avatar talking → mouth movement on shoulders
- ✗ 3/4-height avatar talking → mouth off-center

### After (Target - Fixed):
- ✓ Full-height avatar talking → mouth movement in mouth region
- ✓ 3/4-height avatar talking → mouth movement scaled properly
- ✓ Expressions (smile, laugh, nod) → no regression
- ✓ Default avatars → no regression (backward compatible)

---

## Quick Navigation

**If you have 5 minutes:**
→ Read MOUTH_DETECTION_QUICK_REFERENCE.md

**If you have 20 minutes:**
→ Read MOUTH_DETECTION_VISUAL_SUMMARY.md (or above "Quick Reference")

**If you need full details:**
→ Read AVATAR_MOUTH_DETECTION_ADVISORY.md

**If you need to implement this:**
→ Follow the implementation checklist in QUICK_REFERENCE.md
→ Use file locations from ADVISORY.md
→ Refer to pseudo-code examples in ADVISORY.md

---

## Success Criteria

✅ When you can speak and the **mouth movement appears ON THE MOUTH** (not shoulders, not chest)
- For head-and-shoulders avatars
- For full-height avatars
- For 3/4-height avatars

✅ Expressions still work (smile, laugh, nod, etc.)

✅ No visual regressions on existing avatars

✅ Fallback works for missing metadata (backward compatible)

---

## Why This Matters

The current system was designed with one assumption: avatars are always framed as HEAD-AND-SHOULDERS. This assumption is baked into:
- The CSS mask position (50%, 63%)
- The viseme application logic
- The rendering pipeline

When you want FULL-HEIGHT or 3/4-HEIGHT avatars, this assumption breaks. The mask points to the wrong pixels, and lip-sync visemes apply to shoulders instead of the mouth.

The solution is elegant: **Just detect where the mouth actually is, and point the mask there instead.**

---

## Notes

- **This is a UI/rendering issue**, not an audio issue (visemes are correct)
- **Expressions work because they're pre-recorded** (mouth baked in)
- **Lip-sync fails because it's real-time** (needs to know mouth location)
- **The fix is display-layer only** (no video encoding changes)
- **Backward compatible** (old avatars work with default mask)
- **Incremental** (can add auto-detect later without breaking anything)

---

**All documents updated in:** `/workspace/sparklive/enhancement/INDEX.md`

**To get started:** Read MOUTH_DETECTION_QUICK_REFERENCE.md (10 minutes)
