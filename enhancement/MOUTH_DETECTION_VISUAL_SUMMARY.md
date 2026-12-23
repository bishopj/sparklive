# Avatar Mouth Detection: Visual Summary & Decision Tree

## The Problem Visual

```
CURRENT SITUATION (Head-and-Shoulders Only)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Stage Container (1024×1024px)
┌─────────────────────────────────────────┐
│                                         │
│         ╔═══════════════╗               │
│         ║      👁 👁    ║  ← Head        │
│         ║   ╭───────╮   ║                │
│         ║   │ Lip  │   ║  ← MOUTH       │
│         ║   ╰───────╯   ║                │
│         ║   Shoulders   ║               │
│         ╚═══════════════╝               │
│                                         │
│  Lip-sync mask: 50% horizontal × 63% vertical
│  ✓ Works perfectly (mouth in right region)
└─────────────────────────────────────────┘

PROBLEM: Full-Height Avatar
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Stage Container (1024×1024px)
┌─────────────────────────────────────────┐
│                                         │
│         ╔═══════════════╗               │
│         ║      👁 👁    ║  ← Head (now 25% of height)
│         ║   ╭───────╮   ║                │
│         ║   │ Lip  │   ║  ← MOUTH (much higher, smaller)
│         ║   ╰───────╯   ║                │
│         ║               ║               │
│         ║    Torso      ║               │
│         ║               ║               │
│         ║      Legs     ║               │
│         ║               ║               │
│         ╚═══════════════╝               │
│                                         │
│  Lip-sync mask: STILL 50% horiz × 63% vert
│  ✗ WRONG! Points at shoulders or chest
└─────────────────────────────────────────┘

RESULT: Lip sync movements appear on wrong part of face!
```

---

## Current vs Proposed Architecture

```
╔═══════════════════════════════════════════════════════════════════════╗
║                         CURRENT FLOW (Broken)                         ║
╚═══════════════════════════════════════════════════════════════════════╝

Avatar Image        Web Client              CSS Mask (Static)
   (1024×1024)      Display                 ┌──────────────┐
       │             ┌────────────┐         │  Ellipse     │
       │───────────→ │   Figure   │────────→│  47% × 76%   │
       │             │  Container │         │  at 50%, 63% │
       │             └────────────┘         └──────────────┘
       │                   │                        │
       └───────────────────┼────────────────────────┘
                           │
                           ▼
                      Displayed Avatar
                      
Problem: Static mask doesn't know where mouth actually is in this avatar


╔═══════════════════════════════════════════════════════════════════════╗
║                      PROPOSED FLOW (Fixed)                            ║
╚═══════════════════════════════════════════════════════════════════════╝

Avatar Creation:
  Upload Image ──────┐
                     │
                     ▼
  User clicks to define:        ┌─────────────────────┐
  • Head region                 │   Avatar Metadata   │
  • Mouth region         ┌─────→│  (New File!)        │
  • Eye positions        │      │                     │
                         │      │ mouth:              │
                         │      │   left: 0.48        │
                         │      │   top: 0.42         │
                         │      │   width: 0.04       │
                         │      │   height: 0.03      │
                         │      │                     │
                         │      │ head: {...}         │
                         │      │ framing: "full-ht"  │
                         │      └─────────────────────┘
                         │              │
                         └──────────────┘
                                │
                                ▼
                    Save metadata.json
                    per avatar


Runtime (Voice Call):
Avatar Metadata         API Endpoint              Web Client
   │                        │                        │
   ├─ metadata.json         │                        │
   │  (cached)              │                        │
   │                        │                        │
   └─ /v1/studio/avatars───→│                        │
      {                     │                        │
        avatar: "...",      │                        │
        face_metrics: {     │                        │
          mouth: {          │                        │
            left: 0.48,     │                        │
            top: 0.42,      │                        │
            ...             │                        │
          }                 │                        │
        }                   │                        │
      }                     │                        │
                            └────────────────────────→ generateMouthMask()
                                                       │
                                                       ▼
                                                  Dynamic CSS Mask
                                                  radial-gradient(
                                                    ellipse 4% 3%
                                                    at 48% 42%,
                                                    ...)
                                                       │
                                                       ▼
                                                  Apply to #figure
                                                       │
                                                       ▼
                                                  Lip-sync mouth
                                                  appears in RIGHT
                                                  place!
```

---

## Decision Tree: What Type of Avatar?

```
Is this avatar   NO   Use DEFAULT
head-and-shoulders?   metadata
       │               (or skip)
      YES
       │
       ▼
   ┌─────────────────────────────────────────────┐
   │  Capture Mouth Dimensions                   │
   │                                             │
   │  Option A: Manual (UI Click)                │
   │  - User uploads avatar image                │
   │  - Interactive overlay to define mouth     │
   │  - Quick, requires user input              │
   │                                             │
   │  Option B: Automatic (MediaPipe)            │
   │  - System analyzes image                    │
   │  - Detects 468 face landmarks              │
   │  - Automatic, requires library             │
   │                                             │
   │  Option C: Hybrid                           │
   │  - Automatic detection                     │
   │  - User can override if wrong              │
   │  - Best UX                                 │
   └─────────────────────────────────────────────┘
            │
            ▼
   Save mouth metadata:
   {
     "framing": "head-and-shoulders" |
                "3/4-height" |
                "full-height",
     "mouth": {
       "left": 0.48,    ← 0=left, 1=right
       "top": 0.42,     ← 0=top, 1=bottom
       "width": 0.04,   ← as % of image
       "height": 0.03
     }
   }
            │
            ▼
   At runtime: Use mouth position
   to generate DYNAMIC CSS mask
            │
            ▼
   Lip-sync applies to correct region!
```

---

## Why This Matters: Technical Comparison

```
╔════════════════════╦════════════════╦════════════════════╗
║ Aspect             ║ Expressions    ║ Lip-Sync           ║
╠════════════════════╬════════════════╬════════════════════╣
║ How Applied        ║ Pre-rendered   ║ Real-time viseme   ║
║                    ║ motion clips   ║ application        ║
╠════════════════════╬════════════════╬════════════════════╣
║ Mouth Position     ║ Baked into     ║ Assumed from       ║
║                    ║ video (correct)║ static config      ║
║                    ║                ║ (often wrong)      ║
╠════════════════════╬════════════════╬════════════════════╣
║ Why It Works       ║ Each clip was  ║ N/A                ║
║                    ║ recorded with  ║                    ║
║                    ║ THIS avatar,   ║                    ║
║                    ║ so mouth is    ║                    ║
║                    ║ in right place ║                    ║
╠════════════════════╬════════════════╬════════════════════╣
║ Why It Fails       ║ N/A            ║ When avatar is     ║
║                    ║                ║ different size/    ║
║                    ║                ║ position, viseme   ║
║                    ║                ║ applies to wrong   ║
║                    ║                ║ pixels             ║
╠════════════════════╬════════════════╬════════════════════╣
║ Solution           ║ No change      ║ Detect mouth       ║
║                    ║ needed         ║ position per       ║
║                    ║                ║ avatar, adjust     ║
║                    ║                ║ mask dynamically   ║
╚════════════════════╩════════════════╩════════════════════╝
```

---

## Implementation Timeline

```
Phase 0: Avatar Metadata Detection
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Effort: 1-2 days
└─ Manual: Add UI to click mouth region
└─ Auto: Integrate MediaPipe library
└─ Result: metadata.json per avatar

Phase 1-2: Backend & API
━━━━━━━━━━━━━━━━━━━━━━━━
Effort: 1 day
└─ Load metadata.json at startup
└─ Modify /v1/studio/avatars endpoint
└─ Return face_metrics with each avatar

Phase 3: Web Client Mask Generation
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Effort: 1 day
└─ Add generateMouthMask() function
└─ Apply dynamic CSS mask to #figure
└─ Fallback to default if no metadata

Phase 4: Rendering Adjustments
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Effort: 1 day
└─ Consider object-fit: contain vs cover
└─ Account for aspect ratio mismatch
└─ Verify scaling (--fs variable)

Phase 5: Testing & Refinement
━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Effort: 1 day
└─ Full-height avatars
└─ 3/4-height avatars
└─ Edge cases (aspect ratio, small size)
└─ Regression testing (expressions, default avatars)

TOTAL: 5-6 days
```

---

## Code Changes Required

```
File                                   Change Type       Complexity
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
/workspace/sparklive/studio/avatars/
  {id}/metadata.json                   CREATE            ⭐ (new files)

/workspace/sparklive/web/index.html    MODIFY CSS        ⭐⭐
  - object-fit property                MODIFY script     
  - generateMouthMask() function                         
  - Dynamic mask application                            

/workspace/sparklive/bridge/
  minds.py or adapters.py              MODIFY            ⭐ (1-2 functions)
  - Load metadata.json                                  
  - Return in API response                             

/workspace/glitter/
  avatar_server.cpp                    INVESTIGATE       ⭐⭐⭐
  - Check FlashHead config              (may not need     
  - Verify viseme scaling                changes)         

Legend: ⭐ = Simple, ⭐⭐ = Moderate, ⭐⭐⭐ = Complex
```

---

## Key Metrics: What to Measure

```
Before Implementation:
━━━━━━━━━━━━━━━━━━━━━━
✗ Full-height avatar talking
  → Mouth movement appears on shoulders or chest
✗ 3/4-height avatar talking
  → Mouth movement off-center or too large

After Implementation:
━━━━━━━━━━━━━━━━━━━━━━━━━
✓ Full-height avatar talking
  → Mouth movement confined to actual mouth region
  → Visemes (open, closed, shapes) match lip movement

✓ 3/4-height avatar talking
  → Mouth movement scaled appropriately
  → No drift as avatar moves or scales

✓ Expressions still work (no regression)
  → Smile, laugh, nod all display correctly

✓ Default avatars work (backward compatible)
  → Legacy avatars still work with static mask
  → No breaking changes
```

---

## Risk Assessment

```
Risk                          Mitigation                    Impact
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Metadata missing for          Use default mask if           Low
old avatars                   metadata not found            (graceful fallback)
                              
Mouth detection wrong         User can override in UI       Medium
(auto-detect)                 or recapture                  (need UI for it)
                              
Aspect ratio mismatch         Normalize to image dims       Low
                              not container dims            (math fix)
                              
FlashHead doesn't scale       Just use mask scaling;        Low
viseme size                   works at display layer        (acceptable)
                              
Performance impact            Minimal; just CSS mask       Low
(dynamic mask generation)     generation at load time       (one-time calc)
```

---

## Decision: Where to Start?

**Recommended: Start with Manual Metadata (Option A)**

✅ Faster to implement (no ML library)  
✅ User controls precision (can fix if needed)  
✅ Lower risk (clear user intent)  
✅ Can add auto-detect later  

**After MVP: Add Auto-Detection (Option B)**

Pros: Automatic, faster for users  
Cons: Requires MediaPipe, possible misdetection  

**Decision Point:**
- If you want it THIS WEEK: Manual only
- If you can wait 1-2 more weeks: Add auto-detect afterward
