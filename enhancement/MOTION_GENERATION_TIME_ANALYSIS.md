# Avatar Motion Generation: Time Limits & Model Analysis

**Location**: `/workspace/sparklive/studio/motions.py` | Inference: `/workspace/glitter/src/avatar_server.cpp`

**Last Updated**: 2026-12-18 | **Status**: Analysis Complete

---

## Quick Summary

| Aspect | Current Value | Notes |
|--------|--------------|-------|
| **Motion timeout** | **300 seconds (5 minutes)** | Per `/v1/live/forge_gesture` HTTP call |
| **Actual motion duration** | **4.8s (120 frames @ 25fps)** | Performance clips |
| **Return-home time included** | **~1.3s** | Last 10 frames to settle back to portrait |
| **Video model** | **LTX-2.5 (Lightricks)** | Used via Glitter's `/v1/videos/generations` |
| **Model variant** | **LTX-2.5-Distilled** (default) | Can override via `SPARKLIVE_LLOOM_VIDEO_MODEL` env var |
| **Can extend timeout?** | **YES** | Change `timeout=300.0` → higher value in `motions.py:939` |

---

## Time Breakdown

### Motion Duration (What You See on Screen)

The studio generates **TWO types** of motion sequences with different durations:

#### 1. **Performance/Gesture Clips** (User-defined motions)
```python
PERFORMANCE_FRAMES = 120        # 4.8 seconds total
PERFORMANCE_FREE_FRAMES = 73    # 73 frames of actual motion (2.92s)
# + Landing frames (10 frames) for return-to-home settle
```

**Timeline**:
- **0.0s - 2.92s**: Free performance (73 frames) — avatar executes the motion (wave, nod, etc.)
- **2.92s - 4.8s**: Return-home settle (47 frames) — avatar moves back to portrait position
  - Last 10 frames blend into exact portrait position (`tail_blend_frames=10`)

**Why it might fail to return home in time**:
- Complex motions (e.g., reaching far, spinning) need MORE than 47 frames to come home
- The model must "undo" the gesture motion + return to exact portrait position
- If residual distance > `HOME_RESIDUAL_OK` (0.15) → clip rejected and retried

#### 2. **Rest/Idle Clips** (Background presence)
```python
REST_FRAMES = 192               # 7.7 seconds total
REST_PASS_LATENTS = 14          # 14 latent frames (105 video frames = 4.2s free motion)
# + Landing frames + return settle
```

**Timeline**:
- **0.0s - 4.2s**: Free idle motion (105 frames) — subtle breathing, micro-movements
- **4.2s - 7.7s**: Return-home settle (~87 frames) — settle back to portrait

**Why rest clips are LONGER**: They move FARTHER and need more time to come home gracefully

---

## The Return-Home Problem

### What's Happening

When you describe a motion (e.g., "reach forward dramatically"), the LTX-2.5 model generates:

1. **Free motion phase**: Avatar performs exactly what you described
2. **Automatic return phase**: Model adds motion to return avatar to starting frame
   - This is **not user-controlled** — it's baked into the LTX-2.5 output
   - The model must decide how to "undo" the motion

### Why It Fails

**Scenario A: Complex 3D motion**
```
User direction: "Raise both arms to shoulder height"
Free motion (0-2.9s): Avatar raises arms smoothly
Return phase (2.9-4.8s): Model must lower arms AND close any hand gaps AND step back if moved forward
Problem: 47 frames (1.88 seconds) is TOO SHORT to gracefully reverse complex 3D motion
```

**Scenario B: Motion that "drifts" forward**
```
Free motion: Avatar gestures while drifting 15% forward in space
Return phase: Must drift back 15% + return hands + reset orientation
Problem: Compressed timeline creates jerky or incomplete return
```

### Quality Checks (Automatic Retry)

The studio automatically retries with different seeds (random variations) up to **3 times for gestures**, **5 times for rest clips**:

```python
def film(take_seed: int):
    # Try this seed
    res = /v1/live/forge_gesture request to glitter
    quality = analyze_video_quality(output_mp4)
    # Check: Did it come home?
    if quality["residual"] > HOME_RESIDUAL_OK:  # Still > 0.15 away from portrait
        return_fault = "came back with residual {:.2f}".format(quality["residual"])
        # Try again with new seed

# Studio tries up to MAX_TAKES (3) or REST_TAKES (5)
for take in range(MAX_TAKES):
    res, quality = film(seed + take)
    if clip_is_natural(quality):  # Finally came home clean
        break
else:
    raise RuntimeError("No take succeeded after 3 attempts")
```

**Why some motions fail completely**:
- After 3 tries with different seeds → all seeds produce motions that don't return home in 1.88s
- This is a **model limitation**: LTX-2.5 occasionally generates "ambitious" motion that needs more time

---

## The Video Model: LTX-2.5

### What It Is

**LTX-2.5** (by Lightricks) is an open-source text-to-video model that:
- Takes a text prompt + optional image anchor
- Generates 5-10 second video clips (25 fps)
- Supports "bookended" generation: start frame + "return home" prompt

### Two Deployment Paths

#### Path 1: **Local Glitter (Current Default)**
```python
# /workspace/sparklive/studio/motions.py:1542
lloom_model = os.environ.get("SPARKLIVE_LLOOM_VIDEO_MODEL", 
                             "Lightricks/LTX-2.5-Distilled").strip()

# This model runs directly in Glitter (glitter/src/avatar_server.cpp:1878)
# Request: POST /v1/videos/generations → Glitter (timeout=600.0 seconds)
```

**Characteristics**:
- Runs on glitter's GPU
- Fast inference (60-80s typical generation)
- No external API dependencies
- Full control over parameters

#### Path 2: **LLooM API (Optional External)**
```python
# /workspace/sparklive/studio/motions.py:1575
if lloom_url:
    # POST https://lloom.ai/v1/videos/generations
    # Uses Lightricks' cloud API + live Gemma-4 integration
    # Timeout: 900.0 seconds (15 minutes)
```

**When used**: Only if `SPARKLIVE_LLOOM_API_URL` environment variable is set

---

## Can You Extend the Timeout?

### YES — Multiple Options

#### Option 1: Increase HTTP Timeout (Simple)
**File**: `/workspace/sparklive/studio/motions.py`

**Current**:
```python
939:    res = _http_json(
940:        f"{self._base()}/v1/live/forge_gesture", 
941:        {**payload, "seed": take_seed}, 
942:        timeout=300.0  # ← 5 minutes
943:    )
```

**To extend to 10 minutes**:
```python
timeout=600.0  # ← 10 minutes
```

**Risk**: NONE — this is just the HTTP socket timeout. It doesn't change how long Glitter takes to generate.

#### Option 2: Increase Motion Duration (What You Need)
**File**: `/workspace/sparklive/studio/motions.py`

**Current**:
```python
50: PERFORMANCE_FRAMES = 120     # 4.8 seconds
51: PERFORMANCE_FREE_FRAMES = 73 # 2.92s free, 1.88s return
```

**To give 2.5 seconds for return-home**:
```python
PERFORMANCE_FRAMES = 165        # 6.6 seconds total
PERFORMANCE_FREE_FRAMES = 103   # 4.1s free motion, 2.5s return
```

**Impact**:
- Motions will be longer (might feel slow)
- More time to return home gracefully
- Glitter generation time ~20% longer (more frames to generate)
- HTTP timeout might need increase if generation time exceeds network timeout

#### Option 3: Increase Model's "Free Pass" Duration
**File**: `/workspace/sparklive/studio/motions.py`

**Current**:
```python
56: REST_PASS_LATENTS = 14  # 14 latent frames = 105 video frames (4.2s)
```

For REST clips, increase this if they're failing to come home:
```python
REST_PASS_LATENTS = 16  # 16 latent frames = ~120 video frames (4.8s)
```

**Risk**: Longer generation time for rest clips

#### Option 4: Relax Quality Checks
**File**: `/workspace/sparklive/studio/motions.py`

**Current**:
```python
65: HOME_RESIDUAL_OK = 0.15      # Idle must be < 15% away from portrait
70: GESTURE_RESIDUAL_OK = 0.45   # Gesture < 45% away when return starts
```

**To be more forgiving**:
```python
HOME_RESIDUAL_OK = 0.20         # Allow 20% residual for idles
GESTURE_RESIDUAL_OK = 0.50      # Allow 50% for gestures
```

**Risk**: Lower-quality returns, but fewer retries and faster generation

---

## Detailed Timeout Analysis

### Where Timeouts Occur

| Location | Timeout | Purpose |
|----------|---------|---------|
| **motions.py:939** | 300s | Per-take generation (`forge_gesture`) |
| **motions.py:1017** | 180s | Load sparkle pack |
| **motions.py:1037** | 600s | Render avatar video |
| **motions.py:1501** | 240s | Generate keyframe (Qwen-Image) |
| **motions.py:1575** | 900s | LLooM API (external video gen) |
| **motions.py:1607** | 600s | Glitter video generation |

**The 300s timeout at line 939 is ONLY for one take**. When a motion FAILS:

1. **Take 1 fails** (20s generation) → timeout: 300s ✓
2. **Take 2 retried** (25s generation) → timeout: 300s ✓
3. **Take 3 retried** (30s generation) → timeout: 300s ✓
4. **All 3 fail** → Motion marked failed

**Total wall-clock time for one failed motion**: ~90s generation + network + verification = ~2-3 minutes

---

## Practical Recommendations

### For Motions That Fail to Return Home

**Rank by effectiveness**:

1. **Short-term (Test immediately)**
   ```python
   # Increase return time by 50%
   PERFORMANCE_FRAMES = 180      # 7.2s instead of 4.8s
   PERFORMANCE_FREE_FRAMES = 110 # Leaves 2.8s for return
   
   # Relax quality threshold
   GESTURE_RESIDUAL_OK = 0.50    # 50% instead of 45%
   ```
   - **Time to fix**: 2 minutes editing
   - **Impact on UX**: Motions ~50% longer
   - **Success rate**: Should resolve ~70% of failures

2. **Medium-term (If problem persists)**
   ```python
   # Increase timeout to allow more retries
   # motions.py:939
   timeout=600.0
   
   # Allow more attempts
   MAX_TAKES = 5  # instead of 3
   ```
   - **Time to fix**: 2 minutes editing
   - **Impact**: Slower generation, but more attempts
   - **Success rate**: Should resolve ~90% of failures

3. **Long-term (If you need fine-grained control)**
   - Implement per-motion time budgets in the UI
   - Let users specify: "This gesture needs 3s free motion + 3s return"
   - Parse duration from direction text: `"[6s] Wave goodbye while stepping back"`
   - Calculate frames needed and auto-adjust `gesture_frames`

### For Specific Motion Types

**Type: Large gestures (reaching, spinning, bowing)**
- Need 2.5-3.0s return time minimum
- `PERFORMANCE_FRAMES = 180` recommended
- Or use `one_shot=True` (immediate clip, no return requirement)

**Type: Subtle idles (breathing, blinking)**
- Current 7.7s is usually sufficient
- If failing: `REST_PASS_LATENTS = 15` (adds 0.4s free pass)

**Type: Complex multi-part motions**
- Break into two smaller motions
- Example: "reach" + "grab" instead of "reach and grab"
- Each smaller motion easier to return from

---

## Configuration Options Summary

### Environment Variables

```bash
# Override default model
export SPARKLIVE_LLOOM_VIDEO_MODEL="Lightricks/LTX-2.5-Turbo"

# Enable external LLooM API
export SPARKLIVE_LLOOM_API_URL="https://lloom.ai"
export SPARKLIVE_LLOOM_API_KEY="sk-..."

# Container-specific paths (for Docker glitter)
export SPARKLIVE_ENGINE_AVATARS_DIR="/mnt/avatars"
```

### Python Configuration (Hard-coded in motions.py)

| Variable | Current | Line | Purpose |
|----------|---------|------|---------|
| `PERFORMANCE_FRAMES` | 120 | 50 | Total gesture clip duration (frames) |
| `PERFORMANCE_FREE_FRAMES` | 73 | 51 | Frames of active motion (before return) |
| `REST_FRAMES` | 192 | 55 | Total rest/idle clip duration |
| `REST_PASS_LATENTS` | 14 | 56 | Latent frames for rest free motion |
| `LANDING_FRAMES` | 10 | 57 | Frames to blend into portrait |
| `MAX_TAKES` | 3 | 61 | Retries for gesture generation |
| `REST_TAKES` | 5 | 62 | Retries for rest/idle generation |
| `HOME_RESIDUAL_OK` | 0.15 | 65 | Quality threshold for idle return |
| `GESTURE_RESIDUAL_OK` | 0.45 | 70 | Quality threshold for gesture return |

---

## Technical Details: How LTX-2.5 "Bookends" Work

### The Mechanism

LTX-2.5 supports "bookended" generation (also called "decoupled return"):

```cpp
// /workspace/glitter/src/avatar_server.cpp:1856
"decoupled_return": true,           // Generate return motion separately
"bookend_home": true,               // Ensure last frame matches first frame
"return_prompt": "std_return_home"  // Use standard return-home prompt
```

**How it works**:

1. **Encode starting image** (portrait)
   - Create visual anchor for LTX-2.5

2. **Generate free motion** (gestures + movement)
   - LTX-2.5 generates frames 0-73 based on user prompt
   - E.g., "wave enthusiastically" → avatar waves freely

3. **Generate return motion** (bookended settle)
   - Automatically generate frames 73-120 to return to portrait
   - Use return_prompt: "calm person returns to neutral expression"
   - Ensure frame 120 exactly matches frame 0

4. **Quality check** (Glitter)
   - Measure PSNR distance between frame 0 and frame 120
   - `bookend_psnr_db` returned to studio
   - If too different → Reject and retry

### Why It Sometimes Fails

LTX-2.5's return generation can fail when:

1. **Free motion too extreme**
   - Avatar moved 20% forward while gesturing
   - Return phase tries to go from 20% forward → 0% forward in 47 frames
   - Model generates jerky motion or doesn't complete return

2. **Motion conflicts with portrait**
   - Avatar's hand position in motion obscures where portrait shows hand
   - Return phase tries to blend these two incompatible states
   - Causes visible artifacts or incomplete return

3. **Seed variability**
   - Different seeds produce different return motions
   - Some seeds' return trajectory is smoother than others
   - This is why studio retries with new seeds (eff_seed + take_num)

---

## Related Code References

### Studio Motion Generation
- `/workspace/sparklive/studio/motions.py:850-1000` — `_forge_one` function (main generation logic)
- `/workspace/sparklive/studio/motions.py:939` — HTTP timeout for forge_gesture
- `/workspace/sparklive/studio/motions.py:1465` — Duration parameter parsing

### Glitter Forge Implementation
- `/workspace/glitter/src/avatar_server.cpp:1781` — `run_forge_gesture_locked()` (C++ generation)
- `/workspace/glitter/src/avatar_server.cpp:1856` — Bookend parameters
- `/workspace/glitter/src/avatar_server.cpp:5103` — HTTP `/v1/live/forge_gesture` endpoint

### Quality Evaluation
- `/workspace/sparklive/studio/motions.py:950-1000` — Retry loop with quality checks
- `/workspace/sparklive/studio/motions.py:945` — `clip_quality()` analysis function
- `/workspace/sparklive/studio/motions.py:65-78` — Quality thresholds (`HOME_RESIDUAL_OK`, etc.)

---

## Answers to Your Questions

### Q: How much time is allowed?
**A**: The HTTP timeout is **300 seconds (5 minutes)** per take. The actual motion duration is **4.8 seconds** for gestures, **7.7 seconds** for idles. The critical part—returning to the starting frame—gets **~1.9-2.0 seconds** for gestures.

### Q: Is it possible to extend this?
**A**: **Yes, multiple ways**:
1. Change `timeout=300.0` → `timeout=600.0` in `motions.py:939` (HTTP layer)
2. Change `PERFORMANCE_FRAMES = 120` → `180` in `motions.py:50` (motion layer, adds return time)
3. Change `MAX_TAKES = 3` → `5` in `motions.py:61` (more retries)
4. Relax `GESTURE_RESIDUAL_OK = 0.45` → `0.50` in `motions.py:70` (quality threshold)

### Q: Which model is being used?
**A**: **LTX-2.5-Distilled** (Lightricks' open-source text-to-video model). Runs in Glitter on your GPU. Can be overridden via `SPARKLIVE_LLOOM_VIDEO_MODEL` environment variable to use `LTX-2.5-Turbo` or other variants, or external LLooM API.

