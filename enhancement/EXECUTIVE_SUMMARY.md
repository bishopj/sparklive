# Tool Calling in SparkLive + Glitter: Executive Summary

## The Ask
How to integrate **tool calling** (like Claude's function calling or GPT's tools) into SparkLive without using Hermes, Foundry, or other harnesses?

## The Answer: Native Tool Calling in Inkling Sparkle

### Why This Approach?

**SparkLive is a real-time voice/video system**, not a chat API:
- **<30 ms barge-in** (user interrupt must work instantly)
- **0 audio underruns** (audio must never stutter, even during GPU-heavy work)
- **25 fps lip-sync video** (simultaneous with voice)
- **Sub-100ms latency** end-to-end (voice can't lag or sound delayed)

Traditional tool calling frameworks (Hermes, Foundry, LangChain):
- ❌ Add process overhead (separate harness, IPC, marshaling)
- ❌ Not designed for hard real-time (they're optimized for latency tolerance)
- ❌ Require external state management
- ❌ Incompatible with token-streaming voice

**Solution**: Implement tool calling **inside the Glitter inference engine** where it can:
- ✅ Execute in <100ms without breaking audio RT
- ✅ Inject results back to KV cache for seamless continuation
- ✅ Stream tokens naturally to voice (no pausing)
- ✅ Stay stateless (gateway is a dumb relay)
- ✅ Reuse existing Glitter scheduler (which already guarantees audio)

---

## Architecture in 3 Layers

### Layer 1: Glitter/Inkling (C++ Native)
**Location**: `/workspace/glitter/sparkles/inkling/`

```cpp
// When Inkling generates tokens:
while (generating) {
  token = inkling.next_token(kv_cache);
  
  if (is_tool_call_trigger(token)) {
    // 1. Accumulate tokens into JSON
    tool_call_json = accumulate_tokens_until_complete();
    
    // 2. Execute tool (100ms timeout, scheduler-aware)
    result = await execute_tool(tool_call_json);
    
    // 3. Inject result back to KV cache
    result_tokens = tokenize(result);
    kv_cache.append(result_tokens);
    
    // 4. Continue generating from updated cache
    continue;  // Loop again
  }
  
  emit_token_to_stream(token);  // Send to voice
}
```

**What happens**:
- User says: "What's the weather?"
- Inkling generates: "Let me check... " → sent to voice immediately
- Inkling detects tool_call in next tokens
- Tool executes in background (network call, 50-200ms)
- Result injected; Inkling continues: "...it's 72 degrees"
- Voice continues smoothly (no pause; tool latency hidden)

### Layer 2: Glitter HTTP API (SSE)
**Endpoint**: `POST /v1/chat/completions?model=inkling&tools=[...]`

```json
Request:
{
  "model": "inkling",
  "messages": [...],
  "tools": [{"name": "get_weather", ...}],
  "tool_choice": "auto"
}

Response (SSE stream):
data: {"choices": [{"delta": {"content": "Let me check"}}]}
data: {"choices": [{"delta": {"tool_calls": [...]}}]}
data: {"choices": [{"delta": {"content": "...72 degrees"}}]}
```

**What the gateway sees**: Exactly OpenAI format; no changes needed to handle.

### Layer 3: SparkLive Gateway (Python)
**Location**: `/workspace/sparklive/bridge/adapters.py`

```python
class OpenAISSEAdapter:
    async def stream_turn(self, user_text, *, tools=None, ...):
        # Existing streaming logic
        async for event in self._stream_sse(...):
            # NEW: Detect tool_calls in delta
            if "tool_calls" in event:
                yield BotEvent(kind="tool_call", meta={...})
            else:
                yield BotEvent(kind="text_delta", text=event["content"])
```

**What the gateway does**: Recognizes tool_calls, can emit gesture ("think") during execution, but doesn't need to know about tool internals.

---

## Two Fallback Paths (for non-Inkling Models)

### Path B: Gateway-Level Adapters (Python)
**For cloud models**: OpenAI, Anthropic, Groq, etc.
- Same architecture, but tool execution happens in gateway (not Glitter)
- Slight latency trade-off (re-call model with tool_result)
- Easier to test locally (Python only)

### Path C: Enntity Runtime (Future)
**For identity-aware calls**: When avatar's personality/memory matters
- Runtime orchestrates tool calls
- Results come back via ACP protocol
- More complex; deferred to v2

**Recommendation**: Ship with Path A (Inkling) + Path B (Gateway). Path C when needed.

---

## Implementation: 4 Phases

| Phase | Effort | Time | Owner | Deliverable |
|-------|--------|------|-------|-------------|
| **1** | 2w | 1–2 | C++ | ToolRegistry, ToolCallDetector, 3 built-in tools |
| **2** | 1w | 2–3 | C++ | Token gen loop integration, SSE tool_calls |
| **3** | 1w | 3–4 | Python | Gateway detection, gesture, E2E tests |
| **4** | 1w | 4–5 | Both | Hardening, profiling, production ready |

**Total**: ~4 weeks to production-ready.

### Phase 1: Foundation (Glitter Side)
```cpp
// NEW FILES
sparkles/inkling/tool_registry.hpp      // ToolRegistry, ToolSchema, ToolCall
sparkles/inkling/tool_detector.hpp      // Detect <tool_call>...</tool_call>
sparkles/inkling/tool_executor.hpp      // Execute: time, calc, weather
sparkles/inkling/tools.json             // Manifest: tool definitions

// MODIFY
sparkles/inkling/sparkle_inkling.cpp    // Wire into token gen loop
tests/test_inkling_tools.cpp            // Unit + integration tests
```

### Phase 2: Glitter Integration
```cpp
// MODIFY
src/avatar_server.cpp                   // Add tools param to /v1/chat/completions
                                        // SSE response includes tool_calls
                                        
// TEST
Benchmark: verify <30ms tool latency
```

### Phase 3: Gateway Integration
```python
# MODIFY
bridge/adapters.py                      // OpenAISSEAdapter.detect_tool_calls()
bridge/minds.py                         // Add tools_enabled to avatar config
bridge/call_session.py                  // Gesture during tool execution

# NEW
tests/test_tool_calling.py              // E2E: tool_call -> gesture -> result
```

### Phase 4: Hardening
```
Error handling: tool failure → graceful fallback
Logging: tool calls, latencies, errors
Profiling: audio underruns, barge-in latency
Documentation: SDK examples, deployment guide
```

---

## Success Criteria

| Metric | Target |
|--------|--------|
| Tool execution latency | <100ms (99th percentile) |
| Audio underruns | 0 (maintained) |
| Barge-in latency | <30ms (maintained) |
| Tool JSON parse rate | ≥98% |
| Test coverage | ≥85% |
| Voice naturalness | No perceivable pause |

---

## Why Not Hermes/Foundry?

| Framework | Problem |
|-----------|---------|
| **Hermes** | Separate Python server; adds IPC latency + overhead. Not designed for <30ms RT. |
| **Foundry** | Cloud-based orchestration; requires cloud auth, adds network hops, incompatible with stateless relay. |
| **LangChain** | Library for sequential tool chains; not designed for token streaming + hard RT. |
| **Claude API** | External; can't run offline, adds network latency. |

**Better**: Build tool calling **inside Glitter** where it already manages hard RT, GPU preemption, and low latency.

---

## Code References

### C++ Entry Points
```
/workspace/glitter/
├── sparkles/inkling/sparkle_inkling.cpp   ← Token gen loop (modify here)
├── sparkles/inkling/tool_registry.hpp     ← Tool definitions (create)
├── sparkles/inkling/tool_detector.hpp     ← JSON parsing (create)
├── sparkles/inkling/tool_executor.hpp     ← Execution (create)
├── sparkles/inkling/tools.json            ← Manifest (create)
├── src/avatar_server.cpp                  ← HTTP API (modify)
└── tests/test_inkling_tools.cpp           ← Tests (create)
```

### Python Entry Points
```
/workspace/sparklive/
├── bridge/adapters.py                 ← Tool detection (modify)
├── bridge/minds.py                    ← Tool registration (modify)
├── bridge/call_session.py             ← Embodiment (modify)
└── tests/test_tool_calling.py         ← E2E tests (create)
```

---

## Expected User Experience

```
User: "What's the weather in San Francisco?"

[2ms] Gateway sends to Glitter:
      model: inkling
      tools: [get_weather]

[5ms] Inkling generates: "Let me check the weather for you"
[20ms] Voice starts: "Let me check the weather for you"
[80ms] Inkling generates: <tool_call>{"name": "get_weather", ...}</tool_call>
       Glitter detects tool_call, executes weather API (50-200ms)
[180ms] Avatar continues speaking (no pause): "It's 72 degrees and sunny"
[500ms] Voice finishes

Result: Seamless response that *sounds like* the avatar already knew
        the answer. No visible/audible tool execution.
```

---

## Deployment

### Configuration
```python
# Avatar definition (minds.py)
{
  "id": "avatar-smart",
  "model": "inkling",
  "tools_enabled": True,
  "tools": [
    {"name": "get_current_time", "description": "..."},
    {"name": "get_weather", "description": "..."},
  ]
}
```

### CLI
```bash
glitter serve-presence \
  --bundle packs/sparklive-presence.json \
  --tools-enabled \
  --external-tools-allowed false
```

### SDK
```python
from sparklive import Voice, Tool

call = Voice(
    avatar="avatar-smart",
    tools=[Tool.time(), Tool.weather()],
    tool_choice="auto"
)

async for event in call.stream("What's the weather?"):
    if event.kind == "text":
        print(f"Avatar: {event.text}")
```

---

## Key Decisions Locked In

1. ✅ **Glitter native** (not gateway-level) for primary path
   - Reason: Hard RT + token streaming
   
2. ✅ **Inkling sparkle** (not all models)
   - Reason: Only Inkling fine-tuned for tool_calls JSON
   
3. ✅ **Built-in tools only** in Phase 1 (time, calc, mock weather)
   - Reason: Avoid network complexity; fallback for external APIs
   
4. ✅ **Stateless gateway** (no tool state)
   - Reason: SparkLive design principle; Glitter owns execution
   
5. ✅ **No new harness** (Hermes, Foundry, etc.)
   - Reason: Incompatible with hard RT + token streaming

---

## Open Questions for Inkling Team

1. When fine-tuning Inkling for tool_calls, what's the **training data format**?
   - Provide: example JSON tool_call + tool_result combinations
   
2. What **stop tokens** should trigger tool_call completion?
   - Recommend: `</tool_call>` (hardcoded, not learned)
   
3. How high should **tool_call token frequency** be?
   - Should be in top 500 tokens (not rare)
   
4. Any **constraints on JSON structure** we should follow?
   - Should match OpenAI format for consistency

---

## Timeline & Next Steps

**Week 1**: Kickoff + design review
- [ ] Confirm architecture with team
- [ ] Assign C++ lead for Phase 1
- [ ] Engage Inkling fine-tune team
- [ ] Create JIRA tickets

**Week 2–3**: Phase 1 + Phase 2 (Glitter native)
- [ ] Implement ToolRegistry + ToolCallDetector
- [ ] 3 built-in tools + unit tests
- [ ] Token gen loop integration
- [ ] SSE endpoint + benchmark

**Week 3–4**: Phase 3 (Gateway)
- [ ] Gateway adapter tool detection
- [ ] E2E tests with voice
- [ ] Gesture + embodiment

**Week 4–5**: Phase 4 (Hardening)
- [ ] Error handling + fallback
- [ ] Logging + profiling
- [ ] Production sign-off

**Week 5+**: Phase B (External APIs)
- [ ] Gateway-level tool adapter
- [ ] Weather + search APIs
- [ ] Configuration for external tools

---

## Documents in This Package

1. **tool_calling_architecture_plan.md**
   - Full architectural breakdown
   - Comparison of all 4 options
   - Risks + mitigations
   
2. **inkling_tool_calling_spec.md**
   - Detailed technical specification
   - C++ structs + algorithms
   - Integration points + testing strategy
   
3. **QUICK_REFERENCE.md**
   - Decision matrix + examples
   - Code entry points
   - Configuration + examples
   
4. **EXECUTIVE_SUMMARY.md** (this file)
   - High-level overview
   - Why this approach
   - Next steps

---

## Who to Talk To

- **C++ Lead**: Implement ToolRegistry, ToolCallDetector, token gen loop
- **Inkling Team**: Fine-tune for tool_calls JSON, stop tokens, training data
- **Gateway Lead**: Adapt OpenAISSEAdapter, test tool detection
- **DevOps**: Docker deployment, env vars for external APIs
- **Product**: Avatar config, UX during tool execution

---

## Questions? Start Here

**Q: Why not just call the model N times (once per tool)?**
A: That's the "gateway adapter" fallback (Phase B). But it adds latency + cost. Native Glitter approach is better for <30ms RT.

**Q: Can other models (Sparkqwen) support tools?**
A: Yes, in Phase B+. But Inkling is better: already 26.4B/3.4B MoE (small), trained on tool_calls.

**Q: What if a tool takes >100ms?**
A: Timeout, return error ToolResult, Inkling handles gracefully (learns to try another tool or tell user "I couldn't get that").

**Q: How does barge-in work if a tool is running?**
A: Scheduler cancels tool immediately, returns partial result or error. Voice stops mid-sentence naturally.

**Q: Can I add my own tools?**
A: Yes, Phase 1 is built-in only (easy). Phase B+ adds external APIs. Tools are registered in tools.json manifest.

**Q: Is this compatible with existing SparkLive clients?**
A: Yes, completely backward compatible. Tool_calls are just SSE deltas; existing clients ignore them and work normally.

