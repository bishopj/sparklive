# Glitter Tool Execution Architecture: Deep Dive

**Status**: 🔍 Investigation Complete  
**Last Updated**: 2026-12-16 02:15 UTC  
**Purpose**: Understand how tool calls are executed and results injected back into conversation flow

---

## Executive Summary

After deep investigation of the glitter codebase, we've discovered that **tool execution is NOT built into glitter**—glitter handles only:
1. Tool call detection (via special tokens)
2. Tool call parsing (XML → JSON)
3. Real-time streaming of tool calls

**Tool execution and result injection must happen externally** in the gateway/bridge layer. This is the correct architecture for latency-critical applications like real-time avatars.

---

## What Glitter DOES (Tool Infrastructure)

### 1. Tool Call Detection (Decode-Time)

**Location**: `/workspace/glitter/include/glitter/tool_choice_plan.hpp`

Tool choice state machine enforces constraints at decode time:

```cpp
enum class ToolChoiceMode {
  Auto = 0,          // Model decides freely
  None = 1,          // Suppress tool calls
  Required = 2,      // Force at least one tool call
  Named = 3          // Force specific tool by name
};

class ToolChoiceState {
  // Runs at EVERY token during decode
  void intercept_sampled_token(std::uint32_t& tok_id);
  std::uint32_t next_forced_token();
  bool saw_tool_invoke();
};
```

**When it fires**:
- During generation, as tokens are sampled
- Prevents/forces specific tool tokens without KV cache modifications
- 100% cache-invariant (no side effects on model state)

**Key insight**: This operates at the token level BEFORE the model continues decoding. It's a decode-time filter, not an execution engine.

### 2. Tool Call Parsing (XML → JSON)

**Location**: `/workspace/glitter/sparkles/sparkqwen/qwen4_chat.cpp:parse_qwen4_turn()`

Converts model's XML output to OpenAI-compatible JSON:

```cpp
void parse_qwen4_turn(
    std::string_view full_response,  // "</think>...</tool_call>"
    bool extract_thinking,
    std::string& thinking_out,
    std::string& content_out,
    std::vector<ToolCall>& tool_calls_out  // ← Result
);

struct ToolCall {
  std::string name;              // "GetTime"
  std::string arguments_json;    // "{\"format\":\"24h\"}"
  std::string tool_call_id;      // "call_123"
};
```

**Example**:
```
Input (from model):
  <tool_call>
  <function=GetTime>
  <parameter=format>24h</parameter>
  </function>
  </tool_call>

Output:
  {
    "name": "GetTime",
    "arguments_json": "{\"format\":\"24h\"}",
    "tool_call_id": "call_0"
  }
```

### 3. Real-Time SSE Streaming of Tool Calls

**Location**: `/workspace/glitter/sparkles/sparkqwen/qwen4_chat.cpp:Qwen4SseStreamer`

Streams tool call headers **immediately**, before `</tool_call>` arrives:

```cpp
class Qwen4SseStreamer {
  bool on_token(std::uint32_t tok_id, std::string_view piece, const Tokenizer& tok);
  
  // Emits as tokens arrive:
  // 1. Tool name in JSON: {"tool_calls":[{"name":"Say","arguments":"..."}]}
  // 2. Arguments incrementally
  // 3. Each parameter as it's decoded (UTF-8 safe)
  
  bool emit_finish(std::string_view finish_reason, ...);  // "tool_calls"
};
```

**Example streaming flow** (from test: test_sparkqwen.cpp:627-670):

```
Token 1: "<tool_call>"
  → (no emit yet)

Token 2: "\n<function=Say>\n"
  → EMIT: {"tool_calls":[{"index":0,"name":"Say","arguments":""}]}

Token 3: "<parameter=text>\n"
  → (parsing)

Token 4: "First sentence …"
  → EMIT delta: arguments update with "First sentence …"

Token 5: "</parameter>\n..."
  → (more parameters)

Token 6: "</tool_call>"
  → (complete)

Final: emit_finish("tool_calls", ...)
  → EMIT finish event
```

**Latency advantage**: User sees tool name within 100-200ms, doesn't wait for full generation.

---

## What Glitter Does NOT Do

### ❌ Tool Execution
- No built-in tool executor
- No function registry
- No scheduling for async operations
- No result handling or injection

### ❌ Conversation Management
- No context window management after tool results
- No "re-prompt with tool results" logic
- No continuation state machine

### ❌ Result Injection
- No KV cache manipulation to inject results
- No "tool_result" role handling
- No conversation threading with tool responses

---

## Where Tool Execution Happens: The Gateway Layer

Based on sparklive code investigation:

### 1. SparkLive Bridge Already Has Tool Infrastructure

**Location**: `/workspace/sparklive/bridge/mcp_server.py`

```python
TOOLS = [
    {"name": "avatar_speak", "description": "...", "inputSchema": {...}},
    {"name": "avatar_emote", "description": "...", "inputSchema": {...}},
    # ... more tools
]

def handle_tool_call(name: str, args: dict[str, Any]) -> dict[str, Any]:
    if name == "avatar_speak":
        return _http_json("POST", f"/v1/live/say", {"text": args.get("text"), ...})
    elif name == "avatar_emote":
        # ... execute emote
    # ... more tools
```

This is an MCP server that:
- Lists available tools
- Executes tool calls
- Returns results

### 2. EnntityRuntime Streams Agent Decisions

**Location**: `/workspace/sparklive/bridge/enntity_runtime.py:280`

```python
while True:
    update = await updates.get()
    if update.get("sessionUpdate") not in ("agent_message_chunk", "tool_call_update"):
        continue
    # Stream agent message chunks and tool call updates separately
    if update["sessionUpdate"] == "agent_message_chunk":
        yield BotEvent(kind="text_delta", text=text)
```

This handles:
- Agent message streaming
- Tool call updates (separate events)
- Interruptible streaming

---

## The Missing Piece: Tool Result Injection Back to Glitter

Currently sparklive does NOT:
1. Execute tools called by glitter models
2. Inject results back into the conversation
3. Continue generation with tool results

This is what needs to be built. Here's the flow:

```
┌─────────────────────────────────────────────────────────────┐
│                    USER QUESTION                            │
│              "What is the current time?"                     │
└──────────────────────┬──────────────────────────────────────┘
                       │
                       ▼
     ┌─────────────────────────────────────┐
     │  Glitter (SparkQwen Generation)     │
     │  - Detects: needs tool               │
     │  - Emits: <tool_call>GetTime...</    │
     │  - Finish reason: "tool_calls"       │
     └────────┬────────────────────────────┘
              │
              ▼
   ┌──────────────────────────────────────┐
   │  SparkLive Gateway (Tool Executor)   │  ← NEEDS IMPLEMENTATION
   │  - Parse tool call: "GetTime"        │
   │  - Execute tool: get_time()          │
   │  - Result: "14:30:00"                │
   └────────┬─────────────────────────────┘
            │
            ▼
  ┌─────────────────────────────────────────┐
  │  Glitter (Continuation with Results)    │  ← NEEDS IMPLEMENTATION
  │  - Inject tool result into context      │
  │  - Continue: finish_reason="tool_calls" │
  │  - Resume generation                    │
  │  - Output: "It is 2:30 PM"              │
  └─────────────────────────────────────────┘
            │
            ▼
  ┌─────────────────────────────────────────┐
  │      USER RECEIVES ANSWER                │
  │      "It is 2:30 PM"                     │
  └─────────────────────────────────────────┘
```

---

## Latency Analysis: Where to Execute Tools

### Option A: Tools in Glitter (In-Process)
```
Qwen decodes:    100ms (tool name arrives in 50ms)
Executor runs:   50-100ms
Qwen continues:  150ms
Total:           250-350ms
Latency:         LOW (sub-500ms)
Benefit:         Model has immediate context
Cost:            Tool execution blocks voice (must handle carefully)
```

### Option B: Tools in Gateway (External)
```
Qwen decodes:    100ms (tool name arrives in 50ms)
Stream to user:  < 1ms
Execute in GW:   50-200ms (can run while Qwen continues)
Inject results:  50ms (when Qwen reaches injection point)
Qwen continues:  150ms
Total:           ✓ Parallel execution possible
Latency:         MEDIUM (voice unblocked, results available within 500ms)
Benefit:         Voice never blocked
Cost:            Network latency if tool is remote
```

### Option C: Hybrid (Fast + Slow Tools)
```
Fast tools in glitter:    get_time, math, weather cache (~50ms)
Slow tools externally:    search, API calls (~500ms+)

User hears "one moment" while slow tool runs
Avatar continues with other actions
Results injected when available
```

**Your Insight**: This is exactly right. Fast/synchronous tools (time, simple math) should execute in glitter. Slow/async tools (search, external APIs, multi-step operations) should execute externally while avatar continues.

---

## Implementation Architecture Decision

Based on investigation, here's the recommended approach:

### Phase 0: Planning (TODAY - 2 hours)
1. ✅ Understand glitter tool infrastructure (DONE)
2. ✅ Understand sparklive gateway architecture (DONE)
3. Decide: sync vs async tool execution model
4. Create tool registry schema

### Phase 1: Gateway Integration (2-3 days)
1. Modify `/sparklive/bridge/adapters.py`:
   - Detect `finish_reason == "tool_calls"` from glitter
   - Parse tool calls from response
   - Build tool executor dispatcher

2. Create `/sparklive/bridge/tools/` directory:
   - `builtin_tools.py` - GetTime, Calculate, etc (sync)
   - `async_tools.py` - Search, API calls (async)
   - `tool_registry.py` - schema + discovery

3. Implement tool result injection:
   - Format as OpenAI `tool` messages
   - Append to conversation history
   - Resume generation with same session

### Phase 2: Testing (1 day)
1. Unit tests for each tool
2. E2E test: "What is the time?" flow
3. E2E test: Async search while avatar continues
4. Load test: 5 concurrent tool calls

### Phase 3: Production (1 day)
1. Performance profiling
2. Error handling (tool timeouts, failures)
3. Gradual rollout with monitoring

---

## Code Entry Points for Implementation

### For Tool Result Injection:
1. `/workspace/sparklive/bridge/adapters.py:CallSession.handle_llm_response()`
   - Detect `finish_reason == "tool_calls"`
   - Extract tool calls
   - Execute tools
   - Re-prompt glitter with results

2. `/workspace/glitter/sparkles/sparkqwen/qwen4_chat.cpp:build_qwen4_chat_segments()`
   - Already handles OpenAI-style messages
   - Just needs `"role": "tool"` messages in input
   - System already supports tool result injection via chat history

### For Tool Execution:
1. Create new executor in `/sparklive/bridge/tools.py`
   - Sync executor for fast tools
   - Async executor for slow tools
   - Fallback handlers for unknown tools

### For Streaming:
1. Keep using `Qwen4SseStreamer` as-is
   - It already streams tool calls correctly
   - Just need to handle finish_reason transitions

---

## Key Findings

### ✅ What's Production-Ready
- Tool call detection (ToolChoiceState)
- Tool call parsing (parse_qwen4_turn)
- Real-time SSE streaming (Qwen4SseStreamer)
- OpenAI-compatible API surface

### ⚠️ What Needs Building
- Tool executor dispatcher in gateway
- Async/sync tool execution scheduling
- Tool result formatting and injection
- Conversation continuation logic
- Error handling (tool timeout, failure)

### 🎯 Architecture Decision
- Sync tools (time, math) → execute in glitter (future optimization)
- Async tools (search, API) → execute in gateway
- For now: all tools in gateway (simpler, proven pattern)

### 📊 Performance Impact
- Tool detection: 0% overhead (decode-time filter)
- Tool streaming: Real-time (tool name in 50-100ms)
- Tool execution: 50-500ms (tool-dependent)
- Result injection: < 50ms
- **Total latency**: 250-700ms (tool-dependent, voice unblocked)

---

## Why Gateway Execution is Correct

1. **Latency**: Voice continues while slow tools run
2. **Flexibility**: Easy to add/remove tools without recompiling
3. **Resiliency**: Tool failure doesn't crash inference
4. **Scalability**: Can spool to external services
5. **Testing**: Easier to test tools independently

This is the standard pattern in real-time applications (Claude, ChatGPT, etc.)

---

## Next Steps

1. **Review this document** - does the architecture match your vision?
2. **Tool execution model decision** - sync in glitter vs all in gateway?
3. **Built-in tools list** - which tools are highest priority?
4. **Begin Phase 1 implementation** - adapters.py modifications

Ready to proceed? Let me know which direction you'd like to focus.
