# Example Flow: Time Tool

## Concrete Walkthrough

**User asks**: "What is the time?"

### Step 1: Request to Glitter

```
POST /v1/chat/completions
{
  "model": "inkling",
  "messages": [
    {"role": "user", "content": "What is the time?"}
  ],
  "tools": [
    {
      "type": "function",
      "function": {
        "name": "get_current_time",
        "description": "Get the current time",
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
      }
    }
  ],
  "tool_choice": "auto"
}
```

---

### Step 2: Inkling Token Generation Loop (Glitter/C++)

```cpp
// Pseudo-code: sparkles/inkling/sparkle_inkling.cpp

while (!context.is_cancelled() && tokens_generated < max_tokens) {
  
  // Iteration 1: Generate "Let"
  token = inkling.next_token(kv_cache);  // "Let"
  emit_to_sse("Let");                    // → voice starts
  tool_detector.feed_token("Let");       // Not tool_call
  
  // Iteration 2: Generate " me"
  token = inkling.next_token(kv_cache);  // " me"
  emit_to_sse(" me");                    // → voice continues
  tool_detector.feed_token(" me");       // Not tool_call
  
  // Iteration 3: Generate " check"
  token = inkling.next_token(kv_cache);  // " check"
  emit_to_sse(" check");                 // → voice continues
  tool_detector.feed_token(" check");    // Not tool_call
  
  // Iteration 4-6: Generate "<", "tool_call", ">"
  token = inkling.next_token(kv_cache);  // "<"
  emit_to_sse("<");
  detection = tool_detector.feed_token("<");
  if (detection.is_tool_call_start) {
    // Switch to accumulating JSON
  }
  
  // Iterations 7+: Accumulate JSON tokens
  tokens = ["{", "\"", "name", "\"", ":", "\"", "get_current_time", "\"", ...]
  
  for (auto tok : tokens) {
    token = inkling.next_token(kv_cache);
    // Emit to SSE but mark as "tool_call_pending" (not spoken)
    emit_to_sse(tok);  // SSE sees: tool_calls delta
    
    detection = tool_detector.feed_token(tok);
    
    if (detection.is_complete) {
      // ✅ TOOL CALL COMPLETE
      std::string json_str = detection.json_str;
      // ✅ json_str = {"name": "get_current_time", "arguments": {}}
      
      break;  // Exit token loop
    }
  }
  
  // ✅ Execute Tool
  auto tool_call = parse_tool_call_json(json_str);
  // ✅ tool_call.name = "get_current_time"
  // ✅ tool_call.arguments = "{}"
  
  auto result = co_await tool_executor.execute(tool_call, /*timeout_ms=*/100);
  // ✅ ToolExecutor detects built-in tool
  // ✅ Calls: std::chrono::system_clock::now()
  // ✅ Returns: ToolResult{
  //      status: "success",
  //      output: "5:30 PM"
  //    }
  
  emit_to_sse(ToolStartEvent{name: "get_current_time"});  // Log in SSE
  
  // ✅ Format Result
  std::string result_str = R"(
<tool_result>
{
  "tool_call_id": "call_123",
  "tool_name": "get_current_time",
  "status": "success",
  "result": "5:30 PM"
}
</tool_result>
)";
  
  // ✅ Tokenize & Inject to KV Cache
  auto result_tokens = tokenize(result_str);
  // ✅ result_tokens = ["<", "tool_result", ">", "{", ...tokens for JSON..., "}", "</", "tool_result", ">"]
  
  co_await kv_cache.append_sequence(result_tokens);
  
  // ✅ Reset Detector & Continue Generation
  tool_detector.reset();
  
  // Back to loop, Inkling generates from updated KV cache
  // The KV cache now has: 
  //   [user input] [model response so far] [tool_result]
  
  // Iteration N: Generate "It"
  token = inkling.next_token(kv_cache);  // "It"
  emit_to_sse("It");
  tool_detector.feed_token("It");
  
  // Iteration N+1: Generate " is"
  token = inkling.next_token(kv_cache);  // " is"
  emit_to_sse(" is");
  tool_detector.feed_token(" is");
  
  // Iteration N+2: Generate " five"
  token = inkling.next_token(kv_cache);  // " five"
  emit_to_sse(" five");
  tool_detector.feed_token(" five");
  
  // Iteration N+3: Generate " thirty"
  token = inkling.next_token(kv_cache);  // " thirty"
  emit_to_sse(" thirty");
  tool_detector.feed_token(" thirty");
  
  // Iteration N+4: Generate " pm"
  token = inkling.next_token(kv_cache);  // " pm"
  emit_to_sse(" pm");
  tool_detector.feed_token(" pm");
  
  // Iteration N+5: Generate "." (stop token)
  token = inkling.next_token(kv_cache);  // "."
  emit_to_sse(".");
  tokens_generated++;
  
  // Loop ends (stop token or max_tokens reached)
  break;
}
```

---

### Step 3: SSE Stream (What Gateway Sees)

```
data: {"choices": [{"delta": {"content": "Let"}}]}
data: {"choices": [{"delta": {"content": " me"}}]}
data: {"choices": [{"delta": {"content": " check"}}]}
data: {"choices": [{"delta": {"tool_calls": [{"index": 0, "id": "call_123", "function": {"name": "get_current_time", "arguments": "{}"}}]}}]}
data: {"choices": [{"delta": {"content": "It"}}]}
data: {"choices": [{"delta": {"content": " is"}}]}
data: {"choices": [{"delta": {"content": " five"}}]}
data: {"choices": [{"delta": {"content": " thirty"}}]}
data: {"choices": [{"delta": {"content": " pm"}}]}
data: {"choices": [{"delta": {"content": "."}}]}
data: {"choices": [{"finish_reason": "stop"}]}
```

---

### Step 4: Gateway Processing (Python)

```python
# bridge/adapters.py

class OpenAISSEAdapter(BotAdapter):
    async def stream_turn(self, user_text, *, tools=None, ...):
        
        async for event in self._stream_sse(...):
            # Event 1-3: Text deltas → voice
            if event["choices"][0].get("delta", {}).get("content"):
                yield BotEvent(
                    kind="text_delta",
                    text=event["choices"][0]["delta"]["content"]
                )
                # Voice outputs: "Let me check"
            
            # Event 4: Tool call detected → gesture
            if event["choices"][0].get("delta", {}).get("tool_calls"):
                tool_call = event["choices"][0]["delta"]["tool_calls"][0]
                yield BotEvent(
                    kind="tool_call",
                    meta={
                        "tool_name": tool_call["function"]["name"],
                        "tool_id": tool_call["id"],
                        "arguments": tool_call["function"]["arguments"]
                    }
                )
                # Gesture: avatar shows "thinking" expression (optional)
                yield BotEvent(
                    kind="direct",
                    gesture="think",
                    meta={"reason": "tool executing"}
                )
            
            # Events 5-11: Text deltas → voice continues
            if event["choices"][0].get("delta", {}).get("content"):
                yield BotEvent(
                    kind="text_delta",
                    text=event["choices"][0]["delta"]["content"]
                )
                # Voice continues: "It is five thirty pm."
```

---

### Step 5: Voice Output (Client Hears)

```
Timeline:
─────────

t=0ms:     User speaks: "What is the time?"
t=50ms:    Voice starts: "Let me check"
t=80ms:    Tool executes in Glitter (syscall: std::chrono)
           [Inaudible; hidden by voice streaming]
t=180ms:   Voice continues: "It is five thirty pm."
t=400ms:   Voice finishes

User Experience:
────────────────
Avatar speaks naturally in one flow:
  "Let me check... It is five thirty pm."
  
No pause. No visible/audible tool execution.
Avatar seems to already know (or instantly computed) the answer.
```

---

## Data Structure Walkthrough

### Request (Tool Definition)

```python
tools = [
    {
        "type": "function",
        "function": {
            "name": "get_current_time",
            "description": "Get the current time",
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
        }
    }
]
```

### Tool Registry (C++)

```cpp
// sparkles/inkling/tools.json (bundled in sparkle pack)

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
    }
  ]
}
```

```cpp
// C++ ToolCall after parsing

ToolCall {
  id: "call_123",
  name: "get_current_time",
  arguments_json: "{}",  // No args, uses default
  start_token_index: 42,
  end_token_index: 67
}
```

### Tool Execution

```cpp
// ToolExecutor::execute(ToolCall, registry, ctx)

auto schema = registry.get_schema("get_current_time");
// ✅ Found in registry

// Execute built-in tool
auto result = execute_time_({});
// ✅ Calls: std::chrono::system_clock::now()
// ✅ Returns: "5:30 PM" (formatted)

ToolResult {
  id: "call_123",
  status: "success",
  output: "5:30 PM",
  duration_ms: 2
}
```

### Result Formatting

```cpp
// Format as JSON for injection

std::string result_json = R"({
  "tool_call_id": "call_123",
  "tool_name": "get_current_time",
  "status": "success",
  "result": "5:30 PM"
})";

std::string injection_str = fmt::format(
  "<tool_result>\n{}\n</tool_result>",
  result_json
);

// ✅ injection_str = 
// <tool_result>
// {
//   "tool_call_id": "call_123",
//   "tool_name": "get_current_time",
//   "status": "success",
//   "result": "5:30 PM"
// }
// </tool_result>
```

### KV Cache State

```
Before Tool Execution:
─────────────────────
[token 0]   [token 1]   [token 2]   ...
user_msg    "What is"   "the time?" ... model_resp "Let me" "check" "<tool_call>" "{" ...

After Tool Execution (Injected):
────────────────────────────────
[token 0]   [token 1]   [token 2]   ...
user_msg    "What is"   "the time?" ... model_resp "Let me" "check" "<tool_call>" "{" ...
                                                     [previously generated]
                                                     [now have tool result injected]
                                                     "<tool_result>" "{" ... "}" "</tool_result>"
                                                     [KV cache continues from here]

Next Generation:
────────────────
Inkling sees: [all previous context] + [tool_result JSON block]
Learns: "Oh, the user asked the time, I called the tool, got 5:30 PM"
Generates: "It is five thirty pm."
```

---

## Success Criteria Met ✅

| Criterion | Status | Evidence |
|-----------|--------|----------|
| **Tool triggered by user question** | ✅ | Inkling generates tool_call in response to "What is the time?" |
| **Tool executed** | ✅ | ToolExecutor.execute() calls get_current_time() |
| **Result injected back** | ✅ | Result formatted and appended to KV cache |
| **AI responds with tool result** | ✅ | Inkling continues: "It is five thirty pm." |
| **Voice is continuous** | ✅ | No pause; "Let me check... It is five thirty pm." sounds natural |
| **No external harness needed** | ✅ | All execution in Glitter/Inkling sparkle (C++) |
| **Hard RT maintained** | ✅ | Syscall completes in 2ms; well within 100ms budget |
| **Audio underruns prevented** | ✅ | Scheduler protects audio frames |

---

## Alternative Examples

### Example 2: Multiple Tools

User: "What time is it and what's the weather?"

```
Inkling generates:
  "Let me check both for you."
  <tool_call>{"name": "get_current_time", "arguments": {}}</tool_call>
  <tool_call>{"name": "get_weather", "arguments": {"location": "current"}}</tool_call>

Execution (sequential):
  1. get_current_time() → "5:30 PM"
  2. get_weather("current") → "72°F, sunny"

Injection:
  <tool_result>{"result": "5:30 PM"}</tool_result>
  <tool_result>{"result": "72°F, sunny"}</tool_result>

Continuation:
  "It's 5:30 PM and 72 degrees and sunny."
```

### Example 3: Tool Failure (Graceful)

User: "What's the weather on Mars?"

```
Inkling generates:
  <tool_call>{"name": "get_weather", "arguments": {"location": "Mars"}}</tool_call>

Execution:
  get_weather("Mars") → ERROR (location not found)

ToolResult:
  {
    "status": "error",
    "error_message": "Location 'Mars' not found"
  }

Injection:
  <tool_result>
  {
    "status": "error",
    "error_message": "Location 'Mars' not found"
  }
  </tool_result>

Continuation:
  Inkling learns there was an error, responds:
  "I'm sorry, I can't get weather data for Mars. It's not in my database."
```

### Example 4: Tool Timeout

User: "What's the weather?" (but API is slow)

```
Execution:
  get_weather("current location") → 150ms (slow API)

Timeout Handler:
  After 100ms, scheduler cancels tool
  Returns: ToolResult{status: "timeout", error_message: "Tool took too long"}

ToolResult:
  {
    "status": "timeout",
    "error_message": "Tool took too long"
  }

Continuation:
  Inkling learns tool timed out, responds:
  "Sorry, I couldn't get the weather in time. Try again?"
```

---

## Key Points

1. ✅ **Yes, the design handles "What is the time?" → time tool → "It is five thirty pm."**

2. ✅ **Tool execution is transparent** - seamlessly integrated into token generation

3. ✅ **No pause in voice** - tool latency hidden by continuous SSE streaming

4. ✅ **Graceful errors** - tool fails → Inkling handles and responds naturally

5. ✅ **Maintains hard RT** - tool execution is time-bounded (100ms max)

6. ✅ **Stateless relay** - gateway never knows about tool execution (all in Glitter)

7. ✅ **OpenAI-compatible** - follows standard tool_calls format

---

## Implementation Checklist for Time Tool

### C++ (Phase 1)

- [ ] Add `get_current_time` to ToolExecutor
  ```cpp
  Task<ToolResult> execute_time_(const ToolCall& call) {
    auto now = std::chrono::system_clock::now();
    auto time_t = std::chrono::system_clock::to_time_t(now);
    auto tm = *std::localtime(&time_t);
    std::string result = fmt::format("{:02d}:{:02d} {}",
      tm.tm_hour % 12, tm.tm_min,
      tm.tm_hour >= 12 ? "PM" : "AM");
    return ToolResult{status: "success", output: result};
  }
  ```

- [ ] Register in ToolRegistry
  ```cpp
  registry.register_tool(
    ToolSchema{
      name: "get_current_time",
      description: "Get current time",
      parameters: {...}
    },
    [](const json& args) { return execute_time_(args); }
  );
  ```

- [ ] Add to tools.json manifest

- [ ] Unit test: `test_time_tool.cpp`

### Python (Phase 3)

- [ ] Gateway adapter recognizes tool_calls in SSE

- [ ] E2E test: "What is the time?" → verify SSE includes tool_calls

- [ ] Voice test: Verify no pause, natural delivery

---

## Conclusion

**Yes, the design fully accommodates this flow.**

The time tool example is exactly the kind of simple, low-latency tool call the architecture is designed for. The entire flow happens within Glitter in real-time, the result is injected invisibly, and Inkling continues generating the response as if it knew it all along.

The user hears a seamless, natural response: "Let me check... It is five thirty pm." ✅
