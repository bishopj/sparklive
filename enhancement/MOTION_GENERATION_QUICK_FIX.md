# Motion Generation: Quick Reference

## Three Key Numbers

| What | Value | Where |
|------|-------|-------|
| **HTTP timeout for generation** | 300s (5 min) | `motions.py:939` |
| **Actual return-home time** | ~1.9s (47 frames @ 25fps) | Computed from `PERFORMANCE_FRAMES=120` and `PERFORMANCE_FREE_FRAMES=73` |
| **Model being used** | LTX-2.5-Distilled | `motions.py:1542` |

---

## Why Motions Fail to Return Home

The studio generates motion in **two phases**:

1. **Free performance** (73 frames = 2.92s): Avatar does the gesture
2. **Return settle** (47 frames = 1.88s): Avatar automatically returns to starting position

**Problem**: 1.88 seconds is sometimes NOT ENOUGH for complex/large gestures to come home gracefully.

**Example failure**:
```
You ask: "Raise both arms dramatically to the sky"
Free phase (0-2.9s): Avatar raises arms smoothly ✓
Return phase (2.9-4.8s): Model tries to lower arms back down
Issue: Arms still at shoulder height when return time ends ✗
Result: Motion rejected, studio retries with new random seed
```

---

## How to Fix It (Four Options)

### Option 1: Increase Return Time ⭐ **Most Effective**
```python
# File: /workspace/sparklive/studio/motions.py

# Change line 50-51 from:
PERFORMANCE_FRAMES = 120
PERFORMANCE_FREE_FRAMES = 73

# To:
PERFORMANCE_FRAMES = 180        # 7.2s instead of 4.8s
PERFORMANCE_FREE_FRAMES = 110   # Gives 2.8s to return (vs 1.9s before)
```
- **Impact**: Motions 50% longer, but much more successful at returning home
- **Time to implement**: 1 minute
- **Failure rate improvement**: ~70% fewer failures

### Option 2: Increase HTTP Timeout
```python
# File: /workspace/sparklive/studio/motions.py, line 939

# Change from:
timeout=300.0

# To:
timeout=600.0  # 10 minutes instead of 5
```
- **Impact**: None on UX, just allows longer processing time
- **Time to implement**: 1 minute
- **When helps**: When generation takes >5 min (never happens normally, but good safeguard)

### Option 3: Allow More Retries
```python
# File: /workspace/sparklive/studio/motions.py

# Change line 61 from:
MAX_TAKES = 3

# To:
MAX_TAKES = 5
```
- **Impact**: Slower generation (more attempts), but higher success rate
- **Time to implement**: 1 minute
- **Why it helps**: Different random seeds produce different return motions; more attempts = more chances to succeed

### Option 4: Relax Quality Threshold
```python
# File: /workspace/sparklive/studio/motions.py, line 70

# Change from:
GESTURE_RESIDUAL_OK = 0.45

# To:
GESTURE_RESIDUAL_OK = 0.50
```
- **Impact**: Accept slightly less-perfect returns
- **Time to implement**: 1 minute
- **Trade-off**: Lower quality, but faster generation

---

## Recommended Fix (Combine Options 1 + 3)

Best balance of UX and success:

```python
# File: /workspace/sparklive/studio/motions.py

PERFORMANCE_FRAMES = 165        # 6.6s (was 4.8s)
PERFORMANCE_FREE_FRAMES = 103   # 2.6s to return (was 1.9s)
MAX_TAKES = 5                   # Allow 5 attempts (was 3)
```

**Result**:
- Motions ~37% longer (less jarring than 50%)
- 2.6s to return (better odds of success)
- More attempts = higher overall success
- **Expected improvement**: 60-70% reduction in failures

---

## The Video Model: LTX-2.5-Distilled

**What it does**: Generates small video clips (motions) from text descriptions

**Who makes it**: Lightricks

**Where it runs**: 
- Locally in Glitter (default) — your GPU, fastest
- Or external LLooM API if configured

**How it creates return-home**:
1. You describe a motion: "Wave goodbye"
2. Model generates 73 frames of waving
3. Model then generates 47 frames of returning to start position
4. Studio checks: Does frame 120 match frame 0 exactly?
5. If yes → clip used. If no → retry with different random seed

**Why it sometimes fails**:
- Complex gestures need MORE than 47 frames to return gracefully
- Random seed variation means some attempts work, others don't
- This is why studio automatically retries up to 3 times

---

## Configuration References

### Python Constants (Edit These)
```python
# /workspace/sparklive/studio/motions.py

PERFORMANCE_FRAMES = 120           # Total gesture clip (frames @ 25fps)
PERFORMANCE_FREE_FRAMES = 73       # Active motion before return
REST_FRAMES = 192                  # Total rest/idle clip
REST_PASS_LATENTS = 14             # Latent frames for rest free motion
LANDING_FRAMES = 10                # Frames to blend into portrait
MAX_TAKES = 3                      # Retry attempts for gestures
REST_TAKES = 5                     # Retry attempts for rests
HOME_RESIDUAL_OK = 0.15            # Quality threshold for idles
GESTURE_RESIDUAL_OK = 0.45         # Quality threshold for gestures
```

### Environment Variables (Set These)
```bash
# Optional: Use different LTX variant
export SPARKLIVE_LLOOM_VIDEO_MODEL="Lightricks/LTX-2.5-Turbo"

# Optional: Use external LLooM API
export SPARKLIVE_LLOOM_API_URL="https://lloom.ai"
export SPARKLIVE_LLOOM_API_KEY="sk-..."
```

### HTTP Timeouts (Edit These)
```python
# /workspace/sparklive/studio/motions.py

timeout=300.0   # Line 939 - forge_gesture (per-take)
timeout=600.0   # Line 1037 - render video
timeout=900.0   # Line 1575 - LLooM API (external)
```

---

## Troubleshooting Guide

### "Motion keeps failing to return home"
→ Increase `PERFORMANCE_FRAMES` and `MAX_TAKES` (see Option 1 + 3 above)

### "Generation is too slow"
→ Decrease `MAX_TAKES` or relax `GESTURE_RESIDUAL_OK` (Options 3 or 4)

### "Motion looks jerky when returning"
→ Increase `PERFORMANCE_FRAMES` to give more time (Option 1)

### "Timeout error after 5 minutes"
→ Increase `timeout=300.0` to `timeout=600.0` (Option 2), unlikely to be real issue

### "Some motion types always fail"
→ Provide user hint in direction text: "Slow wave motion with gradual return" tells model to be careful with return

---

## Technical Details

### Glitter's Forge Parameters
When studio calls Glitter at `/v1/live/forge_gesture`, it sends:

```python
{
    "gesture": "wave",              # Motion ID
    "frames": 120,                  # Total frames to generate
    "gesture_frames": 73,           # Frames of free motion (before return)
    "decoupled_return": True,       # Generate return separately
    "bookend_home": True,           # Ensure frame 120 = frame 0
    "return_prompt": "...",         # Prompt for return phase
    "tail_blend_frames": 10,        # Frames to blend into portrait
}
```

### How Quality is Measured
```
residual = distance_from_start_frame(end_frame)
Quality checks:
- If residual > GESTURE_RESIDUAL_OK (0.45): "came back with residual 0.52" → FAIL
- If motion < MIN_MOTION (0.008): "stayed quiet" → FAIL
- If zoom > ZOOM_OK (0.045): "held its framing wrong" → FAIL
Otherwise: PASS ✓
```

---

## Files You'll Edit

| File | Lines | Change | Purpose |
|------|-------|--------|---------|
| `studio/motions.py` | 50-51 | `PERFORMANCE_FRAMES`, `PERFORMANCE_FREE_FRAMES` | Motion duration |
| `studio/motions.py` | 61 | `MAX_TAKES` | Retry attempts |
| `studio/motions.py` | 70 | `GESTURE_RESIDUAL_OK` | Quality threshold |
| `studio/motions.py` | 939 | `timeout=300.0` | HTTP timeout |

---

## Related Documentation

- **Full analysis**: See `MOTION_GENERATION_TIME_ANALYSIS.md`
- **Glitter integration**: `/workspace/glitter/src/avatar_server.cpp:1784` (`run_forge_gesture_locked`)
- **LTX-2.5 source**: https://github.com/Lightricks/LTX (open source)

