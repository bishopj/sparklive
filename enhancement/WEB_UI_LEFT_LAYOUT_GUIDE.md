# Web UI Layout Change: Move Call Controls to Left Side

**Objective**: Move the input box (`#say`) and button bar (`#dock`) from center-bottom to left-bottom of the screen.

**File**: `/workspace/sparklive/web/index.html`  
**Changes Required**: CSS only (no HTML changes needed)

---

## Essential CSS Changes

### 1. Move #say Input (Line ~243)

**Before**:
```css
#say { position: absolute; left: 50%; bottom: calc(4.5vh + 88px); 
       transform: translateX(-50%); width: min(520px, 88vw); ... }
```

**After**:
```css
#say { position: absolute; left: 32px; bottom: calc(4.5vh + 88px);
       width: min(380px, 70vw); ... }
       /* Removed: transform: translateX(-50%);  */
       /* Updated: width from 520px/88vw to 380px/70vw */
```

---

### 2. Move #dock Button Bar (Line ~240)

**Before**:
```css
#dock { position: absolute; left: 50%; bottom: 4.5vh;
        transform: translateX(-50%); display: flex; gap: 12px; ... }
```

**After**:
```css
#dock { position: absolute; left: 32px; bottom: 4.5vh;
        display: flex; gap: 12px; ... }
        /* Removed: transform: translateX(-50%);  */
```

---

### 3. Update Drawer State (Line ~251)

**Before**:
```css
body.drawer #dock, body.drawer #say { left: 37vw; }
```

**After**:
```css
body.drawer #dock, body.drawer #say { left: 24px; }
```

---

### 4. Fix Media Query (Line ~313)

**Before**:
```css
@media (max-width: 860px) {
  body[data-scene=voice] #caption, body[data-scene=call].drawer #caption, 
  body.drawer #dock, body.drawer #say { left: 50%; }
}
```

**After**:
```css
@media (max-width: 860px) {
  body[data-scene=voice] #caption { left: 50%; }
  body.drawer #dock, body.drawer #say { left: 24px; }
}
```

---

## Recommended Optional Changes

### Avatar Position Adjustment (Line ~57)

If avatar should shift left to avoid overlap:

**Add or modify**:
```css
body[data-scene=call] { --fx: -8vw; }
body[data-scene=call].drawer { --fx: -13vw; }
```

This shifts the avatar left by 8vw when in call scene, and further left (13vw) when drawer is open.

---

## Design Decisions to Make

| Setting | Value | Notes |
|---------|-------|-------|
| Left offset | 32px | Matches header padding. Could use 24px for compact mobile |
| Input width | 380px / 70vw | Narrower than current 520px/88vw to fit left side |
| Drawer interaction | No change | Drawer stays on right, no overlap |
| Caption text | Keep centered | Recommendation: left 50% centered, works best for readability |
| Avatar shift | -8vw | Optional: shift avatar left to give inputs breathing room |

---

## Visual Layout

```
DESKTOP VIEW (1920px):
┌───────────────────────────────────────────────────────────────────────┐
│                           HEADER                                      │
├─────────────────────────────────────────────────────────────────────┤
│                                                                        │
│  Input box                   Avatar (centered/left)      [Drawer]    │
│  Buttons                                                              │
│  (Mic, Cam, etc)                                                      │
│                                                                        │
│                                              [PIP cam]                │
└────────────────────────────────────────────────────────────────────┘

MOBILE VIEW (375px):
┌─────────────────────────────────┐
│          HEADER                 │
├─────────────────────────────────┤
│                                  │
│ [Input]       [Avatar]           │
│ [Buttons]                        │
│                                  │
│                                  │
│                                  │
└─────────────────────────────────┘
```

---

## Testing Checklist

After changes:

**Desktop (1920px)**
- [ ] Input box and button bar aligned to left edge (32px margin)
- [ ] All buttons clickable and hover states work
- [ ] Drawer opens from right without overlapping controls
- [ ] Avatar positioned well (centered or shifted left)
- [ ] No horizontal scroll

**Tablet (768px)**
- [ ] Controls still visible and usable
- [ ] Input box width doesn't overflow
- [ ] Buttons have sufficient spacing for touch

**Mobile (375px)**
- [ ] Controls stack appropriately
- [ ] No horizontal scroll
- [ ] Touch targets remain >= 44px minimum

**Animations**
- [ ] Drawer slide-in smooth
- [ ] Scene transitions work
- [ ] Input fade in/out when typing
- [ ] Drawer state changes don't jitter

---

## Implementation Order

1. **Change #say positioning** (left: 50% → 32px, remove transform)
2. **Change #dock positioning** (left: 50% → 32px, remove transform)  
3. **Update drawer state** (left: 37vw → 24px)
4. **Fix media query** (preserve left positioning on mobile)
5. **Adjust input width** (520px → 380px for better fit)
6. **Optional: Shift avatar left** (add --fx: -8vw to call scene)
7. **Test on multiple breakpoints**

---

## Fallback / Revert

If you need to revert:
- Original centered position: `left: 50%; transform: translateX(-50%);`
- Original drawer state: `body.drawer #dock, body.drawer #say { left: 37vw; }`

---

## Notes

- **No HTML changes needed**: This is a pure CSS layout change
- **Transition handling**: The existing `transition: left .9s var(--ease)` already handles smooth animation
- **Drawer compatibility**: Right-side drawer won't interfere with left-positioned controls
- **Caption**: Recommendation is to keep centered for readability
- **Self-camera (PIP)**: Remains on bottom-right, no changes needed
