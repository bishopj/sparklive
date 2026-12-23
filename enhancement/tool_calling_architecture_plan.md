# Tool Calling Integration Plan for SparkLive + Glitter

## Architecture Overview

### Current Stack (No Tool Calling)
```
┌─────────────────────────────────────────────────────────────────┐
│                      SparkLive Gateway (Python)                │
│  - WebRTC/WS media gateway (webrtc_gateway.py)                 │
│  - Voice Call Bridge (call_session.py) - VAD, STT, streaming   │
│  - Mind system (minds.py) - provider selection (OpenAI, etc)   │
│  - Adapters (adapters.py) - STREAMING ONLY via SSE/subprocess  │
│    • OpenAISSEAdapter (OpenAI-compatible /v1/chat/completions) │
│    • AnthropicSSEAdapter (Anthropic SSE)                       │
│    • ClaudeCodeAdapter (claude subprocess)                     │
│    • CodexAdapter (codex subprocess)                           │
│    • AgentWSAdapter (/ws/agent custom bots)                    │
│    • EnntityRuntimeAdapter (ACP protocol - stateless relay)    │
│  - EmbodimentDirector - maps tokens to mood/gesture/overlay    │
└─────────────────────────────────────────────────────────────────┘
                              ↓ HTTP/WS
┌─────────────────────────────────────────────────────────────────┐
│          Glitter Engine (C++/CUDA) - Native Inference          │
│  - Main process: glitter serve-presence/serve-avatar           │
│  - Dynamic Sparkles (dlopen plugins, up to VRAM limit):         │
│    • drama3 (TTS) - 12-12.6 ms/frame                           │
│    • flashhead (video lip-sync) - 430-492 ms/24f               │
│    • sparkqwen (LLM) - Qwen4-35B 62.3 tok/s ← PRIMARY BRAIN    │
│    • parakeet (STT) - 90x RT                                   │
│    • sparkscore (quality scoring) - 174 ms/3-question          │
│    • inkling (LLM) - Inkling 2 Mini 26.4B/3.4B MoE 42-44.3 tok/s
│    • flux2, wan_motion, ltx25 (video generation - on-demand)   │
│    • qwen_image (scene/portrait generation - on-demand)        │
│  - HTTP APIs: /v1/chat/completions, /v1/live/*, /v1/audio/*  │
│  - Embodiment output: mood, gesture, overlay commands         │
│  - Multiple models co-resident: e.g., drama3 + sparkqwen + flashhead
│    all running simultaneously (20.6 GiB + 1.1 GiB + 21.2 GiB usage)
└─────────────────────────────────────────────────────────────────┘
```

### Model Roles in Current Stack

**SparkQwen (Qwen4-35B-A3B)**: 
- Primary conversational "brain" for voice calls
- Maintained in GPU always for <62ms latency
- Handles natural language understanding
- Decides whether to answer from knowledge or call tools

**Inkling (Inkling 2 Mini 26.4B/3.4B MoE)**:
- Alternative/swappable model (can replace SparkQwen if needed)
- Faster inference (42-44 tok/s vs 62 tok/s) for latency-critical scenarios
- Can run simultaneously with SparkQwen if VRAM permits
- Both support identical tool calling interface

### Key Constraints
1. **Real-time hard RT**: <30 ms barge-in, 0 audio underruns, 25 fps video
2. **Token streaming**: Token-by-token SSE for natural voice
3. **Instant cancellation**: User interrupt = mid-token abort + gesture
4. **Single CUDA context**: One glitter process, all models co-resident
5. **Stateless relay**: Gateway talks to external runtime (Enntity), doesn't own identity
6. **No harness overhead**: Hermes, Foundry, etc. are too heavy for sub-second RT

---

## Option 1: **Glitter-Native Tool Calling in LLM Sparkles** ✅ RECOMMENDED

### Where & How

**Location**: `/workspace/glitter/sparkles/sparkqwen/` (primary) and `/workspace/glitter/sparkles/inkling/` (alternative)

**Core Insight**: Both SparkQwen and Inkling are full LLMs that can decide to call tools. Tool calling shouldn't be limited to Inkling—it should be available to whichever model is chosen as the "brain" for a given conversation.

**Integration Points**:

1. **Both Models Already Stream Tokens (SSE-ready)**:
   - SparkQwen (`sparkles/sparkqwen/`) - 62.3 tok/s
   - Inkling (`sparkles/inkling/`) - 42-44.3 tok/s
   - Both generate tokens continuously and can be interrupted
   - Both run in Glitter's single CUDA context with hard RT guarantee

2. **Tool Decision Logic** (Two approaches, both supported):
   
   **Approach A: Dynamic (Model-driven)**
   - Model learns to output `<tool_call>` XML tags when appropriate
   - During training/fine-tuning: model learns "if user asks time → generate tool_call"
   - Gateway sees: `"Let me check"` → `<tool_call>{"name":"get_time","args":{}}</tool_call>` → continues
   - Requires: Tokenizer has `<tool_call>` and `</tool_call>` as special tokens
   - Allows: Model decides freely whether to call tools or answer from pre-trained knowledge
   
   **Approach B: Schema-driven (Gateway hints)**
   - Gateway includes `tools` parameter in HTTP request: `{"tools": [{"name": "get_time", ...}]}`
   - Model system prompt includes: "Available tools: get_time, calculate, search. Use when needed."
   - Model learns: when `tools` param present → consider calling them
   - Allows: Gateway to disable tool calling per-request (e.g., security context)
   - Recommended for: Fine-tuning experiments, A/B testing tool vs non-tool generations

3. **Shared Tool Execution Layer** (new):
   - Single `ToolRegistry` + `ToolExecutor` in Glitter (C++)
   - Used by **both sparkqwen and inkling** sparkles
   - Located: `/workspace/glitter/src/tools/` (new directory)
   - Implements: `get_current_time()`, `calculate()`, `get_random_number()`
   - Extensible: Add more tools without recompiling sparkles

4. **Execution Path** (identical for both models):
   ```cpp
   // In sparkle_sparkqwen.cpp or sparkle_inkling.cpp:
   
   - Model generates tokens normally (SSE streaming)
   - When token stream contains <tool_call_start>:
       • Accumulate tokens into pending_tool_json
       • When complete (</tool_call_end>), validate & parse
       • Look up tool in registry
       • Execute tool (synchronous, <100ms timeout)
       • Format result as <tool_result> block
       • Inject into KV cache as next input tokens
   - Resume generation with tool result context
   - Gateway sees: continuous SSE stream with tool_calls deltas + text deltas
   - User hears: seamless voice (no pause)
   ```

5. **HTTP Endpoint** (unchanged API, new behavior):
   ```
   POST /v1/chat/completions
   Body: { 
       "model": "sparkqwen",    # or "inkling"
       "messages": [...], 
       "tools": [...],           # optional; if omitted, model won't call tools
       "tool_choice": "auto"     # auto (default), "none", or {"type":"function","function":{name}}
   }
   
   Response: SSE stream with:
   - Regular tokens (streamed word by word)
   - tool_calls JSON blocks (streamed as tokens)
   - tool_results when execution completes
   ```

### Model Selection Strategy

The gateway can route to either SparkQwen or Inkling based on:
- **Latency preference**: User select "low-latency mode" → Inkling
- **Capability requirement**: Some tasks may need Qwen's 35B capacity
- **Configuration**: Avatar config specifies preferred model
- **Fallback**: If SparkQwen OOM, switch to Inkling
- **Multi-model**: Both loaded simultaneously → gateway picks per-request

### Advantages
- ✅ **Zero gateway latency**: Tool execution happens inside Glitter
- ✅ **Hard RT guarantee**: Built-in scheduler already knows about tool latency
- ✅ **Token streaming**: Natural voice doesn't pause for tool calls
- ✅ **No new process**: One process, one CUDA context
- ✅ **Both models supported**: Tool calling works with SparkQwen (primary) and Inkling (alternative)
- ✅ **Reuses existing**: Both models already stream, already SSE-ready
- ✅ **Sparkle isolation**: Tool code loaded into sparkles on demand
- ✅ **Stateless**: Gateway remains a dumb relay
- ✅ **Model-agnostic**: Same tool execution layer for Qwen and Inkling
- ✅ **Flexible tool decision**: Both dynamic (model learns) and schema-driven (gateway hints) approaches work
- ✅ **Composable**: Can chain tools; results fed back to same LLM turn

### Disadvantages
- 🟡 **Requires C++**: Tool execution layer needs integration into sparkle code
- 🟡 **Fine-tuning dependency**: Model must be trained/fine-tuned to output tool_call format
- 🟡 **Built-in tools only** (Phase 1): Custom/external API tools need Phase 2 work
- 🟡 **Testing**: Need C++ test harness for tool execution

### Implementation Sketch

The tool execution layer is **shared by both sparkqwen and inkling**, located in a new Glitter library:

```cpp
// glitter/src/tools/tool_registry.hpp
struct Tool {
  std::string name;
  std::string description;
  std::map<std::string, ToolParam> parameters;
  std::function<Task<std::string>(const json&)> execute;
};

class ToolRegistry {
  std::map<std::string, Tool> tools;
  
  Task<std::string> execute_tool(const std::string& name, const json& args) {
    if (auto it = tools.find(name); it != tools.end()) {
      return it->second.execute(args);  // <100ms timeout enforced
    }
    return Task<std::string>::error("Unknown tool");
  }
};

// In sparkle_sparkqwen.cpp or sparkle_inkling.cpp token generation loop:
if (is_tool_call_trigger(last_token)) {
  json tool_call = accumulate_tokens_as_json();
  std::string result = co_await global_tool_registry.execute_tool(
    tool_call.name, tool_call.arguments
  );
  inject_tool_result_into_kv_cache(result);
  continue_generation_from_updated_state();
}
```

### Key Assumption: Model Support

For this to work, the LLM (whether SparkQwen or Inkling) must be **trained or fine-tuned** to:
1. Recognize when a tool is needed (dynamic decision logic)
2. Output structured `<tool_call>` XML/JSON blocks
3. Continue generation after `<tool_result>` context is injected

**Current Status**: Inkling has been shown to support tool calls + SSE. SparkQwen may need fine-tuning or system prompt adjustment.

---

## Option 2: **Gateway-Level Tool Interception (Hybrid)**

### Where & How

**Location**: `/workspace/sparklive/bridge/adapters.py` - extend `OpenAISSEAdapter`

**Integration Points**:
1. Create new **`OpenAIToolCallAdapter`** (extends OpenAISSEAdapter)
   - Same SSE streaming as parent
   - Parse `tool_calls` from response body (wait for full stop-reason)
   - Intercept tool_calls, execute locally
   - Re-inject tool results back to model
   - Continue streaming

2. Tool execution stays in Python (easier testing):
   ```python
   class OpenAIToolCallAdapter(OpenAISSEAdapter):
       def __init__(self, url, model, tools=None):
           super().__init__(url, model)
           self.tools = tools or []
           self.tool_registry = {t['name']: t for t in tools}
       
       async def stream_turn(self, user_text, *, tools=None, ...):
           # First pass: stream tokens looking for tool_calls
           tool_calls_pending = []
           async for event in super().stream_turn(user_text, ...):
               yield event
               if event.kind == "tool_call":
                   tool_calls_pending.append(event.meta)
           
           # Execute tools
           for tool_call in tool_calls_pending:
               result = await self.execute_tool(tool_call)
               # Re-call model with tool_result in messages
               async for event in super().stream_turn(
                   user_text, 
                   history=[..., {"role": "assistant", "tool_calls": tool_calls_pending}, 
                            {"role": "user", "tool_results": [result]}],
                   ...
               ):
                   yield event
   ```

3. Tools defined per avatar (minds.py):
   ```python
   AVATAR_TOOLS = {
       "search": {"name": "search", "description": "Search the web", "schema": {...}},
       "weather": {"name": "weather", ...},
   }
   ```

### Advantages
- ✅ **Pure Python**: Easy to write, test, modify tools
- ✅ **Provider agnostic**: Works with OpenAI, Anthropic, OpenRouter (all support tool_calls)
- ✅ **Avatar-scoped**: Different avatars can have different tools
- ✅ **SDK-friendly**: Drop-in replacement for existing adapters
- ✅ **External APIs**: Can call real weather, search, database, etc.

### Disadvantages
- 🔴 **RT trade-off**: Tool execution adds latency (brief pause in voice)
- 🔴 **Re-calls model**: Each tool execution = fresh API call (cost + delay)
- 🔴 **Buffering**: Must wait for full tool_calls JSON before streaming can resume
- 🔴 **No hard RT**: Gateway-level execution can violate <30 ms barge-in
- 🔴 **Stateless relay broken**: Gateway now owns tool state/execution

### Best For
- External tools (weather API, database, web search)
- Slower LLMs where tool latency is acceptable
- Local development (Python easier to iterate)

---

## Option 3: **Enntity Runtime Tool Calling (Identity-Aware)**

### Where & How

**Location**: `/workspace/sparklive/bridge/enntity_runtime.py` + Enntity Runtime remote

**Integration Points**:
1. Extend **`EnntityRuntimeAdapter`** to relay tool_calls:
   - Runtime sends `tool_calls` in response (ACP protocol)
   - Gateway intercepts, executes or passes to caller
   - Results sent back to runtime for continuation

2. ACP protocol extension:
   ```json
   // Runtime → Gateway
   {"jsonrpc": "2.0", "method": "avatar/tool_call", "params": {"name": "...", "arguments": {...}}}
   
   // Gateway → Runtime (after tool execution)
   {"jsonrpc": "2.0", "method": "avatar/tool_result", "params": {"result": "..."}}
   ```

3. Tools own identity:
   - Enntity Runtime has session/memory/persona
   - Tools have context ("weather for my location", "search my calendar")
   - Runtime decides tool use, gateway executes

### Advantages
- ✅ **Stateful**: Runtime owns identity; tools use it
- ✅ **Private**: Runtime is external; gateway still stateless
- ✅ **Composable**: Runtime can orchestrate multi-step tool chains
- ✅ **Audio-aware**: Runtime knows voice tone, can use that in tool calls

### Disadvantages
- 🔴 **External process**: Runtime is a separate deployed service
- 🔴 **Network latency**: ACP over stdio/WS adds delay
- 🔴 **RT brittle**: Runtime tool calls can violate <30 ms barge-in
- 🔴 **Complexity**: New ACP message types, protocol versioning

### Best For
- When identity/memory is critical
- Multi-turn stateful conversations
- Enterprise: Enntity Runtime already deployed as corporate service

---

## Option 4: **Sparkle-based Tool Library (Generic)**

### Where & How

**Location**: `/workspace/glitter/sparkles/tools/` (new sparkle plugin)

**Concept**: Decouple tool execution from any single LLM:
- Tools compiled into their own sparkle (`libglitter_sparkle_tools.so`)
- Any LLM (Inkling, Sparkqwen) can call tools via shared interface
- Tools are loaded on-demand, never loaded if not used

### Implementation
```cpp
// sparkles/tools/tool_handler.hpp
class ToolExecutor {
  struct ToolResult {
    std::string status;    // ok, error, timeout
    std::string output;
    int64_t duration_ms;
  };
  
  Task<ToolResult> execute(const std::string& tool_name, const json& args);
};

// In any sparkle (inkling, sparkqwen):
tool_result = co_await global_tool_executor.execute(tool_name, args);
```

### Advantages
- ✅ **LLM-agnostic**: Any model can use tools
- ✅ **Shared library**: Tool code not duplicated per sparkle
- ✅ **Sparkle isolation**: Tools only loaded if actually used
- ✅ **Composable**: LLMs decide when/how to use tools

### Disadvantages
- 🔴 **Complexity**: New IPC layer between sparkles
- 🔴 **C++ only**: Tool implementation must be C++
- 🔴 **Testing harder**: Multi-sparkle interaction tests

---

## Recommendation: **Option 1 (Glitter Native) + Gateway-Level Fallback**

### Hybrid Approach (Updated)

**Key Change**: Tool calling is now **model-agnostic**—both SparkQwen (primary brain) and Inkling can support it.

1. **Primary Path: SparkQwen with Native Tool Calling**
   - Use **SparkQwen 35B** as the main brain (as you said)
   - Requires: Fine-tuning or system prompt to teach tool calling format
   - Execution: Tools run native in Glitter sparkle_sparkqwen.cpp
   - Benefit: 62.3 tok/s, full 35B reasoning capacity + tools in one model
   - Latency: <100ms tool execution + result injection (hidden by token streaming)

2. **Alternative Path: Inkling for Lower-Latency Scenarios**
   - Use **Inkling** when latency is critical or SparkQwen is saturated
   - Already demonstrated to support tool calls + SSE (per glitter README)
   - 42-44 tok/s (slightly slower, but sufficient for many conversations)
   - Both models can be loaded simultaneously (35.2 GiB total + 85 GiB free headroom)

3. **Fallback Path: Gateway-Level for Cloud Models**
   - For avatars using OpenAI/Anthropic/Groq
   - Gateway intercepts tool_calls, executes, re-calls model
   - Acceptable latency trade-off for external providers

### Why This Matters

**Previous assumption**: Inkling was the only option for tools.
**Reality**: 
- SparkQwen is the actual primary model you're using
- Both SparkQwen and Inkling can support tool calling with proper training
- Tool execution layer should be **shared** between both models, not Inkling-specific
- Gateway can route to either model based on use case

### Implementation Order

1. **Phase 1: Shared Tool Foundation (C++)**
   - Create `/workspace/glitter/src/tools/tool_registry.hpp` and `.cpp`
   - Define `Tool`, `ToolRegistry`, `ToolExecutor` classes
   - Implement 3 built-in tools: `get_current_time`, `calculate`, `get_random_number`
   - Add unit tests: tool registration, execution, timeout handling
   - **Key**: Make this layer accessible to **both sparkqwen and inkling** sparkles

2. **Phase 1b: Integrate Tool Execution into LLM Sparkles**
   - **For SparkQwen** (`sparkles/sparkqwen/sparkle_sparkqwen.cpp`):
     - Hook token generation loop to detect tool_call patterns
     - Accumulate tokens into JSON when pattern detected
     - Call `global_tool_registry.execute_tool()`
     - Inject results to KV cache, resume generation
   - **For Inkling** (`sparkles/inkling/sparkle_inkling.cpp`):
     - Same flow (reuse tool execution layer)
     - Already demonstrated working, so this is validation
   - Test: Both models generate tool_calls and execute correctly

2. **Phase 2: HTTP Endpoint & Streaming**
   - Extend `/v1/chat/completions` to accept `tools` parameter
   - SSE response includes `tool_calls` deltas (OpenAI format)
   - Stream tool results back to client in same SSE stream
   - Benchmark: Verify <30ms barge-in still met with tool execution

3. **Phase 3: Gateway Integration**
   - Update `adapters.py`: recognize tool_calls in Glitter responses
   - Forward tool_calls to SDK/client (no re-calling needed; just relay)
   - Add `mind_config.tools` field to specify available tools per avatar
   - Test: End-to-end conversation with tool use

4. **Phase 4: Gateway Fallback for External Providers**
   - Build `OpenAIToolCallAdapter` for cloud models (OpenAI, Anthropic, etc.)
   - Intercept tool_calls, execute locally, re-call model
   - Accept higher latency for external providers (100-500ms)

5. **Phase 5: Advanced Features**
   - Multi-step tool chains (tool calls another tool)
   - Tool error handling & graceful degradation
   - Telemetry: tool execution latency, success rates
   - Avatar-specific tool overrides

---

## File Structure Overview

```
sparklive/
├── bridge/
│   ├── adapters.py               [Add: tool_calls recognition, forwarding]
│   ├── minds.py                  [Add: tools: [] field per mind config]
│   ├── call_session.py           [Modify: forward tool_calls to embodiment]
│   └── embodiment.py             [Modify: gesture during tool execution]
│
├── sdk/python/sparklive/
│   └── client.py                 [Add: tool definition helpers]
│
└── tests/
    └── test_tool_calling.py      [New: end-to-end tool test]

glitter/
├── src/
│   └── tools/                    [NEW DIRECTORY]
│       ├── tool_registry.hpp     [New: tool struct + registry + executor]
│       └── tool_registry.cpp     [New: built-in tool implementations]
│
├── sparkles/sparkqwen/
│   └── sparkle_sparkqwen.cpp     [Modify: integrate tool execution loop]
│
├── sparkles/inkling/
│   └── sparkle_inkling.cpp       [Modify: integrate tool execution loop]
│
└── tests/
    ├── test_tool_registry.cpp    [New: tool registry unit tests]
    ├── test_sparkqwen_tools.cpp  [New: sparkqwen tool execution]
    └── test_inkling_tools.cpp    [New: inkling tool execution (validation)]
```

**Key change**: Tool registry is now in `src/tools/` (shared), not in a single sparkle. Both `sparkqwen` and `inkling` sparkles link against it and call the same executor.

---

## API Contracts (No External Changes)

### Glitter `/v1/chat/completions` (Extended)
```json
Request:
{
  "model": "inkling",
  "messages": [...],
  "tools": [
    {
      "type": "function",
      "function": {
        "name": "weather",
        "description": "Get current weather",
        "parameters": {
          "type": "object",
          "properties": {"location": {"type": "string"}},
          "required": ["location"]
        }
      }
    }
  ],
  "tool_choice": "auto"
}

Response (SSE): 
data: {"choices": [{"delta": {"content": "token"}}]}
...
data: {"choices": [{"delta": {"tool_calls": [{"name": "weather", "arguments": "{\"location\": ...}"}]}}]}
...
```

### Gateway `/ws/agent` (Unchanged)
- Existing protocol; tool_calls just forward through as-is

### Mind Configuration (minds.py)
```python
{
  "id": "inkling-with-tools",
  "label": "Inkling (with tools)",
  "kind": "local-glitter",
  "model": "inkling",
  "tools": [
    {"name": "weather", "description": "..."},
    {"name": "search", "description": "..."}
  ]
}
```

---

## Success Criteria

1. ✅ Inkling can execute tool calls without breaking <30 ms barge-in
2. ✅ Tool results appear in avatar speech naturally (no pause)
3. ✅ Token streaming continues during tool execution
4. ✅ Gateway remains stateless (no tool state)
5. ✅ Works with both Glitter-native and external providers
6. ✅ No new harness dependencies (no Hermes, Foundry, etc.)

---

## Risks & Mitigations

| Risk | Mitigation |
|------|-----------|
| Tool execution breaks RT | Use Glitter scheduler; timeout tool calls at 100ms |
| Token streaming pauses | Buffer tool results; don't re-call model |
| Inkling doesn't output valid JSON | Fallback to no-tool continuation; log invalid attempts |
| Glitter JSON parsing overhead | Pre-compile Inkling with tool trigger tokens hardcoded |
| Tools need external APIs | Gateway adapter handles; Glitter limited to internal ops |
| Model selection complexity | Default Inkling for tools; keep Sparkqwen tool-free |

