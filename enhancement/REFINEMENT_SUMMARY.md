# Architecture Refinement Summary - December 15, 2024

## What Changed

### Critical Clarifications from Your Feedback

**Before (Incorrect Assumption)**:
- Inkling was presented as the **only** model for tool calling
- Tool execution layer was Inkling-specific
- SparkQwen role was unclear

**After (Corrected Understanding)**:
- **SparkQwen 4-35B** is the **primary conversational brain** ✅
- **Inkling Mini** is an **alternative/fallback model** (swappable) ✅
- Both models can support tool calling with the **same shared tool execution layer** ✅
- Tool calling should be model-agnostic, not Inkling-specific ✅

---

## Updated Architecture

### Model Roles (Now Clear)

| Aspect | SparkQwen 35B | Inkling Mini |
|--------|---------------|--------------|
| **Role** | Primary brain | Alternative/fallback |
| **Capacity** | 35B parameters | 26.4B total (3.4B active MoE) |
| **Performance** | 62.3 tok/s | 42-44 tok/s |
| **Tools Support** | ✅ Yes (needs investigation) | ✅ Yes (demonstrated) |
| **Default** | ✅ Preferred | 🔄 Used if needed |
| **Multi-model** | ✅ Both can load simultaneously |

### Tool Calling Implementation (Now Unified)

**Before**: Tool registry inside `sparkles/inkling/`

**After**: Shared tool registry in `/workspace/glitter/src/tools/`
- Used by **both** `sparkqwen` and `inkling` sparkles
- Same `ToolRegistry`, `ToolCallDetector`, `ToolExecutor` for both models
- Both models link against the same C++ tool library

### Tool Decision Logic (Two Approaches Documented)

**Approach 1: Dynamic (Model-Driven)**
- Model learns (via fine-tuning) when to call tools
- Example: SparkQwen trained to output `<tool_call>get_time</tool_call>`
- Advantage: Natural, flexible
- Requirement: Fine-tuning

**Approach 2: Schema-Driven (Gateway Hints)**
- Gateway includes tools in HTTP request schema
- Model system prompt: "Here are available tools: get_time, calculate, etc."
- Advantage: No fine-tuning needed initially; can be tested immediately
- Recommendation: **Start with this for Phase 1**

---

## Updated Documents

### New Document: `TOOL_DECISION_LOGIC.md`
Comprehensive explanation of:
- Model roles (SparkQwen primary, Inkling alternative)
- Two tool decision approaches (dynamic vs schema-driven)
- Why both matter
- Implementation: token-by-token detection
- Phase 1 recommendation: Schema-driven + test both models
- Complete "What is the time?" flow with SparkQwen

### Updated Document: `tool_calling_architecture_plan.md`
Key changes:
- Section 1: Clarified model roles in current stack
- Option 1: Renamed from "Inkling-specific" to "LLM Sparkles" (both models)
- Architecture diagrams: Both SparkQwen and Inkling mentioned
- File structure: Tool registry in `src/tools/` (shared)
- Implementation order: Phase 1b added to verify SparkQwen support

### Updated Document: `INDEX.md`
- Added TOOL_DECISION_LOGIC.md to reading paths
- Updated TL;DR to mention SparkQwen primary
- Updated critical questions section
- Updated Phase 1 checklist (verify SparkQwen)

---

## Key Insights

### Why This Matters

1. **SparkQwen is the actual primary model** you're using
   - 62.3 tok/s, 35B capacity, proven performance on GB10
   - Tool calling should work with Qwen primarily, not just Inkling

2. **Tool decision isn't magic—it's trainable**
   - Model learns when to output `<tool_call>` blocks
   - Gateway can provide hints via schema parameter
   - Both approaches work; schema-driven easier to test initially

3. **Inkling is a fallback, not the solution**
   - Useful for lower-latency scenarios
   - Both models can run simultaneously (35.2 GiB used)
   - Can swap between them based on latency needs

4. **Shared tool execution layer is cleaner**
   - Single tool registry for all models
   - No duplication between sparkles
   - Consistent behavior across models

---

## Phase 1 Verification Checklist (Updated)

Before implementing anything, verify:

- [ ] **Can SparkQwen output `<tool_call>` blocks?**
  - Test with schema-driven approach (HTTP tools param)
  - Run a simple "get_time" test to see if model generates tool call

- [ ] **Is `<tool_call>` already in tokenizer vocab?**
  - If not, adding it is a tokenizer change
  - Otherwise, it's just model behavior (fine-tune or system prompt)

- [ ] **Which tool decision approach works best?**
  - Approach 1 (Dynamic): Requires fine-tuning
  - Approach 2 (Schema-driven): Works without fine-tuning
  - Recommend: Try Approach 2 first (faster to validate)

- [ ] **Model selection strategy?**
  - Should avatars always use SparkQwen?
  - Or can they opt-in to Inkling for speed?
  - Recommendation: SparkQwen default, Inkling opt-in

---

## Implementation Impact

### No Changes to Gateway API
- `/v1/chat/completions` remains backward-compatible
- Just add optional `tools` parameter
- Gateway remains stateless relay

### Shared Tool Library Benefits
- **Code reuse**: One tool implementation, used by all models
- **Testing**: Write once, test both models
- **Maintenance**: Single source of truth for tools
- **Performance**: Identical latency characteristics for both

### Model Flexibility
- Can easily swap between SparkQwen and Inkling
- Both models can run simultaneously
- Easy to A/B test which model is better for tools

---

## Open Questions for Your Team

1. **SparkQwen Training**: 
   - Is SparkQwen already trained for tool_calls?
   - If not, what's the effort to fine-tune it?
   - Or can we use schema-driven approach (system prompt only)?

2. **Tokenizer**:
   - Are `<tool_call>` and `</tool_call>` in vocab?
   - If not, adding them is a one-time tokenizer change

3. **Phase 1 Scope**:
   - Should we try both Approach 1 (dynamic) and Approach 2 (schema-driven)?
   - Or focus on schema-driven first (faster)?

4. **Model Selection**:
   - Default to SparkQwen, fallback to Inkling? ✅
   - Or configurable per avatar?

5. **Tool Availability**:
   - Both models same tools, or model-specific?

---

## Files Changed

### New Files
- `/workspace/sparklive/enhancement/TOOL_DECISION_LOGIC.md` (10 KB)

### Updated Files
- `/workspace/sparklive/enhancement/tool_calling_architecture_plan.md`
  - Clarified model roles
  - Made tool layer LLM-agnostic
  - Updated file structure (shared tool registry)
  - Updated implementation order

- `/workspace/sparklive/enhancement/INDEX.md`
  - Added TOOL_DECISION_LOGIC.md
  - Updated reading paths
  - Updated TL;DR and critical questions

---

## Next Steps

1. **Review TOOL_DECISION_LOGIC.md** (25 min read)
   - Understand model roles clearly
   - Understand two approaches to tool calling
   - Identify any gaps or concerns

2. **Answer Critical Questions** (above)
   - SparkQwen training status?
   - Tokenizer readiness?
   - Phase 1 scope?

3. **Approve Architecture**
   - If consensus reached, proceed to Phase 1

4. **Phase 1 Execution**
   - Build shared tool registry
   - Verify both SparkQwen and Inkling can generate tool calls
   - Benchmark latency
   - Decision: Which model as default?

---

## Why This Refinement Matters

**Before**: "We'll implement tool calling in Inkling"
- Reasonable, but missed the bigger picture
- Assumed Inkling was the main model (it's not)
- Would have created Inkling-specific complexity

**After**: "We'll implement shared tool calling, with SparkQwen primary and Inkling as fallback"
- Aligns with how you actually use the system
- Simpler implementation (shared layer, not duplicate)
- Cleaner testing (verify both models at once)
- Better flexibility (easy to swap models)

---

**Status**: ✅ Architecture refined and clarified for production

**Recommendation**: Approve this updated understanding and proceed to Phase 1

**Timeline**: Phase 1 (foundation) can start immediately with current info
