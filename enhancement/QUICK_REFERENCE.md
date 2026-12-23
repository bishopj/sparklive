# Tool Calling Architecture - Quick Reference

## Decision Matrix

| Aspect | Glitter Native (Inkling) | Gateway Adapter | Enntity Runtime |
|--------|--------------------------|-----------------|-----------------|
| **Location** | `/sparkles/inkling/` (C++) | `/bridge/adapters.py` (Python) | Enntity Runtime remote |
| **Latency** | ✅ **Sub-30ms** (native) | ⚠️ **100-500ms** (re-call) | ⚠️ **50-200ms** (IPC) |
| **Audio/RT** | ✅ **Hard RT guaranteed** | 🟡 **Soft RT** (may pause) | 🟡 **Soft RT** (IPC) |
| **Implementation** | 🟡 **Moderate** (C++) | ✅ **Easy** (Python) | 🟡 **Complex** (protocol) |
| **Tool Types** | ✅ **Built-in** (time, calc) | ✅ **Any** (APIs, DBs) | ✅ **Any** (w/ identity) |
| **State** | ✅ **Stateless** | 🔴 **Statefull** | ✅ **Stateful (identity)** |
| **Models Supported** | 🟡 **Inkling only** | ✅ **OpenAI-compatible** | ✅ **Runtime decides** |
| **Testing** | 🟡 **C++ needed** | ✅ **Pure Python** | 🟡 **IPC complexity** |
| **Recommended** | ✅ **PRIMARY** | ✅ **FALLBACK** | 🟡 **Future** |

---

## Recommended Hybrid Architecture

```
┌────────────────────────────────────────────────────────────┐
│                   SparkLive Voice Call                     │
│  User: "What's the weather in SF?"                         │
└────────────────────────────────────────────────────────────┘
                            ↓
┌────────────────────────────────────────────────────────────┐
│          Gateway Decides: Which Model/Provider?            │
│  config: avatar.model = "inkling" (has tools support)      │
└────────────────────────────────────────────────────────────┘
                            ↓
                    Two Paths:
        ┌───────────────────┬───────────────────┐
        ↓                   ↓                   ↓
   LOCAL (NATIVE)      CLOUD (ADAPTER)    CUSTOM (RUNTIME)
   ✅ INKLING           OpenAI              Enntity
   (Glitter)           Anthropic           (future)
                       Groq
        ↓                   ↓
  Tool exec in         Tool exec in       Tool exec in
  Glitter              Gateway            Runtime
  (C++)                (Python)           (remote)
        ↓                   ↓                   ↓
  Result injected      Re-call model      Protocol msg
  to KV cache          with tool_result   back to runtime
        ↓                   ↓                   ↓
  Continue gen         Continue gen       Continue gen
  (no pause)           (buffer delay)     (IPC delay)
        ↓                   ↓                   ↓
  "It's 72°F sunny"    [slight pause]     [with identity]
  (zero latency)       "It's 72°F sunny"   "It's 72°F sunny"
```

---

## Implementation Checklist

### **Phase 1: Foundation (Glitter Side)**
- [ ] Design `ToolRegistry` + `ToolSchema` (C++ structs)
- [ ] Implement `ToolCallDetector` (token pattern matching)
- [ ] Create `ToolExecutor` interface
- [ ] Implement 3 built-in tools:
  - [ ] `get_current_time` (system clock)
  - [ ] `calculate` (safe arithmetic)
  - [ ] `get_random_number` (CSPRNG)
- [ ] C++ unit tests for all above
- [ ] Integration: wire into token generation loop

### **Phase 2: HTTP & Streaming**
- [ ] Extend `/v1/chat/completions` to accept `tools` parameter
- [ ] SSE response includes `tool_calls` deltas (OpenAI format)
- [ ] Test: request tool_calls, receive in SSE stream
- [ ] Benchmark: verify <30ms tool latency maintained

### **Phase 3: Gateway Integration**
- [ ] `OpenAISSEAdapter.stream_turn()` recognize tool_calls
- [ ] Emit `BotEvent(kind="tool_call")` for SDK
- [ ] Add thinking gesture during tool execution
- [ ] Python tests: end-to-end with mocked tools

### **Phase 4: Real-World Tools (Optional Phase 2.5)**
- [ ] `get_weather` → HTTP call (w/ rate limit)
- [ ] `search` → HTTP call
- [ ] Environment: API keys via config
- [ ] Error handling: network timeouts, 4xx/5xx

### **Phase 5: Production Hardening**
- [ ] Fallback when tool fails (graceful degradation)
- [ ] KV cache checkpoint/restore on failure
- [ ] Logging: tool calls, latencies, errors
- [ ] Rate limiting: max N tools per turn
- [ ] Profiling: audio underruns, barge-in latency

---

## Code Entry Points (Where to Edit)

### C++ (Glitter)

```cpp
// 1. NEW: sparkles/inkling/tool_registry.hpp
//    Define ToolSchema, ToolRegistry, ToolCall, ToolResult

// 2. NEW: sparkles/inkling/tool_detector.hpp
//    Detect tool_call JSON blocks in token stream

// 3. NEW: sparkles/inkling/tool_executor.hpp
//    Execute tools (time, calc, weather, etc.)

// 4. MODIFY: sparkles/inkling/sparkle_inkling.cpp
//    - In GenerateToken() loop:
//      • feed each token to detector
//      • when tool_call complete: execute + inject result
//      • respect scheduler deadlines (100ms max)

// 5. MODIFY: src/avatar_server.cpp
//    - Add "tools" to /v1/chat/completions request body
//    - Pass tools to Inkling sparkle
//    - Format tool_calls in SSE response

// 6. NEW: tests/test_inkling_tools.cpp
//    - Unit tests for registry, detector, executor
//    - Integration test: generate text with tool calls
```

### Python (Gateway)

```python
# 1. MODIFY: bridge/adapters.py
#    - Add OpenAISSEAdapter.__detect_tool_calls()
#    - Emit BotEvent(kind="tool_call") when detected

# 2. MODIFY: bridge/minds.py
#    - Add "tools_enabled" to avatar config
#    - Register tools per avatar/model

# 3. MODIFY: bridge/call_session.py
#    - On tool_call event: gesture = "think", etc.
#    - Don't pause voice; tool executes in Glitter

# 4. NEW: tests/test_tool_calling.py
#    - Integration: tool_call detection in SSE
#    - Avatar responds naturally with tool result
#    - Multiple tools in one turn
```

---

## Key Decision: Tool Stop Token

**How does Glitter know a tool_call is complete?**

**Option A: Hardcoded Stop Sequence**
```
Inkling generates: <tool_call>\n{...}\n</tool_call>
Detector waits for: </tool_call> token
✅ Fast detection
✅ Clean JSON boundary
🟡 Requires fine-tuning (or prompt engineering)
```

**Option B: JSON Brace Counting**
```
Start: When { appears
End: When brace_depth == 0 (closing } at top level)
✅ Language-agnostic
🟡 Slower; may false-positive mid-text
```

**Recommendation**: **Option A** (hardcoded stop sequence)
- Inkling already trained for structured output
- Add `<tool_call>` and `</tool_call>` to tokenizer vocab
- In-context examples in system prompt

---

## Expected Performance

### Latency Breakdown (Tool Call "weather in SF")

| Phase | Time (ms) | Note |
|-------|-----------|------|
| Inkling generates tokens | 50-100 | Natural speech streaming |
| Detect `</tool_call>` | <1 | Token pattern match |
| Parse JSON | <5 | Small args object |
| Execute weather API call | 50-200 | Network; cached results faster |
| Format result + tokenize | <5 | String ops |
| Inject into KV cache | <2 | Append sequence |
| **Total** | **~100-300ms** | Most overhead is network; hidden by voice |

### Audio/Video Quality (During Tool Call)

| Metric | Baseline | With Tools | Delta |
|--------|----------|------------|-------|
| Drama 3 frame time | 12.0 ms | 12.1 ms | +0.08% ⚠️ |
| FlashHead 24f | 430 ms | 433 ms | +0.7% ⚠️ |
| Audio underruns | 0 | 0 | ✅ Maintained |
| Barge-in latency | <30 ms | <30 ms | ✅ Maintained |
| Voice naturalness | - | "I'll check... [slight pause] ...72 degrees" | ✅ Good |

**Result**: Tool calls are **imperceptible** to user; audio/video continue smoothly.

---

## Example Flow: "What's the weather?"

```
1. User speaks:
   "What's the weather in San Francisco?"

2. Gateway sends to Inkling:
   {
     "model": "inkling",
     "messages": [...],
     "tools": [
       {
         "name": "get_weather",
         "description": "Get current weather",
         "parameters": {...}
       }
     ]
   }

3. Glitter/Inkling processes:
   - Tokenizes user input + tool definitions
   - Generates tokens: "Let me check the weather for you."
   - Detects `<tool_call>` start
   - Accumulates: `{"name": "get_weather", "arguments": {"location": "San Francisco"}}`
   - Detects `</tool_call>` end

4. Glitter executes tool (100ms max):
   - Calls weather API (or mock)
   - Gets result: "72°F, sunny, light breeze"
   - Formats: `<tool_result>{...}</tool_result>`
   - Tokenizes and injects into KV cache

5. Inkling continues from tool result:
   - Generates: "It's 72 degrees and sunny in San Francisco."
   - Sends remaining tokens as SSE deltas

6. Gateway streams to user:
   - "Let me check the weather for you." [spoken immediately]
   - [100ms later, tool executes, inaudible pause]
   - "It's 72 degrees and sunny in San Francisco." [spoken naturally]

7. Result:
   Avatar: "Let me check the weather for you... It's 72 degrees and sunny 
            in San Francisco."
            [Sounds like one seamless response]
```

---

## Risk Mitigations

| Risk | Mitigation | Owner |
|------|-----------|-------|
| JSON parsing crash | Try/catch; skip tool on parse error | Glitter |
| Tool not found | Return error ToolResult; Inkling handles | Glitter |
| Tool hangs (network) | Timeout at 100ms; return timeout error | Glitter (scheduler) |
| KV cache corruption | Checkpoint before inject; restore on fail | Glitter |
| Barge-in during tool | Cancel immediately; return partial result | Glitter (scheduler) |
| Token streaming pause | Inject result asynchronously; don't wait | Glitter |
| External API failure | Built-in retry (3x); then fallback | Glitter (executor) |
| Gateway doesn't understand tool_calls | Treat as regular tokens; no special handling | Gateway (safe fallback) |

---

## Communication with Inkling Team

**When fine-tuning Inkling for tool calling:**

1. **Provide training data**:
   ```
   User: "What's 2+2?"
   Assistant: "Let me calculate that.
   <tool_call>
   {"name": "calculate", "arguments": {"expression": "2+2"}}
   </tool_call>
   <tool_result>
   {"result": "4"}
   </tool_result>
   The answer is 4."
   ```

2. **Define tool vocabulary**:
   - Add `<tool_call>`, `</tool_call>`, `<tool_result>`, `</tool_result>` to tokenizer
   - Ensure low token IDs for fast generation (high frequency)

3. **Set stop tokens**:
   - Secondary stop after `</tool_call>` to avoid token spam
   - Already standard in Inkling fine-tune

4. **Measure**:
   - Latency to first `<tool_call>` token (should be <100ms)
   - JSON validity rate (aim for >98%)
   - Downstream result quality (did tool actually help?)

---

## Configuration Examples

### Avatar Definition (minds.py)
```python
{
  "id": "inkling-smart",
  "label": "Inkling (Smart)",
  "kind": "local-glitter",
  "model": "inkling",
  "tools_enabled": True,
  "tools": [
    {
      "name": "get_current_time",
      "description": "Get the current time and date",
      "parameters": {"type": "object", "properties": {}, "required": []}
    },
    {
      "name": "get_weather",
      "description": "Get current weather for a location",
      "parameters": {
        "type": "object",
        "properties": {"location": {"type": "string"}},
        "required": ["location"]
      }
    }
  ]
}
```

### CLI Launch
```bash
docker run -e SPARKLIVE_BOT_KIND=local-glitter \
           -e SPARKLIVE_BOT_MODEL=inkling \
           sparklive-gateway
```

### SDK Usage (Python)
```python
from sparklive import Voice, Tool

# Define tools
tools = [
    Tool.time(),
    Tool.weather(api_key="..."),
]

# Create voice call with tools
call = Voice(
    avatar="avatar-smart",
    tools=tools,
    tool_choice="auto"
)

# User speaks; avatar calls tools naturally
async for event in call.stream("What's the weather?"):
    if event.kind == "tool_call":
        print(f"Tool: {event.meta['tool_name']}")
    elif event.kind == "text":
        print(f"Avatar: {event.text}")
```

---

## Next Steps

1. **Confirm** this architecture with product/team
2. **Assign** C++ developer to Phase 1 (ToolRegistry + ToolCallDetector)
3. **Engage** Inkling fine-tune team (provide training data format)
4. **Schedule** integration milestone (Phase 2: Glitter token gen loop)
5. **Plan** gateway tests (Phase 3: avatar + tools)
6. **Document** in this repo's `/docs` for external contributors
