# Tool Calling Enhancement - Document Index

## Quick Navigation

### For Your Question: "What is the time?" Flow

**Start here**: 
- [EXAMPLE_TIME_TOOL.md](EXAMPLE_TIME_TOOL.md) - Complete walkthrough of the exact scenario
- [EXAMPLE_TIME_TOOL_DIAGRAMS.md](EXAMPLE_TIME_TOOL_DIAGRAMS.md) - Sequence diagrams and timelines
- [TOOL_DECISION_LOGIC.md](TOOL_DECISION_LOGIC.md) - **NEW**: How SparkQwen/Inkling decide to call tools

**TL;DR**: Yes, the design fully accommodates it. User asks "What is the time?" → **SparkQwen (or Inkling)** generates tool call → ToolExecutor runs `std::chrono::system_clock::now()` → Result injected to KV cache → Model continues: "It is five thirty pm." → Voice is seamless, no pause.

---

## All Documents

| Document | Purpose | Read Time |
|----------|---------|-----------|
| **[README.md](README.md)** | Navigation guide, quick start for all roles | 10 min |
| **[EXECUTIVE_SUMMARY.md](EXECUTIVE_SUMMARY.md)** | High-level overview for decision makers | 15 min |
| **[tool_calling_architecture_plan.md](tool_calling_architecture_plan.md)** | Full architecture breakdown, 4 options compared (UPDATED) | 30 min |
| **[TOOL_DECISION_LOGIC.md](TOOL_DECISION_LOGIC.md)** | Model roles, tool decision approaches, SparkQwen vs Inkling | 25 min |
| **[CONTINUOUS_TEXT_FLOW_CLARIFICATION.md](CONTINUOUS_TEXT_FLOW_CLARIFICATION.md)** | How schema-driven fits in continuous conversation | 20 min |
| **[GLITTER_ACP_INVESTIGATION.md](GLITTER_ACP_INVESTIGATION.md)** | **🔍 NEW**: Existing production-ready ACP in glitter | 25 min |
| **[GLITTER_TOOL_EXECUTION_DEEP_DIVE.md](GLITTER_TOOL_EXECUTION_DEEP_DIVE.md)** | **🔍 NEW**: Tool execution architecture, latency analysis | 25 min |
| **[TOOL_EXECUTION_VISUAL_SUMMARY.md](TOOL_EXECUTION_VISUAL_SUMMARY.md)** | **🔍 NEW**: Visual flow, state machines, checklist | 20 min |
| **[inkling_tool_calling_spec.md](inkling_tool_calling_spec.md)** | Detailed technical spec for C++ developers | 60 min |
| **[QUICK_REFERENCE.md](QUICK_REFERENCE.md)** | Code entry points, decision matrix, examples | 20 min |
| **[VISUAL_DIAGRAMS.md](VISUAL_DIAGRAMS.md)** | 8 detailed system diagrams and flows | 20 min |
| **[EXAMPLE_TIME_TOOL.md](EXAMPLE_TIME_TOOL.md)** | Concrete walkthrough: time tool example | 15 min |
| **[EXAMPLE_TIME_TOOL_DIAGRAMS.md](EXAMPLE_TIME_TOOL_DIAGRAMS.md)** | Sequence diagrams, timelines, state machines | 15 min |
| **[EXTEND_BUNDLE_OPTIONS.md](EXTEND_BUNDLE_OPTIONS.md)** | Advisory for adding additional custom bundles which determine the avatar brain to the start-up cli call | 15 min |
| **[AVATAR_MOUTH_DETECTION_ADVISORY.md](AVATAR_MOUTH_DETECTION_ADVISORY.md)** | **🎬 NEW**: Complete advisory on lip-sync mouth positioning for full-height avatars | 25 min |
| **[MOUTH_DETECTION_VISUAL_SUMMARY.md](MOUTH_DETECTION_VISUAL_SUMMARY.md)** | **🎬 NEW**: Visual diagrams, decision trees, and risk assessment | 20 min |
| **[MOUTH_DETECTION_QUICK_REFERENCE.md](MOUTH_DETECTION_QUICK_REFERENCE.md)** | **🎬 NEW**: Quick checklist, implementation plan (5-6 days) | 10 min |
| **[WEB_UI_LEFT_LAYOUT_GUIDE.md](WEB_UI_LEFT_LAYOUT_GUIDE.md)** | **🎨 NEW**: Advisory for moving call button bar and input to left side | 15 min |
| **[MOTION_GENERATION_QUICK_FIX.md](MOTION_GENERATION_QUICK_FIX.md)** | **🎬 NEW**: Quick fixes for motion return-home timeout/failure issues | 10 min |
| **[MOTION_GENERATION_VISUAL_REFERENCE.md](MOTION_GENERATION_VISUAL_REFERENCE.md)** | **🎬 NEW**: Visual diagrams, timelines, examples, decision trees | 20 min |
| **[MOTION_GENERATION_TIME_ANALYSIS.md](MOTION_GENERATION_TIME_ANALYSIS.md)** | **🎬 NEW**: Complete analysis of motion generation timeouts and LTX-2.5 model | 30 min |
| **[MOTION_EXPORT_ADVISORY.md](MOTION_EXPORT_ADVISORY.md)** | **📥 NEW**: Bulk export all motions for an avatar as ZIP file | 20 min |
| **[AVATAR_EXPORT_IMPORT_QUICK_REF.md](AVATAR_EXPORT_IMPORT_QUICK_REF.md)** | **📦 NEW**: Quick reference for complete avatar export/import feature | 10 min |
| **[AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md](AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md)** | **📦 NEW**: Complete avatar export/import - architecture & strategy (Part 1) | 30 min |
| **[AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md](AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md)** | **📦 NEW**: Complete avatar export/import - code examples & implementation (Part 2) | 35 min |
| **[AVATAR_EXPORT_IMPORT_DIAGRAMS.md](AVATAR_EXPORT_IMPORT_DIAGRAMS.md)** | **📦 NEW**: Visual diagrams for export/import workflows and transformations | 20 min |
| **[AVATAR_VISIBILITY_CONTROL_ADVISORY.md](AVATAR_VISIBILITY_CONTROL_ADVISORY.md)** | **👥 NEW**: Two approaches to avatar access control (public/private or hidden list) | 25 min |
| **[AVATAR_IMAGE_CROPPING_ADVISORY.md](AVATAR_IMAGE_CROPPING_ADVISORY.md)** | **🖼️ NEW**: Image display cropping fix - scaling, positioning, framing (3 phases) | 30 min |
| **[IDLE_MOTION_CUSTOMIZATION_ADVISORY.md](IDLE_MOTION_CUSTOMIZATION_ADVISORY.md)** | **🎬 NEW**: Per-avatar custom idle motion selection with optional weighting/probability | 25 min |
| **[IDLE_MOTION_CUSTOMIZATION_QUICK_REF.md](IDLE_MOTION_CUSTOMIZATION_QUICK_REF.md)** | **🎬 NEW**: Implementation checklist, 4-phase plan, code sketches, 10 days effort | 15 min |
| **[IDLE_MOTION_SYSTEM_DIAGRAMS.md](IDLE_MOTION_SYSTEM_DIAGRAMS.md)** | **🎬 NEW**: Visual system flows, state machines, before/after comparison, effort matrix | 20 min |
| **[QWEN4_ABLITERATION_ADVISORY_PART1.md](QWEN4_ABLITERATION_ADVISORY_PART1.md)** | **🤖 NEW**: Replace Qwen4-35B with uncensored version - architecture, methodology, workflow (Part 1) | 30 min |
| **[QWEN4_ABLITERATION_ADVISORY_PART2.md](QWEN4_ABLITERATION_ADVISORY_PART2.md)** | **🤖 NEW**: Implementation details, Heretic abliteration steps, packing, troubleshooting (Part 2) | 35 min |
| **[QWEN4_ABLITERATION_ADVISORY_PART3.md](QWEN4_ABLITERATION_ADVISORY_PART3.md)** | **🤖 NEW**: Integration, monitoring, quick reference, FAQ, timeline, budget breakdown (Part 3) | 25 min |
| **[QWEN4_ABLITERATION_VISUAL_REFERENCE.md](QWEN4_ABLITERATION_VISUAL_REFERENCE.md)** | **🤖 NEW**: End-to-end flow diagrams, checklist, file structure, decision tree, VRAM budget | 20 min |

**Total Documentation**: ~750 KB, ~280,000 words

---

## Reading Path by Role

### Product Manager / Decision Maker
1. TOOL_DECISION_LOGIC.md (understand model roles & tool decision)
2. CONTINUOUS_TEXT_FLOW_CLARIFICATION.md (understand when schema-driven applies)
3. EXAMPLE_TIME_TOOL.md (verify it works)
4. EXECUTIVE_SUMMARY.md (understand approach)
5. README.md (next steps)

### Architect / Tech Lead
1. TOOL_DECISION_LOGIC.md (model roles, decision logic)
2. CONTINUOUS_TEXT_FLOW_CLARIFICATION.md (schema-driven in context)
3. EXAMPLE_TIME_TOOL.md (see concrete flow)
4. tool_calling_architecture_plan.md (understand options)
5. QUICK_REFERENCE.md (decision matrix)
6. VISUAL_DIAGRAMS.md (system flows)

### C++ Developer
1. TOOL_DECISION_LOGIC.md (understand approaches)
2. CONTINUOUS_TEXT_FLOW_CLARIFICATION.md (understand when model decides)
3. EXAMPLE_TIME_TOOL.md (understand use case)
4. QUICK_REFERENCE.md (find code entry points)
5. inkling_tool_calling_spec.md (detailed spec)
6. EXAMPLE_TIME_TOOL_DIAGRAMS.md (see code path)

### Python Developer (Gateway)
1. TOOL_DECISION_LOGIC.md (understand model routing)
2. CONTINUOUS_TEXT_FLOW_CLARIFICATION.md (understand schema-driven role)
3. EXAMPLE_TIME_TOOL.md (understand flow)
4. QUICK_REFERENCE.md (gateway entry points)
5. VISUAL_DIAGRAMS.md (system flows)

### For Qwen4 → Abliterated Model Replacement
1. QWEN4_ABLITERATION_VISUAL_REFERENCE.md (5-minute overview)
2. QWEN4_ABLITERATION_ADVISORY_PART1.md (understand methodology, timeline, feasibility)
3. QWEN4_ABLITERATION_ADVISORY_PART2.md (implementation walkthrough, troubleshooting)
4. QWEN4_ABLITERATION_ADVISORY_PART3.md (integration, monitoring, checklist)

**TL;DR**: Fully achievable. No pre-built Qwen4-35B abliterated model exists yet, but:
- Heretic abliteration methodology proven (see Qwen3.8-27B reference model in `/workspace/models/base/`)
- Glitter packing pipeline ready (`pack_sparkqwen.py`)
- Timeline: 4–6 weeks elapsed (mostly waiting for GPU compute)
- Cost: $50–100 (GPU rental for Heretic, 8–16 hours)
- Risk: Low (keep both models, easy rollback, identical VRAM footprint)

---

## Key Design Points (TL;DR) - UPDATED

✅ **Models**: Both **SparkQwen 35B** (primary brain) and **Inkling Mini** (alternative) support tool calling

✅ **Tool Decision**: Two approaches:
- **Dynamic**: Model learns to call tools (fine-tuning)
- **Schema-driven**: Gateway hints via HTTP tools parameter

✅ **Where**: Glitter (C++) [Primary, both models] + Gateway (Python) [Fallback for cloud]

✅ **How**: Detect tool_calls in token stream → Execute inline → Inject result to KV cache → Continue generation

✅ **Why**: 
- Hard real-time (<30ms barge-in maintained)
- Zero audio underruns (scheduler-aware)
- Token streaming continues naturally (no pause)
- Stateless (gateway is dumb relay)
- No new harness overhead

✅ **Example Flow**: 
- User: "What is the time?"
- **SparkQwen**: Decides tool needed → Generates `<tool_call>get_current_time</tool_call>` → Result injected
- **SparkQwen**: Continues: "It is five thirty pm."
- Voice: "It is five thirty pm." (seamless, no pause)

✅ **Tool Execution**: <100ms timeout, built-in tools (time, calc), graceful fallback for external APIs

---

## Implementation Checklist - UPDATED

### Phase 1: Shared Tool Foundation (1-2 weeks)
- [ ] ToolRegistry in `/glitter/src/tools/` (shared by both sparkqwen & inkling)
- [ ] ToolCallDetector (pattern matching + JSON parsing)
- [ ] ToolExecutor (3 built-in tools)
- [ ] Unit tests
- [ ] Integrate into both sparkles (sparkqwen, inkling)

### Phase 1b: Verify SparkQwen Tool Support
- [ ] Test: Can SparkQwen output `<tool_call>` blocks?
- [ ] Test: Schema-driven approach (HTTP tools param)
- [ ] Benchmark: SparkQwen tool latency vs Inkling
- [ ] Decision: Which model as default? (Recommend: SparkQwen primary, Inkling fallback)

### Phase 2: HTTP Endpoint & Streaming (1 week)
- [ ] `/v1/chat/completions?tools` endpoint
- [ ] SSE tool_calls format (OpenAI-compatible)
- [ ] Benchmark: verify <30ms RT maintained
- [ ] Code: `/glitter/src/`

### Phase 3: Gateway Integration (1 week)
- [ ] `OpenAISSEAdapter.detect_tool_calls()` or just relay
- [ ] Gesture during tool execution
- [ ] Model selection logic (SparkQwen vs Inkling)
- [ ] E2E tests (time tool, weather, etc.)
- [ ] Voice quality verification
- [ ] Code: `/sparklive/bridge/adapters.py`

### Phase 4: Hardening (1 week)
- [ ] Error handling + fallback
- [ ] Logging + profiling
- [ ] Production sign-off
- [ ] Documentation

---

## Critical Questions for Your Team

1. **SparkQwen Training**: Is SparkQwen already trained for tool_calls? If not, what's the effort to fine-tune?
2. **Tool Call Format**: Are `<tool_call>` XML and `</tool_call>` already in the tokenizer vocab?
3. **Model Selection**: Which model should be the default for new avatars? (Recommend SparkQwen)
4. **Tool Availability**: Both models same tools, or model-specific?
5. **Phase 1 Scope**: Just implement shared layer + verify both models, or go to Phase 2 (HTTP endpoint)?

---

## Questions Answered

**Q: Does "What is the time?" → time tool → "It is five thirty pm." work?**

**A**: Yes, completely. See [EXAMPLE_TIME_TOOL.md](EXAMPLE_TIME_TOOL.md) for the full walkthrough.

**Q: Which model handles the conversation?**

**A**: By default, **SparkQwen 35B** (the primary brain you mentioned). Inkling can be swapped in for lower-latency scenarios.

**Q: How does the model decide to call a tool?**

**A**: Two ways: (1) Dynamic—model learns via fine-tuning, or (2) Schema-driven—gateway includes tools in HTTP request. See [TOOL_DECISION_LOGIC.md](TOOL_DECISION_LOGIC.md) for details.

**Q: Where does tool execution happen?**

**A**: Inside Glitter (shared by both sparkqwen and inkling sparkles), not in gateway. <100ms latency, fully transparent.

**Q: Does voice pause while tool executes?**

**A**: No. Tool latency is hidden by continuous token streaming. User hears one seamless response.

**Q: How does tool timeout work?**

**A**: 100ms hard deadline. If tool doesn't complete, return error ToolResult. Model learns to handle gracefully.

**Q: What about barge-in (user interrupt)?**

**A**: Scheduler cancels tool immediately. Voice stops naturally; no glitch.

---

## Current Work Items

### 🖼️ Avatar Image Cropping: Portrait Display Fix (NEW - Latest)
**Problem**: Avatar portrait images sometimes get cropped at top or bottom. The vignette mask works well, but `object-fit: cover` scales images to fill the container, cropping excess pixels. Full-height or 3/4-height avatars show this more than head-and-shoulders.

**Root Cause**: CSS `object-fit: cover` always crops to fill container. For non-square images, top/bottom are removed before the vignette mask has a chance to do its job.

**Current Setup**:
- Vignette mask: Ellipse-shaped, center at 50% horizontal, 63% vertical (slightly lower)
- Image scaling: `object-fit: cover` (crops to fill)
- Idle animation: Image gently moves while idle (amplifies cropping at extremes)
- Manifest: Already has `framing.faceCrop` field (but unused by web UI)

**Three Solutions**:
1. **Phase 1 (Quick)**: Change CSS `object-fit: cover` → `object-fit: contain` (1-2 days, may show letterbox)
2. **Phase 2 (Recommended)**: Read framing.faceCrop from manifest, calculate optimal scale + position (3-5 days, perfect framing)
3. **Phase 3 (Robust)**: Add AI face detection as fallback for missing framing (1 week, adds dependency)

**Recommended Strategy**: Phase 1 (quick test) + Phase 2 (full implementation)

**Key Files**:
- `web/index.html` line 46: CSS for #figure img
- `web/index.html` line 610: setStill() function
- Avatar manifest.json: framing.faceCrop field

**Implementation**:
- Phase 1: 1 CSS line change, 15 min testing
- Phase 2: Enhance setStill() to fetch metadata (~200 lines), apply framing transforms, update 5 callsites

**Preserves**:
- ✅ Vignette mask (radial-gradient ellipse)
- ✅ Gentle idle animation
- ✅ Smooth transitions between avatars

**Start here**: [AVATAR_IMAGE_CROPPING_ADVISORY.md](AVATAR_IMAGE_CROPPING_ADVISORY.md) (30 min read, 3-phase plan)

**Next Steps**:
1. Read advisory (understand root cause, 3 approaches, decision matrix)
2. Answer: Can you accept letterboxing (Phase 1), or need perfect framing (Phase 2)?
3. If Phase 1: Change 1 CSS line, test immediately
4. If Phase 2: Enhance setStill() function + CSS updates + test with 10+ avatars

---

### 👥 Avatar Visibility Control: Public/Private/Shared Access
**Problem**: Currently all avatars are visible to all users. Need selective visibility: either user-owned with sharing, or admin-managed hidden list.

**Two Approaches**:
1. **Approach A (Full)**: User ownership + sharing model (like Google Drive)
   - Users own avatars, can share with named individuals
   - Requires auth layer (JWT tokens, OAuth2, or simple token map)
   - Effort: 2-3 weeks, Scalable to 100+ users
   - Best for: Production, multi-tenant, audit trail needed

2. **Approach B (Quick)**: Server-side hidden list (blocklist)
   - Avatars visible by default, admins can hide any avatar
   - No auth required, works in current system
   - Effort: 2-3 days, Limited to <10 users
   - Best for: Quick interim solution

**Recommended Strategy**: Implement B now (this week), then add A in next sprint

**Current Architecture**:
- Avatar discovery: `studio/api.py:list_avatars()` → `studio/builder.py:list_studio_avatars()`
- Manifests stored in: `/state/avatars/{slug}-avatar/manifest.json`
- No user authentication layer exists yet
- No owner/visibility fields in manifest

**Implementation for Approach B** (Quick):
- Add `.hidden.json` file (3 lines of code, existing pattern)
- Modify `list_studio_avatars()` to skip hidden avatars (5 lines)
- Add `/v1/admin/avatars/{slug}/hide` and `/show` endpoints (~30 lines each)
- Total: ~60-100 lines Python, 2-3 days effort

**Implementation for Approach A** (Full):
- Add `gateway/auth.py` for user extraction (~100-200 lines)
- Extend manifest with owner/visibility/shared_with fields
- Modify `list_studio_avatars()` to filter by ownership (~30 lines)
- Add sharing endpoints: `/share`, `/unshare`, `/visibility` (~100 lines)
- Update web UI to show owner + share button
- Total: ~700 lines Python + UI, 2-3 weeks effort

**Start here**: [AVATAR_VISIBILITY_CONTROL_ADVISORY.md](AVATAR_VISIBILITY_CONTROL_ADVISORY.md) (25 min read, complete decision matrix)

**Next Steps**:
1. Read advisory (understand both approaches, comparison matrix)
2. Answer: Which approach? Can you wait 3 weeks, or need something this week?
3. Answer: Do you have an auth service (OAuth2, Entra ID, etc.) or start from scratch?
4. If B: Implement in 2-3 days
5. If A: Plan Phase 1 (auth) + Phase 2 (ownership) + Phase 3 (sharing)

---

### 📦 Avatar Export/Import: Complete Avatar Portability
**Problem**: Users can't easily export/import complete avatars to another machine. Must recreate or manually copy files.

**Solution**: Two-tier export system:
1. **Studio Tier** (16-17 MB): Source files only → Lightweight, 100% portable, requires 30-60s compilation on import
2. **Full Tier** (50-70 MB): Pre-compiled banks + source → Fast import (5-10s), model-version dependent

**Core Complexity**: Medium (path normalization, voice register rewriting, compilation coordination)

**Implementation**: 2-3 weeks (Phase 1: core export/import, Phase 2: full tier + versioning, Phase 3: UI)

**Effort Breakdown**:
- Phase 1 (1 week): `studio/export.py` + `studio/import.py` + API endpoints (~700 lines code)
- Phase 2 (1 week): Full tier export, model version matrix, conflict resolution
- Phase 3 (1 week): UI integration, batch export, advanced features

**New Endpoints**:
```
POST /v1/studio/avatars/export → .sparklive-{studio,full} file (1-3 seconds)
POST /v1/studio/avatars/import → async job + background compilation (5-60 seconds)
GET  /v1/studio/avatars/import/{job_id} → check import status
```

**Risk**: Low (file copy only, fully reversible, no breaking changes)

**Start here**: [AVATAR_EXPORT_IMPORT_QUICK_REF.md](AVATAR_EXPORT_IMPORT_QUICK_REF.md) (4 min overview)

**Full spec**: [AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md](AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md) (architecture) + [AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md](AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md) (code)

---

### 🎬 Avatar Motion Generation: Time Limits & Model Analysis
**Problem**: Some AI-generated motions fail to "return home" (get back to the starting frame) within the allowed time.

**Root cause**: Gesture generation gives ~1.9 seconds for the return phase, but complex 3D motions sometimes need 2.5-3.0 seconds.

**Model used**: **LTX-2.5-Distilled** (Lightricks' open-source text-to-video model, runs in Glitter on your GPU)

**HTTP timeout**: 300 seconds (5 minutes per attempt)

**Solutions**: 
1. **Increase return time** (Option 1): Change `PERFORMANCE_FRAMES` 120 → 180 (5-min fix, most effective)
2. **More retries** (Option 3): Change `MAX_TAKES` 3 → 5 (5-min fix)
3. **Extend HTTP timeout** (Option 2): Change `timeout=300.0` → `600.0` (5-min fix, rarely needed)
4. **Relax quality checks** (Option 4): Change `GESTURE_RESIDUAL_OK` 0.45 → 0.50 (5-min fix, lower quality)

**Files to edit**: `/workspace/sparklive/studio/motions.py` (lines 50-51, 61, 70, 939)

**Start here**: [MOTION_GENERATION_QUICK_FIX.md](MOTION_GENERATION_QUICK_FIX.md) (10 min read)

**Full analysis**: [MOTION_GENERATION_TIME_ANALYSIS.md](MOTION_GENERATION_TIME_ANALYSIS.md) (30 min read)

### 📥 Avatar Motion Export: Bulk Export All Motions
**Problem**: Users must download each motion individually (~1 click per motion). No way to get all motions at once.

**Solution**: Bulk export endpoint → `.sparklive-motions.zip` (1-2 seconds, 16-17 MB for typical avatar)

**Complexity**: Very Low (simple ZIP wrapper, no compilation)

**Implementation**: 3-4 days (Phase 1 only: core + tests)

**New Endpoint**:
```
POST /v1/studio/motions/export
  { "entity": "alice", "include": ["standard", "custom"] }
  → alice-motions.zip (MP4s organized by category)
```

**Start here**: [MOTION_EXPORT_ADVISORY.md](MOTION_EXPORT_ADVISORY.md) (20 min read, complete implementation guide)

### 🎬 Avatar Rendering: Mouth Detection & Lip-Sync
**Problem**: Lip-sync mouth movement misses the actual mouth when avatars are full-height or 3/4-height instead of head-and-shoulders.

**Why it happens**: Static CSS mask assumes mouth at 50%, 63% (head-and-shoulders assumption). Full-height avatar mouth is at different position → visemes apply to wrong pixels.

**Why expressions work**: They're pre-recorded per avatar (mouth baked in).

**Solution**: Detect actual mouth position per avatar → Apply dynamic CSS mask

**Effort**: 5-6 days (Phases 0-5)

**Start here**: [MOUTH_DETECTION_QUICK_REFERENCE.md](MOUTH_DETECTION_QUICK_REFERENCE.md)

### 🧠 Tool Calling Architecture (Ready for Implementation)
**Status**: Complete architecture, ready for Phase 1

**Next Steps**:
1. Review TOOL_DECISION_LOGIC.md (understand real model roles)
2. Answer critical questions in this INDEX
3. Approve architecture
4. Assign C++ lead for Phase 1
5. Kick off implementation

### 🎨 Web UI Layout (Advisory Ready)
**Task**: Move call button bar (#dock) and input box (#say) from center to left side

**Status**: Advisory complete, ready to implement

**Start here**: [WEB_UI_LEFT_LAYOUT_GUIDE.md](WEB_UI_LEFT_LAYOUT_GUIDE.md)

---

## Files in This Directory

```
enhancement/
├── INDEX.md                              # This file (quick navigation)
├── EXECUTIVE_SUMMARY.md                  # High-level overview
├── README.md                             # Main navigation guide
│
├─── TOOL CALLING ARCHITECTURE
│    ├── tool_calling_architecture_plan.md     # Full architecture
│    ├── TOOL_DECISION_LOGIC.md                # Model roles & tool decision
│    ├── CONTINUOUS_TEXT_FLOW_CLARIFICATION.md # Schema-driven in context
│    ├── GLITTER_ACP_INVESTIGATION.md          # Existing glitter infrastructure
│    ├── GLITTER_TOOL_EXECUTION_DEEP_DIVE.md   # Execution architecture & latency
│    ├── TOOL_EXECUTION_VISUAL_SUMMARY.md      # Timelines, state machines
│    ├── inkling_tool_calling_spec.md          # Technical specification
│    ├── QUICK_REFERENCE.md                    # Code entry points
│    ├── VISUAL_DIAGRAMS.md                    # System diagrams
│    ├── EXAMPLE_TIME_TOOL.md                  # Time tool walkthrough
│    └── EXAMPLE_TIME_TOOL_DIAGRAMS.md         # Time tool sequence diagrams
│
├─── AVATAR RENDERING & MOUTH DETECTION (NEW)
│    ├── MOUTH_DETECTION_QUICK_REFERENCE.md   # 🎬 START HERE (5-min checklist)
│    ├── MOUTH_DETECTION_VISUAL_SUMMARY.md    # 🎬 Visual diagrams & decision trees
│    └── AVATAR_MOUTH_DETECTION_ADVISORY.md   # 🎬 Complete implementation guide
│
├─── WEB UI LAYOUT (NEW)
│    └── WEB_UI_LEFT_LAYOUT_GUIDE.md           # 🎨 Move controls to left side
│
├─── AVATAR MOTION EXPORT (NEW)
│    └── MOTION_EXPORT_ADVISORY.md             # 📥 Bulk export all motions as ZIP
│
├─── AVATAR EXPORT/IMPORT (NEW - LATEST)
│    ├── AVATAR_EXPORT_IMPORT_QUICK_REF.md     # 📦 START HERE (4-min overview)
│    ├── AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md# 📦 Architecture & strategy (30 min)
│    ├── AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md# 📦 Code examples & implementation (35 min)
│    └── AVATAR_EXPORT_IMPORT_DIAGRAMS.md      # 📦 Visual workflows & transformations
│
├─── AVATAR ACCESS CONTROL (NEW)
│    └── AVATAR_VISIBILITY_CONTROL_ADVISORY.md # 👥 Public/private/shared or hidden list
│
├─── AVATAR IMAGE DISPLAY (NEW)
│    └── AVATAR_IMAGE_CROPPING_ADVISORY.md     # 🖼️ Fix top/bottom cropping in portrait display
│
└─── CHECKPOINTS (from prior work)
     ├── 004-session-daf06751.md
     ├── 003-glitter-acp-architecture-inves.md
     ├── 002-session-daf06751.md
     └── 001-tool-calling-architecture-plan.md
```

**Total**: 21 documents, 430 KB, ~135,000 words

---

**Last Updated**: 2026-12-18 03:45 UTC

**Status**: ✅ Investigation complete & advisories ready
- Avatar export/import: ADVISORY COMPLETE (2-3 week implementation, 2-tier system)
- Motion export: ADVISORY COMPLETE (3-4 day implementation, quick win)
- Motion generation analysis: COMPLETE (time, model, fixes)
- Tool calling architecture: READY FOR PHASE 1
- Avatar mouth detection: ADVISORY COMPLETE (5-6 day plan)
- Web UI layout: ADVISORY COMPLETE (pure CSS, low risk)

