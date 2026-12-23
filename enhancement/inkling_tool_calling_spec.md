# Glitter Inkling Native Tool Calling - Technical Specification

## Executive Summary

Implement tool calling **inside the Inkling Sparkle** (`libglitter_sparkle_inkling.so`) by:
1. Detecting tool_call JSON blocks in token stream
2. Parsing and executing tools inline
3. Injecting results back to KV cache for continuation
4. Maintaining hard real-time guarantees via Glitter scheduler

**Result**: Voice avatar can seamlessly call tools (weather, search, calculator) without pausing speech or breaking <30 ms barge-in.

---

## 1. Tool Registry Design

### 1.1 Tool Manifest (JSON)
Bundled in sparkle pack; defines available tools:

```json
{
  "tools": [
    {
      "id": "time",
      "name": "get_current_time",
      "description": "Get the current time and date",
      "category": "system",
      "parameters": {
        "type": "object",
        "properties": {
          "timezone": {
            "type": "string",
            "description": "Timezone (e.g., 'America/New_York')",
            "default": "UTC"
          }
        },
        "required": []
      }
    },
    {
      "id": "weather",
      "name": "get_weather",
      "description": "Get current weather for a location",
      "category": "external",
      "parameters": {
        "type": "object",
        "properties": {
          "location": {
            "type": "string",
            "description": "City name or coordinates"
          }
        },
        "required": ["location"]
      }
    },
    {
      "id": "calc",
      "name": "calculate",
      "description": "Perform arithmetic operations",
      "category": "system",
      "parameters": {
        "type": "object",
        "properties": {
          "expression": {
            "type": "string",
            "description": "Math expression (e.g., '2 + 2 * 3')"
          }
        },
        "required": ["expression"]
      }
    }
  ]
}
```

### 1.2 C++ Structures

```cpp
// sparkles/inkling/tool_registry.hpp
#pragma once

#include <string>
#include <map>
#include <vector>
#include <functional>
#include <optional>
#include <memory>
#include <span>

namespace glitter::inkling {

struct ToolParam {
  std::string type;           // "string", "number", "boolean", etc.
  std::string description;
  std::vector<std::string> enum_values;
  std::string default_value;
  bool required = false;
};

struct ToolSchema {
  std::string id;
  std::string name;
  std::string description;
  std::string category;       // "system", "external", "user"
  std::map<std::string, ToolParam> parameters;
};

struct ToolCall {
  std::string id;             // Unique call ID (uuid or counter)
  std::string name;           // Tool name from manifest
  std::string arguments_json; // Raw JSON arguments
  int64_t start_token_index = -1;
  int64_t end_token_index = -1;
};

struct ToolResult {
  std::string id;             // Matches ToolCall::id
  std::string status;         // "success", "error", "timeout"
  std::string output;         // JSON string or plain text result
  int64_t duration_ms = 0;
  std::string error_message;
};

class ToolRegistry {
 public:
  // Load from JSON manifest
  static ToolRegistry from_json(std::string_view json_data);
  
  // Register at runtime
  void register_tool(
    const ToolSchema& schema,
    std::function<std::string(std::string_view args_json)> handler
  );
  
  // Check if tool exists
  bool has_tool(std::string_view name) const;
  
  // Get schema for a tool
  const ToolSchema* get_schema(std::string_view name) const;
  
  // List all available tools
  std::vector<const ToolSchema*> list_tools() const;
  
  // Convert to OpenAI-compatible format for API responses
  std::string to_openai_tools_json() const;
  
 private:
  std::map<std::string, ToolSchema> schemas_;
  std::map<std::string, std::function<std::string(std::string_view)>> handlers_;
};

} // namespace glitter::inkling
```

### 1.3 Tool Call Detection

**Approach**: Inkling generates structured tool_calls as JSON blocks; detect by pattern:

```cpp
// sparkles/inkling/tool_detector.hpp
class ToolCallDetector {
 private:
  enum State { IDLE, PARSING_JSON, COMPLETE };
  State state_ = IDLE;
  std::string pending_tokens_;
  size_t brace_depth_ = 0;
  
 public:
  struct Detection {
    bool is_tool_call = false;
    std::string json_str;
    bool is_complete = false;
  };
  
  // Feed each generated token; returns Detection when tool_call detected
  Detection feed_token(std::string_view token);
  
  // Reset for next turn
  void reset();
};
```

**Token Pattern** (trained into Inkling during fine-tune):
- Inkling learns to generate: `<tool_call>\n{"name": "...", "arguments": {...}}\n</tool_call>`
- Detector accumulates tokens until closing `</tool_call>`
- Triggers on `</tool_call>` or timeout (100ms)

---

## 2. Tool Execution Pipeline

### 2.1 Execution Loop (in Token Generation)

```cpp
// sparkles/inkling/sparkle_inkling.cpp - GenerateToken()

// Pseudo-code for token generation loop with tool support:

while (!context.is_cancelled() && tokens_generated < max_tokens) {
  Token next_token = model->next_token(kv_cache);
  
  // Stream token (voice)
  co_await event_loop->emit(TokenEvent{token: next_token});
  
  // Check for tool_call start
  auto detection = tool_detector_.feed_token(next_token);
  
  if (detection.is_complete) {
    // Parse tool_call JSON
    auto tool_call = parse_tool_call_json(detection.json_str);
    
    if (tool_call.has_value()) {
      // 1. Notify gateway that tool execution is pending
      co_await event_loop->emit(ToolStartEvent{name: tool_call->name});
      
      // 2. Execute tool (with timeout)
      auto result = co_await execute_tool_with_timeout(
        *tool_call,
        /*timeout_ms=*/100
      );
      
      // 3. Format as tool_result for injection
      std::string result_tokens = format_tool_result(tool_call->id, result);
      
      // 4. Inject into KV cache as next input
      std::vector<Token> result_toks = tokenize(result_tokens);
      co_await kv_cache.append_sequence(result_toks);
      
      // 5. Continue generation from updated KV
      tool_detector_.reset();
      continue;  // Loop again, generate from tool result
    }
  }
  
  tokens_generated++;
}
```

### 2.2 Tool Execution (Blocking but Time-Bounded)

```cpp
// sparkles/inkling/tool_executor.hpp
class ToolExecutor {
 public:
  struct ExecutionContext {
    int64_t timeout_ms = 100;
    bool allow_external = false;  // Restrict to built-in tools
    std::map<std::string, std::string> env;  // Tool-specific config
  };
  
  Task<ToolResult> execute(
    const ToolCall& call,
    const ToolRegistry& registry,
    const ExecutionContext& ctx
  );
  
 private:
  // Built-in tool implementations
  Task<ToolResult> execute_time_(const ToolCall& call);
  Task<ToolResult> execute_calc_(const ToolCall& call);
  Task<ToolResult> execute_weather_(const ToolCall& call);
  
  // External tool handler (network, database, etc.)
  Task<ToolResult> execute_external_(
    const ToolCall& call,
    const std::string& endpoint
  );
};
```

**Built-in Tools** (no external calls):
- `get_current_time` → system clock
- `calculate` → libmpc (safe arithmetic)
- `random_number` → CSPRNG

**External Tools** (network-aware):
- `get_weather` → HTTP to weather API (with credential from env/config)
- `search` → HTTP to search service
- `database_query` → TCP to local database

### 2.3 Result Injection Format

After tool executes, format result for Inkling to consume:

```
<tool_result>
{
  "tool_call_id": "call_123",
  "tool_name": "get_weather",
  "status": "success",
  "result": "Current weather in San Francisco: 72°F, sunny"
}
</tool_result>
```

This becomes tokens injected into KV cache; Inkling learns to parse and use.

---

## 3. HTTP API Extension

### 3.1 Glitter `/v1/chat/completions` - Tool Parameters

**Existing Behavior** (unchanged):
```json
{
  "model": "inkling",
  "messages": [{"role": "user", "content": "What's the weather?"}]
}
```

**With Tools** (new):
```json
{
  "model": "inkling",
  "messages": [{"role": "user", "content": "What's the weather in SF?"}],
  "tools": [
    {
      "type": "function",
      "function": {
        "name": "get_weather",
        "description": "Get current weather for a location",
        "parameters": {
          "type": "object",
          "properties": {
            "location": {"type": "string", "description": "City name"}
          },
          "required": ["location"]
        }
      }
    }
  ],
  "tool_choice": "auto"  // "auto", "none", or {"type": "function", "function": {"name": "..."}}
}
```

### 3.2 Response Behavior

SSE stream includes tool_calls as special delta blocks:

```
data: {"choices": [{"delta": {"content": "Let me check"}}]}

data: {"choices": [{"delta": {"tool_calls": [{"index": 0, "id": "call_1", "function": {"name": "get_weather", "arguments": "{\"location\": \"San Francisco\"}"}}]}}]}

data: {"choices": [{"delta": {"content": " the weather for you."}}]}

data: {"choices": [{"finish_reason": "tool_calls"}]}
```

### 3.3 Multi-Tool Calls

Inkling can emit multiple tool calls in one turn:

```
Inkling output:
"Let me get both the weather and time for you."
<tool_call>{"name": "get_weather", "arguments": {"location": "SF"}}</tool_call>
<tool_call>{"name": "get_current_time", "arguments": {}}</tool_call>
```

**Execution**: Parallel or sequential (configurable):
- **Parallel**: Execute all, wait for all results, inject all
- **Sequential**: Execute first, inject, generate, detect next, execute...

**Recommendation**: Sequential for voice (more natural narrative flow).

---

## 4. Gateway Integration

### 4.1 Adapter Recognition

SparkLive gateway detects tool_calls in SSE stream:

```python
# bridge/adapters.py
class OpenAISSEAdapter(BotAdapter):
    async def stream_turn(self, user_text, *, tools=None, ...):
        # Existing streaming logic
        async for event in self._stream_sse(...):
            # NEW: Detect tool_calls in delta
            if "tool_calls" in event:
                yield BotEvent(
                    kind="tool_call",
                    meta={
                        "tool_name": event["tool_calls"][0]["function"]["name"],
                        "tool_id": event["tool_calls"][0]["id"],
                        "arguments": event["tool_calls"][0]["function"]["arguments"]
                    }
                )
            else:
                yield BotEvent(kind="text_delta", text=event["content"])
```

### 4.2 Voice/Speech Handling

When tool_call event emitted:
1. **Continue streaming voice** (don't pause):
   ```
   Avatar: "Let me check... [slight hesitation/thinking sound]"
   ```

2. **Optional gesture**:
   ```python
   yield BotEvent(kind="direct", gesture="think")
   ```

3. **Tool executes** (happens in Glitter, transparent to gateway):
   - Gateway sees SSE stream continue naturally with text_delta events

4. **Result integrated**:
   - Avatar continues speech with tool result woven in

**Example**:
```
Input: "What's the weather?"

Voice output:
  "Let me check the weather for you... [think gesture]
   It's currently 72 degrees and sunny in San Francisco."
```

No pause; Glitter handles tool execution during token generation.

---

## 5. Real-Time Guarantees

### 5.1 Scheduler Integration

Glitter's `QuantumScheduler` already protects audio frames:

```cpp
// From glitter scheduler: hard-RT guard windows for audio
// Tool execution must NOT violate these windows

class ToolExecutor {
  Task<ToolResult> execute(...) {
    // 1. Check if inside audio guard window
    if (scheduler.is_in_audio_window()) {
      // Defer tool execution to safe window
      co_await scheduler.wait_safe_window();
    }
    
    // 2. Set execution deadline
    auto deadline = now() + 100ms;  // Max tool time
    
    // 3. Execute with timeout
    auto result = co_await timeout_at(
      execute_impl(...),
      deadline
    );
    
    // 4. If timeout, return error result
    if (!result) {
      return ToolResult{
        status: "timeout",
        error_message: "Tool took too long"
      };
    }
    
    return result;
  }
};
```

### 5.2 Barge-In Handling

User interrupt (`CANCEL_GRACE_S = 2.0s`):

```cpp
// Tool execution respects cancellation
bool cancelled = co_await cancel_event.wait_or_timeout(100ms);
if (cancelled) {
  // Abort tool execution, return partial result
  return ToolResult{status: "cancelled"};
}
```

### 5.3 KV Cache Consistency

Tool result injection must not corrupt KV cache:

```cpp
// Before injecting:
auto cache_state = kv_cache.checkpoint();

// Inject tool result tokens
auto ok = co_await kv_cache.append_sequence(result_tokens);

if (!ok) {
  // Restore to checkpoint, skip tool call
  kv_cache.restore(cache_state);
  return "";  // Resume generation without tool
}
```

---

## 6. Configuration & Deployment

### 6.1 Sparkle Pack Manifest

```json
{
  "sparkles": {
    "inkling": {
      "enabled": true,
      "options": {
        "tools_enabled": true,
        "max_tool_calls": 5,
        "tool_timeout_ms": 100,
        "external_tools_allowed": false
      },
      "tools_manifest": "inkling_tools.json"
    }
  }
}
```

### 6.2 Glitter CLI Option

```bash
glitter serve-presence \
  --bundle packs/sparklive-presence.json \
  --tools-enabled \
  --external-tools-allowed false
```

### 6.3 Gateway Configuration

```python
# minds.py - Avatar with tools
{
  "id": "avatar-with-tools",
  "label": "Avatar (Smart)",
  "kind": "local-glitter",
  "model": "inkling",
  "tools_enabled": True,
  "tools": [
    {"name": "get_weather", "description": "..."},
    {"name": "get_current_time", "description": "..."},
  ]
}
```

---

## 7. Error Handling & Fallback

### 7.1 JSON Parsing Failure

```cpp
auto tool_call = parse_tool_call_json(json_str);
if (!tool_call) {
  // Malformed JSON; skip and continue
  co_await event_loop->emit(ToolErrorEvent{
    error: "Invalid tool_call JSON"
  });
  continue;  // Resume generation without tool
}
```

### 7.2 Tool Not Found

```cpp
if (!registry.has_tool(tool_call->name)) {
  co_await event_loop->emit(ToolErrorEvent{
    error: "Unknown tool: " + tool_call->name
  });
  
  // Inject error message; Inkling handles gracefully
  std::string error_tokens = format_tool_error(tool_call->id, "Tool not found");
  co_await kv_cache.append_sequence(tokenize(error_tokens));
}
```

### 7.3 Tool Timeout

```cpp
auto result = co_await timeout_at(
  execute_impl(...),
  deadline
);

if (!result) {
  return ToolResult{
    status: "timeout",
    error_message: "Tool execution exceeded 100ms"
  };
}
```

---

## 8. Testing Strategy

### 8.1 Unit Tests (C++)

```cpp
// tests/test_inkling_tools.cpp

TEST(ToolRegistry, LoadFromJson) {
  auto registry = ToolRegistry::from_json(SAMPLE_MANIFEST_JSON);
  ASSERT_TRUE(registry.has_tool("get_weather"));
  auto schema = registry.get_schema("get_weather");
  ASSERT_NE(schema, nullptr);
}

TEST(ToolCallDetector, ParseSimpleToolCall) {
  ToolCallDetector detector;
  auto result = detector.feed_token("</tool_call>");
  ASSERT_TRUE(result.is_complete);
}

TEST(ToolExecutor, ExecuteBuiltinTime) {
  ToolExecutor executor;
  ToolCall call{name: "get_current_time", arguments_json: "{}"};
  auto result = co_await executor.execute(call, registry, ctx);
  ASSERT_EQ(result.status, "success");
  ASSERT_TRUE(result.output.find("20") != std::string::npos);  // Year
}

TEST(ToolExecutor, TimeoutOnSlowTool) {
  ToolExecutor executor;
  ToolCall call{...};
  ExecutionContext ctx{timeout_ms: 10};
  auto result = co_await executor.execute(call, registry, ctx);
  ASSERT_EQ(result.status, "timeout");
}

TEST(KvCacheInjection, ToolResultStaysConsistent) {
  // Verify KV cache checkpoint/restore on failure
}
```

### 8.2 Integration Tests (Python)

```python
# tests/test_tool_calling.py

@pytest.mark.asyncio
async def test_weather_tool_call_end_to_end():
    adapter = OpenAISSEAdapter(
        url="http://localhost:8791",
        model="inkling",
        tools=[{"name": "get_weather", "description": "..."}]
    )
    
    events = []
    async for event in adapter.stream_turn("What's the weather in SF?"):
        events.append(event)
    
    # Check that tool_call event emitted
    tool_calls = [e for e in events if e.kind == "tool_call"]
    assert len(tool_calls) > 0
    assert tool_calls[0].meta["tool_name"] == "get_weather"
    
    # Check that voice output continues naturally
    text_events = [e for e in events if e.kind == "text_delta"]
    assert len(text_events) > 0

@pytest.mark.asyncio
async def test_multiple_tool_calls():
    # Test sequential execution of multiple tool calls
    pass

@pytest.mark.asyncio
async def test_tool_timeout_graceful():
    # Verify timeout is handled gracefully
    pass

@pytest.mark.asyncio
async def test_malformed_tool_json_skip():
    # Verify malformed JSON doesn't crash
    pass
```

### 8.3 Benchmark

```bash
# Measure end-to-end latency with tools

# Control (no tools):
glitter serve-presence --bundle packs/base.json
# Measure: "What is 2+2?" response latency

# With tools:
glitter serve-presence --bundle packs/with-tools.json
# Measure: "What is 2+2?" response latency (should be ~100ms slower due to tool)

# Target: <30ms additional latency for tool execution
```

---

## 9. Phased Rollout

### Phase 1: Proof of Concept (Week 1–2)
- [ ] Implement ToolRegistry + ToolSchema
- [ ] Add ToolCallDetector
- [ ] Implement 2–3 built-in tools (time, calc, mock_weather)
- [ ] Unit tests
- [ ] Manual testing on GB10

### Phase 2: Glitter Integration (Week 2–3)
- [ ] Wire tool execution into token generation loop
- [ ] Add `/v1/chat/completions?tools=` parameter
- [ ] SSE response includes `tool_calls` deltas
- [ ] Integration tests

### Phase 3: Gateway Integration (Week 3–4)
- [ ] Update adapters to recognize tool_calls
- [ ] Add gesture/thinking behavior during tool exec
- [ ] Python SDK tool definition helpers
- [ ] E2E tests with voice

### Phase 4: Production Hardening (Week 4–5)
- [ ] Error handling + fallback
- [ ] Tool timeout tuning
- [ ] Performance profiling (audio underruns, latency)
- [ ] Documentation

---

## 10. Success Metrics

| Metric | Target |
|--------|--------|
| Tool execution latency | <100ms (99th percentile) |
| Audio underruns with tools | 0 (maintained) |
| Barge-in latency | <30ms (maintained) |
| Tool success rate (built-ins) | ≥99% |
| Tool JSON parse success | ≥98% |
| Token streaming continuity | No pauses (voice sounds natural) |
| Test coverage | ≥85% (C++ + Python) |

---

## References

- **Glitter scheduler**: `/workspace/glitter/src/scheduler.cpp`
- **Inkling sparkle**: `/workspace/glitter/sparkles/inkling/`
- **OpenAI tool_calls spec**: https://platform.openai.com/docs/guides/function-calling
- **SparkLive adapters**: `/workspace/sparklive/bridge/adapters.py`
