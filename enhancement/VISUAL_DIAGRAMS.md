# Tool Calling Architecture - Visual Diagrams

## 1. High-Level System Flow

```
┌──────────────────────────────────────────────────────────────────────┐
│                        Voice/Video Input                             │
│                   "What's the weather in SF?"                        │
└────────────────────────────┬─────────────────────────────────────────┘
                             │
                             ▼
        ┌────────────────────────────────────────┐
        │   SparkLive WebRTC Gateway (Python)    │
        │  - VAD (voice activity detection)      │
        │  - STT (Parakeet: speech → text)       │
        │  - Mind selection (Inkling + tools)    │
        └────────────────────┬───────────────────┘
                             │
        ┌────────────────────▼───────────────────┐
        │  POST /v1/chat/completions?            │
        │  model=inkling                         │
        │  tools=[get_weather, ...]              │
        └────────────────────┬───────────────────┘
                             │
        ┌────────────────────▼───────────────────────────────────┐
        │      Glitter Engine (C++/CUDA Native)                 │
        │  ┌──────────────────────────────────────────────────┐ │
        │  │   Inkling Sparkle (26.4B/3.4B MoE LLM)          │ │
        │  │  ┌────────────────────────────────────────────┐ │ │
        │  │  │  Token Generation Loop:                    │ │ │
        │  │  │  1. Generate token                        │ │ │
        │  │  │  2. Stream to voice (SSE)                │ │ │
        │  │  │  3. Check: is_tool_call_trigger()?      │ │ │
        │  │  │  4. YES → ToolCallDetector               │ │ │
        │  │  │     → ToolExecutor                       │ │ │
        │  │  │     → Inject result to KV cache         │ │ │
        │  │  │  5. NO → Continue                        │ │ │
        │  │  └────────────────────────────────────────────┘ │ │
        │  └──────────────────────────────────────────────────┘ │
        │                                                       │
        │  ┌──────────────────────────────────────────────────┐ │
        │  │  Tool Execution (100ms max)                      │ │
        │  │  ┌──────────────┐  ┌──────────────┐             │ │
        │  │  │ get_time()   │  │ calculate()  │             │ │
        │  │  │ (syscall)    │  │ (safe math)  │             │ │
        │  │  └──────────────┘  └──────────────┘             │ │
        │  │  ┌──────────────┐  ┌──────────────┐             │ │
        │  │  │ get_weather()│  │ search()     │             │ │
        │  │  │ (HTTP API)   │  │ (HTTP API)   │             │ │
        │  │  └──────────────┘  └──────────────┘             │ │
        │  └──────────────────────────────────────────────────┘ │
        │                                                       │
        │  ┌──────────────────────────────────────────────────┐ │
        │  │  Drama 3 Sparkle (TTS) - 12ms/frame              │ │
        │  │  FlashHead Sparkle (Lip-sync) - 430ms/24f        │ │
        │  └──────────────────────────────────────────────────┘ │
        └────────────────────┬───────────────────────────────────┘
                             │
        ┌────────────────────▼───────────────────┐
        │  Response (SSE Stream):                │
        │  - Text tokens                        │
        │  - tool_calls JSON blocks             │
        │  - Audio stream (Drama 3)             │
        │  - Video frames (FlashHead)           │
        └────────────────────┬───────────────────┘
                             │
        ┌────────────────────▼───────────────────┐
        │  SparkLive Gateway (Python)           │
        │  - Detect tool_calls in SSE           │
        │  - Emit gesture ("think")             │
        │  - Forward audio/video to WebRTC      │
        └────────────────────┬───────────────────┘
                             │
        ┌────────────────────▼───────────────────┐
        │      Browser / Client                 │
        │  ┌─────────────────────────────────┐  │
        │  │  Avatar Video + Lip-sync         │  │
        │  │  "Let me check... it's 72°F"    │  │
        │  │  [Natural, no pause]            │  │
        │  └─────────────────────────────────┘  │
        └────────────────────────────────────────┘
```

---

## 2. Token Generation Loop (with Tool Calling)

```
                    ┌──────────────────────┐
                    │  Start Token Gen     │
                    │  (Inkling loaded)    │
                    └──────────┬───────────┘
                               │
                        ┌──────▼─────────┐
                        │ tokens_generated │
                        │   < max_tokens?  │
                        └────┬────────┬───┘
                             │        │
                        No   │        │  Yes
                             │        │
                             │        ▼
                             │    ┌────────────────────┐
                             │    │ Generate next_token│
                             │    │ from KV cache      │
                             │    └────────┬───────────┘
                             │             │
                             │             ▼
                             │    ┌────────────────────┐
                             │    │ Emit token (voice) │
                             │    │ → SSE delta        │
                             │    └────────┬───────────┘
                             │             │
                             │             ▼
                             │    ┌────────────────────────────┐
                             │    │ ToolCallDetector           │
                             │    │ .feed_token(next_token)    │
                             │    └────┬────────────────────────┘
                             │         │
                      ┌──────┘         └───┬────────┐
                      │                     │        │
                      │            Complete │        │ Idle
                      │            tool_call│        │
                      ▼                     ▼        │
            ┌──────────────────┐    ┌────────────┐  │
            │  Return          │    │  Continue  │  │
            │  (stream done)   │    │  generating│  │
            └──────────────────┘    └────────────┘  │
                      ▲                      │       │
                      │                      │       │
                      └──────────────────────┼───────┘
                                             │
                                    ┌────────▼──────────┐
                                    │ Parse tool_call   │
                                    │ JSON block        │
                                    └────────┬──────────┘
                                             │
                                    ┌────────▼────────────────┐
                                    │ ToolCall valid?         │
                                    └────┬────────────┬────────┘
                                         │            │
                                      Yes│            │No
                                         │            │
                              ┌──────────▼──┐    ┌────▼──────────┐
                              │ ToolExecutor│    │ Log error     │
                              │ .execute()  │    │ Continue gen  │
                              └──────┬──────┘    └────────────────┘
                                     │
                              ┌──────▼──────────────────┐
                              │ Format ToolResult      │
                              │ <tool_result>...</...> │
                              └──────┬──────────────────┘
                                     │
                              ┌──────▼──────────────────┐
                              │ Tokenize result_string │
                              │ result_toks[]          │
                              └──────┬──────────────────┘
                                     │
                              ┌──────▼──────────────────┐
                              │ KV Cache               │
                              │ .append_sequence(      │
                              │  result_toks)          │
                              └──────┬──────────────────┘
                                     │
                              ┌──────▼──────────────────┐
                              │ ToolDetector.reset()   │
                              │ Continue main loop     │
                              └──────┬──────────────────┘
                                     │
                                     └────────────────────────┐
                                                              │
                                                   (back to top)
```

---

## 3. Comparative Architecture: Options A vs B

```
                     OPTION A: Glitter Native
                     (Recommended Primary)

User Input
    │
    ▼
Gateway → Glitter /v1/chat/completions
    │       │ (Inkling)
    │       ├─ Generate tokens → emit to voice
    │       ├─ Detect tool_call in tokens
    │       ├─ Execute tool (100ms timeout)
    │       ├─ Inject result to KV cache
    │       └─ Resume generation
    │
    └────────────── SSE Stream
                   (tool_calls + text)
                   
Result:
✅ <30ms barge-in maintained
✅ 0 audio underruns
✅ No re-call overhead
✅ Token streaming continuous


                     OPTION B: Gateway Adapter
                     (Recommended Fallback)

User Input
    │
    ▼
Gateway
    │
    ├─ Call OpenAI /v1/chat/completions
    │  (with tools param)
    │
    ├─ Stream response (tool_calls + text)
    │
    ├─ Detect tool_calls
    │
    ├─ Execute tool locally (Python)
    │  Timeout: 1-2 seconds (more lenient)
    │
    ├─ Call OpenAI again
    │  (with tool_result in messages)
    │
    ├─ Stream response (continuation)
    │
    └────────────── Emit to client
                   (voice pauses briefly during tool execution)

Result:
⚠️  <30ms barge-in NOT maintained (tool latency visible)
✅ 0 audio underruns (can pause)
⚠️  Re-call cost + latency
✅ Easy to test locally (Python only)

═══════════════════════════════════════════════════════════════

Best For:                  Option A              Option B
─────────────────────────────────────────────────────────────
Real-time voice calls    ✅ Perfect           ⚠️ OK
Local avatars            ✅ Perfect           ✅ OK
Cloud models             ✅ Fallback          ✅ Primary
External APIs            ⚠️ Limited           ✅ OK
Fast tools (<100ms)      ✅ Perfect           ✅ OK
Slow tools (>500ms)      ⚠️ Not ideal         ✅ OK
Testing                  🟡 Need C++          ✅ Python only
Offline                  ✅ Works             ✅ Works
```

---

## 4. Tool Call Lifecycle (Detailed)

```
Phase 1: Generation & Detection (Glitter)
─────────────────────────────────────────

User utterance tokenized + embedded
        │
        ▼
  Token stream: "Let", " me", " check", " <tool_call>", "{", ...
        │
        ├─ Emit "Let" → SSE → Voice (async)
        │
        ├─ Emit " me" → SSE → Voice (async)
        │
        └─ Accumulate in ToolCallDetector:
              pending = "<tool_call>"
                        "{"
                        "\"name\": \"get_weather\","
                        "\"arguments\": {\"location\": \"SF\"}"
                        "}"
                        "</tool_call>"


Phase 2: Parsing & Validation
──────────────────────────────

ToolCallDetector.detect_complete()
        │
        ▼
  JSON = {"name": "get_weather", "arguments": {"location": "SF"}}
        │
        ▼
  Valid JSON?
        │
        ├─ No → Log error → Resume generation (skip tool)
        │
        └─ Yes → Check: tool exists?
                 │
                 ├─ No → Return error ToolResult
                 │
                 └─ Yes → Execute


Phase 3: Execution (Glitter/External)
──────────────────────────────────────

ToolExecutor.execute(tool_call, timeout=100ms)
        │
        ├─ Check: is built-in?
        │  ├─ time() → syscall (immediate)
        │  ├─ calc() → safe math (immediate)
        │  └─ weather() → HTTP call (50-200ms)
        │
        └─ Wait with deadline:
                 │
                 ├─ Timeout?  → ToolResult{status: "timeout"}
                 ├─ Error?    → ToolResult{status: "error", error_msg}
                 └─ Success?  → ToolResult{status: "success", output: "72°F..."}


Phase 4: Result Formatting & Injection
───────────────────────────────────────

ToolResult → format_as_json()
        │
        ▼
  <tool_result>
  {
    "tool_call_id": "123",
    "status": "success",
    "result": "Current weather in San Francisco: 72°F, sunny"
  }
  </tool_result>
        │
        ▼
  Tokenize → [result_token_1, result_token_2, ...]
        │
        ▼
  KV Cache.append_sequence([result_tokens])
        │
        ▼
  Resume generation from updated KV cache


Phase 5: Continuation & Voice
──────────────────────────────

Inkling learns (from training): tool_result means "incorporate this into response"
        │
        ▼
  Generate: "It's 72 degrees and sunny in San Francisco."
        │
        ├─ Emit "It's" → SSE → Voice
        ├─ Emit " 72" → SSE → Voice
        ├─ Emit " degrees" → SSE → Voice
        └─ ...
        
Voice output (continuous, natural):
  "Let me check... It's 72 degrees and sunny in San Francisco."
  [No perceivable pause; tool latency hidden]
```

---

## 5. Data Flow: JSON Boundaries

```
Inkling Output Stream:
───────────────────────

[Regular text]      [Tool call]              [Regular text]
       │                 │                        │
       ▼                 ▼                        ▼
"Let me check   <tool_call>                It's 72 degrees
 the weather"   {                           and sunny in
                   "name": "get_weather",   San Francisco."
                   "arguments": {
                     "location": "SF"
                   }
                }
                </tool_call>


Detection State Machine:
────────────────────────

IDLE
  ├─ See "<tool_call>" → State = PARSING
  │
  └─ Accumulate tokens: "{...}"
       │
       ├─ Brace depth 0 → seen complete {..}?
       │
       └─ See "</tool_call>" → State = COMPLETE
            │
            ├─ Parse JSON
            ├─ Execute tool
            └─ Inject result → back to IDLE
            

ToolCall JSON Structure (OpenAI-compatible):
──────────────────────────────────────────────

{
  "id": "call_abc123",          ← Unique call ID (may be auto-generated)
  "type": "function",
  "function": {
    "name": "get_weather",      ← Tool name (from registry)
    "arguments": "{...}"        ← JSON string of arguments
  }
}

Alternative (simpler):
{
  "name": "get_weather",
  "arguments": {
    "location": "San Francisco"
  }
}


ToolResult Injection Format:
─────────────────────────────

<tool_result>
{
  "tool_call_id": "call_abc123",
  "status": "success",          ← success | error | timeout
  "result": "72°F, sunny"
}
</tool_result>

Tokenized and injected back into KV cache as:
  token_1: "<"
  token_2: "tool_result"
  token_3: ">"
  token_4: "{"
  ... (JSON tokens)
  token_N: "}"
```

---

## 6. Deployment Topology

```
Production Setup (Docker Compose):
──────────────────────────────────

┌──────────────────────────────────────────────────────────┐
│                   Docker Network                        │
│                                                          │
│  ┌────────────────────┐         ┌──────────────────┐   │
│  │  Glitter Container │         │  Gateway         │   │
│  │  (C++/CUDA)        │         │  Container       │   │
│  │                    │         │  (Python)        │   │
│  │  Port 8791         │◄────────│ Port 8790        │   │
│  │  /v1/chat/         │         │ /ws/call         │   │
│  │  /v1/live/*        │         │ /v1/mind/*       │   │
│  │  /v1/audio/*       │         │                  │   │
│  │                    │         │  ├─ Adapters     │   │
│  │  - Inkling         │         │  ├─ Embodiment   │   │
│  │  - Drama 3         │         │  ├─ Minds        │   │
│  │  - FlashHead       │         │  └─ Tools config │   │
│  │  - Parakeet (STT)  │         │                  │   │
│  │  - Tools:          │         │  Clients:        │   │
│  │    • get_time      │         │  - Browser       │   │
│  │    • calculate     │         │  - iOS           │   │
│  │    • get_weather   │         │  - Android       │   │
│  └────────────────────┘         └──────────────────┘   │
│         ▲                               ▲               │
│         │ GPU                           │               │
│         │ (8-120GB VRAM)                │ CPU           │
│         │                               │               │
└─────────┼───────────────────────────────┼───────────────┘
          │                               │
          └─ NVIDIA GB10 (Spark)          └─ Cloud or Edge
             • DGX (120GB)                 • K8s pod / VM
             • A100 (40GB)
             • H100 (80GB)

Environment Variables:
──────────────────────
Glitter:
  SPARKLIVE_BUNDLE=sparklive-presence.json
  SPARKLIVE_TOOLS_ENABLED=true
  SPARKLIVE_EXTERNAL_TOOLS_ALLOWED=false

Gateway:
  SPARKLIVE_BOT_KIND=local-glitter
  SPARKLIVE_BOT_MODEL=inkling
  SPARKLIVE_BOT_URL=http://glitter:8791
  SPARKLIVE_TOOLS_ENABLED=true

External Tools (if allowed):
  WEATHER_API_KEY=...
  SEARCH_API_KEY=...
```

---

## 7. Test Coverage Map

```
C++ Unit Tests (Glitter)
──────────────────────────

┌─ ToolRegistry Tests
│  ├─ Load from JSON
│  ├─ Register at runtime
│  ├─ Lookup by name
│  └─ Schema validation
│
├─ ToolCallDetector Tests
│  ├─ Detect tool_call start
│  ├─ Accumulate JSON
│  ├─ Detect tool_call end
│  └─ Handle malformed JSON
│
├─ ToolExecutor Tests
│  ├─ Execute built-in tools
│  │  ├─ get_current_time()
│  │  ├─ calculate()
│  │  └─ get_random_number()
│  ├─ Timeout handling
│  ├─ Error handling
│  └─ KV cache injection
│
└─ Integration Tests
   ├─ Full token gen with tool call
   ├─ Multiple tool calls
   ├─ Tool failure → continue
   └─ Audio underruns maintained


Python Integration Tests (Gateway)
───────────────────────────────────

┌─ OpenAISSEAdapter Tests
│  ├─ Detect tool_calls in SSE
│  ├─ Emit BotEvent(kind="tool_call")
│  └─ Continue streaming
│
├─ Mind Configuration Tests
│  ├─ Load avatar with tools
│  ├─ Tools enabled/disabled
│  └─ Tool registry per avatar
│
├─ Call Session Tests
│  ├─ Tool gesture during execution
│  ├─ Voice continuity
│  └─ Barge-in during tool
│
└─ E2E Tests (Full Stack)
   ├─ User utterance → tool call → response
   ├─ Multiple tools in sequence
   ├─ Tool failure → fallback response
   └─ Voice output quality
```

---

## 8. Timeline Gantt Chart

```
Week 1          Week 2          Week 3          Week 4          Week 5
├─────────────┼─────────────┼─────────────┼─────────────┼─────────────┤

Phase 1: Glitter Foundation
├──────────────────────────┤
  ToolRegistry            Design → Impl → Test
  ToolCallDetector          Design → Impl → Test
  Built-in Tools            Impl → Test

Phase 2: Glitter Integration
        ├──────────────────────────┤
         Token gen loop     Impl → Test → Benchmark
         SSE endpoint       Impl → Test

Phase 3: Gateway Integration
                ├──────────────────────────┤
                 Adapter detection    Impl → Test
                 Embodiment (gesture)  Impl → Test
                 E2E tests             Impl → Test

Phase 4: Hardening
                        ├──────────────────────────┤
                         Error handling      Impl → Test
                         Logging/Profiling    Impl → Test
                         Documentation      Write

External API Tools (Optional Phase B)
                              ├─────────────────────────┤
                               Gateway adapter    Impl → Test
                               Weather + Search    Impl → Test

Legend:
─────────────────────
├─────────────────────┤  = Task duration
├──────────┤          = Completed
         (in progress)
```

