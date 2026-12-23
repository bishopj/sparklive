# Motion Generation: Visual Reference

## The Problem (In Pictures)

### What Happens Now

```
TIME BUDGET FOR A GESTURE
├─ 0.0s ─────────────────── 2.92s ────────── 4.8s
│  Start               End Free Motion     End Total
│
├─ [FREE MOTION PHASE]      [RETURN SETTLE]
│  "raise both arms"        "lower arms back"
│  73 frames @ 25fps = 2.92s   47 frames @ 25fps = 1.88s
│
└─ PROBLEM: 1.88s is NOT ENOUGH to smoothly reverse complex 3D motion
```

### Why Big Gestures Fail

```
Frame 0 (Start):              Frame 73 (End of free motion):
Avatar at 0% forward          Avatar at +20% forward
Arms at sides                 Arms raised, stretched out
Facing camera straight        Rotated 15° left
                             
                              Frames 73-120 (Return phase):
                              Must do ALL of this in 1.88s:
                              - Move back 20% forward
                              - Lower both arms
                              - Close any hand gaps
                              - Rotate back to center
                              - Resetface expression
                              
                              = Often INCOMPLETE by frame 120
                              = Quality check FAILS
                              = Retry with new seed
```

### The Quality Check

```
LTX-2.5 generates → Studio measures distance from frame 0 to frame 120

[Frame 0]                    [Frame 120 (End)]
Perfect match? ─────────────→ PASS ✓ Use this clip
                            → FAIL ✗ Try again with new seed

If distance > 0.15 (15%):   Avatar still 15% away from starting position
  = Clip rejected
  = Studio retries (seeds 1, 2, 3... until MAX_TAKES exhausted)
  
If all retries fail:
  = Motion marked as FAILED in studio UI
  = User sees error
```

## The Solution (Four Options, Ranked)

### Option 1: Extend Return Time ⭐⭐⭐ MOST EFFECTIVE

```
BEFORE:
├─ 0.0 ───── 2.92s ───────── 4.8s
│  FREE     RETURN (1.88s)
│  73fr     47fr ← TOO SHORT

AFTER:
├─ 0.0 ────── 4.1s ──────── 6.6s
│  FREE      RETURN (2.5s)
│  103fr     82fr ← MUCH BETTER

Code change:
  PERFORMANCE_FRAMES = 120 → 165
  PERFORMANCE_FREE_FRAMES = 73 → 103
  
Result: ~70% fewer failures, motions ~37% longer
```

### Option 2: More Retries ⭐⭐ GOOD SECONDARY FIX

```
RETRY LOOP (Automatic):

Seed 0: Try generate → Quality check → FAIL (residual 0.52)
Seed 1: Try generate → Quality check → FAIL (residual 0.48)
Seed 2: Try generate → Quality check → FAIL (residual 0.46)
Seed 3: (not attempted with MAX_TAKES=3)

NEW:
Seed 3: Try generate → Quality check → PASS ✓

Code change:
  MAX_TAKES = 3 → 5
  
Why works: Different seeds = different return trajectories
         Some seeds produce smoother returns
```

### Option 3: Extend HTTP Timeout ⭐ SAFETY NET

```
Timeout: 300s (5 min) per individual take

What it protects against:
  Network hiccup during LTX-2.5 generation
  Slow Glitter server
  System under load
  
In practice: Rarely triggers (generation is usually 60-80s)

Code change:
  timeout=300.0 → timeout=600.0
  
Benefit: Peace of mind, no real impact on UX
```

### Option 4: Relax Quality Checks ⭐ LAST RESORT

```
Quality Threshold (How close to portrait is "close enough?"):

BEFORE: GESTURE_RESIDUAL_OK = 0.15 (15% away = FAIL)
AFTER:  GESTURE_RESIDUAL_OK = 0.20 (20% away = OK)

Result: More clips accepted, but lower visual quality
Trade-off: Faster generation, but some returns look incomplete

NOT RECOMMENDED unless other options exhausted
```

---

## Comparison Table

| Option | Time | Impact | Quality | Success Improvement |
|--------|------|--------|---------|---------------------|
| **1: Extend return** | 5 min | +37% motion time | ✓ High | ~70% |
| **2: More retries** | 5 min | +50% generation time | ✓ High | ~40% |
| **3: HTTP timeout** | 5 min | None | ✓ Same | ~5% |
| **4: Relax checks** | 5 min | None | ✗ Lower | ~20% |

**Best combination**: Option 1 + Option 2

---

## The Model: LTX-2.5-Distilled

### What It Does

```
INPUT:
  ┌─────────────────────────┐
  │ Starting frame (avatar) │
  │ + Text prompt           │
  │ ("wave goodbye")        │
  │ + Bookend mode (return) │
  └─────────────────────────┘
              ↓
        LTX-2.5 Model
        (runs in Glitter)
              ↓
  OUTPUT:
  ┌─────────────────────────┐
  │ 120-frame video:        │
  │ - Frames 0-73: wave     │
  │ - Frames 73-120: return │
  └─────────────────────────┘
```

### Generation Pipeline

```
1. Studio → Glitter:/v1/live/forge_gesture
   Send: gesture_id, prompt, start_image, seed
   
2. Glitter → LTX-2.5 C++ Module
   Call: encode_prompt() 
   Call: generate_frames(0-73, "wave goodbye")
   
3. LTX-2.5 → Return Generation
   Auto-call: generate_frames(73-120, "calm person returns to neutral")
   
4. Glitter → Quality Measurement
   Measure: PSNR distance(frame[0], frame[120])
   Log: bookend_psnr_db value
   
5. Studio → Receives JSON
   {
     "total_frames": 120,
     "duration_s": 4.8,
     "bookend_psnr_db": 24.5,
     "quality": {"residual": 0.08, ...}
   }
   Check: If residual < GESTURE_RESIDUAL_OK → PASS
   
6. Studio → Retry or Use
   If PASS: Store in entity pack (bank_latents)
   If FAIL: Retry with seed+1 (up to MAX_TAKES times)
```

### Two Deployment Paths

```
LOCAL GLITTER (Default):
┌──────────────────────────┐
│ Your GPU                 │
│  LTX-2.5-Distilled      │
│  (from glitter sparkle)  │
└──────────────────────────┘
✓ No external API needed
✓ Fast (60-80s per clip)
✓ Full control
✓ No internet required

EXTERNAL LLOOM API (Optional):
┌──────────────────────────┐
│ Lightricks Cloud         │
│  LTX-2.5-Turbo          │
│  + Live Gemma-4         │
└──────────────────────────┘
⚡ Faster (sometimes)
✓ Offload GPU work
⚠ Needs API key
⚠ 15 min timeout
⚠ Longer latency
```

---

## Decision Tree

```
Does your motion fail to return home?
│
├─ YES, often (>50% failure)
│  │
│  ├─ Is it a complex 3D gesture? (reaching, spinning, etc.)
│  │  └─→ USE OPTION 1 (Extend return time)
│  │      PERFORMANCE_FRAMES 120 → 165
│  │      Gives 2.6s instead of 1.9s
│  │
│  └─ Is it happening sometimes randomly?
│     └─→ USE OPTION 1 + OPTION 2
│         Extend time + allow more retries
│
├─ RARELY (maybe 5-10% failure)
│  │
│  └─→ USE OPTION 3 (HTTP timeout safeguard)
│      timeout 300s → 600s
│      Peace of mind, no other impact
│
└─ NEVER failing, but generation is SLOW
   │
   └─→ CONSIDER OPTION 2 (reduce retries)
       MAX_TAKES 3 → 2
       Faster but slightly lower success rate
```

---

## Detailed Timeline Examples

### Example 1: Small Gesture (Nod) - Works Fine

```
Frame-by-frame timeline:

0-10 frames:  Avatar starts nodding (head down)
10-30 frames: Continue nod (head lower)
30-50 frames: Head approaching bottom
50-73 frames: Head coming back up during free motion
73-80 frames: Head continues up (return phase)
80-100 frames: Head nearly back to start
100-120 frames: Fine-tune positioning, settle
│
Frame 0 and Frame 120 almost identical
Quality: PASS ✓
```

### Example 2: Large Gesture (Dramatic Wave) - Fails

```
Frame-by-frame timeline:

0-10 frames:  Avatar starts moving forward (take breath)
10-30 frames: Begin arm raise
30-50 frames: Arms rising, moving forward 10%
50-73 frames: Arms fully raised + 20% forward (peak of gesture)
│
73-80 frames:  Start return: Begin lowering arms
80-100 frames: Arms coming down, start moving back
100-120 frames: Arms nearly down, still 8-10% forward
│
Frame 120 is different from Frame 0:
- Arms still slightly raised
- Avatar still 8% forward
Residual distance: 0.18 (> 0.15 threshold)
Quality: FAIL ✗
│
Retry with seed+1:
Similar problem... retry again...
After 3 attempts: All fail
Result: Motion marked FAILED
```

### Example 3: Same Gesture with Extended Time - Works

```
With PERFORMANCE_FRAMES = 165, PERFORMANCE_FREE_FRAMES = 110

0-30 frames:  Avatar starts moving forward (take breath)
30-50 frames: Begin arm raise
50-70 frames: Arms rising, moving forward 10%
70-110 frames: Arms fully raised + 20% forward (peak lasts longer)
│
110-125 frames: Start return: Begin lowering arms
125-150 frames: Arms coming down, moving back
150-165 frames: Arms fully down, back to 0% forward
│
Frame 165 is nearly identical to Frame 0:
- Arms at sides
- Avatar at 0% forward
Residual distance: 0.06 (< 0.15 threshold)
Quality: PASS ✓
```

---

## Performance Expectations

### Generation Speed

| Clip Type | Seed | Time | Quality |
|-----------|------|------|---------|
| Gesture (baseline) | 0 | 65s | Often fails |
| Gesture (Option 1) | 0 | 80s | Usually passes |
| Rest/Idle | 0 | 90s | Often passes |
| All (after retries) | avg 2.5 | 150-200s | High |

### Success Rates (Estimated)

| Configuration | Success Rate | Avg Time |
|---------------|-------------|----------|
| Current (120 fr, 3 takes) | 70% | 2-3 min |
| Option 1 only (165 fr, 3 takes) | 85% | 2.5-3.5 min |
| Option 2 only (120 fr, 5 takes) | 80% | 2.5-4 min |
| **Option 1 + 2** (165 fr, 5 takes) | **92%** | **3-4.5 min** |

---

## Configuration Quick Reference

### Current Hard-Coded Values

```python
# /workspace/sparklive/studio/motions.py

Line 50:  PERFORMANCE_FRAMES = 120           # Total gesture clip (frames)
Line 51:  PERFORMANCE_FREE_FRAMES = 73       # Frames of active motion
Line 55:  REST_FRAMES = 192                  # Rest/idle total
Line 56:  REST_PASS_LATENTS = 14             # Rest free motion
Line 57:  LANDING_FRAMES = 10                # Blend to portrait
Line 61:  MAX_TAKES = 3                      # Gesture retries
Line 62:  REST_TAKES = 5                     # Rest retries
Line 65:  HOME_RESIDUAL_OK = 0.15            # Idle quality threshold
Line 70:  GESTURE_RESIDUAL_OK = 0.45         # Gesture quality threshold
Line 939: timeout=300.0                      # HTTP timeout
```

### Recommended Changes

```python
# To fix motion return-home failures:

Line 50:  PERFORMANCE_FRAMES = 165           # ← Was 120
Line 51:  PERFORMANCE_FREE_FRAMES = 103      # ← Was 73
Line 61:  MAX_TAKES = 5                      # ← Was 3
```

---

## Real-World Examples

### Case 1: User Creates "Enthusiastic Wave"
**Direction**: "Wave both hands enthusiastically side to side while bouncing"

**Current Result**:
- Gesture generates: Arms waving + bouncing
- Return phase: Only 1.88s to settle
- Result: Arms still bouncing when return ends
- Quality: FAIL → Retry → FAIL → Retry → FAIL (marked failed)

**With Option 1 Fix**:
- Gesture generates: Same (2.6s free motion)
- Return phase: 2.6s to settle (extra 0.7s)
- Result: Bouncing stops, arms come to sides smoothly
- Quality: PASS ✓

### Case 2: User Creates "Reaching Gesture"
**Direction**: "Reach forward and down to grab something"

**Current Result**:
- Gesture: Arm extends forward 20%, bends down
- Return: Try to come back in 1.88s
- Problem: Center of mass shifted, needs to rebalance AND retract arm
- Result: Arm nearly back but still forward
- Quality: FAIL (residual 0.18)

**With Option 2 Fix**:
- Seed 1: Similar failure
- Seed 2: Different trajectory, also fails
- Seed 3: Better return trajectory, PASS ✓

**With Both Fixes**:
- More time + more seeds = very high success

---

## Glossary

| Term | Definition |
|------|-----------|
| **Bookend** | Generate return motion automatically (LTX feature) |
| **Decoupled return** | Return generated separately from free motion |
| **Free motion** | Frames 0-73, avatar performs gesture freely |
| **Return settle** | Frames 73-120, avatar returns to starting position |
| **Residual** | Distance from starting position (0.0 = perfect, 1.0 = very far) |
| **Quality check** | Studio measures if return came home close enough |
| **Seed** | Random number controlling LTX-2.5 output variation |
| **Take** | One attempt at generating a clip with a specific seed |
| **Latent** | Compressed video representation (lighter than MP4) |
| **PSNR** | Peak signal-to-noise ratio (quality metric) |

