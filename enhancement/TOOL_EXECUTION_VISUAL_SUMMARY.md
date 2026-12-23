# Tool Execution Architecture: Visual Summary

## Core Insight

**Glitter = Tool Detection + Parsing + Streaming**  
**Gateway = Tool Execution + Result Injection**

This separation is intentional and correct for latency-critical applications.

---

## The Complete Flow: "What is the time?"

```
TIME AXIS (milliseconds)

0ms    USER SPEAKS
       ├─ "What is the time?"
       └─ Audio → STT → Text

50ms   GLITTER RECEIVES REQUEST
       └─ Processes: "What is the time?"
          SparkQwen analyzes: "I need a tool"

100ms  ✨ TOOL CALL DETECTED (Decode time)
       ├─ Token: <tool_call>
       └─ ToolChoiceState: sees special token
          (No KV cache modifications)

130ms  🔥 TOOL NAME STREAMING BEGINS
       ├─ Token: "\n<function=GetTime>\n"
       ├─ Qwen4SseStreamer: emits immediately
       └─ Gateway receives: {"name":"GetTime"}
          User can see: "one moment" (optional UI)

150ms  GATEWAY RECEIVES TOOL CALL
       ├─ Parse: tool_call_id="call_0", args={}
       ├─ Dispatch: exec_tools.execute("GetTime", {})
       └─ Execute: std::chrono::system_clock::now() → "14:30:00"

160ms  TOOL RESULT READY
       ├─ Result: "14:30:00"
       ├─ Format: {"role":"tool", "tool_call_id":"call_0", "content":"14:30:00"}
       └─ Queue for injection

170ms  🎯 GLITTER RECEIVES </tool_call>
       ├─ finish_reason: "tool_calls"
       ├─ Qwen4SseStreamer.emit_finish("tool_calls", ...)
       └─ Continue with same session

180ms  TOOL RESULT INJECTED
       ├─ Append to conversation history
       ├─ Resumption point: after tool call
       └─ Call glitter.generate() with updated history

200ms  GLITTER RESUMES GENERATION
       ├─ Context includes tool result
       ├─ SparkQwen continues from </tool_call>
       └─ Generates: "It is two thirty PM"

220ms  RESPONSE STREAMING BEGINS
       ├─ Token: "It"
       ├─ Qwen4SseStreamer: emits text_delta
       └─ Gateway streams to client

300ms  RESPONSE COMPLETE
       ├─ finish_reason: "stop"
       ├─ Full response: "It is two thirty PM"
       └─ Ready for TTS

350ms  AVATAR SPEAKS
       └─ Speech synthesis and facial animation

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

TOTAL LATENCY: ~350ms (tool detection to voice output)
TOOL EXECUTION TIME: 50ms (included in total)
VOICE STARTED: 350ms after user question
FEEL: Natural, responsive, no perceptible pause
```

---

## Component Responsibilities

```
┌──────────────────────────────────────────────────────────────┐
│                    USER INTERFACE                             │
│         (Voice, Text, Avatar Animation)                      │
└──────────────────────────────────────────────────────────────┘
                           △
                           │ Stream: text_delta, tool_name
                           │
┌──────────────────────────────────────────────────────────────┐
│          SPARKLIVE GATEWAY (Python)                           │
│  - Request handler (adapters.py)                             │
│  - Tool dispatcher (tools.py)                                │
│  - Tool executor (builtin_tools.py, async_tools.py)          │
│  - Conversation manager                                      │
│                                                               │
│  Responsibilities:                                            │
│  ✓ Parse tool calls from finish_reason="tool_calls"          │
│  ✓ Execute tools (time, calculate, search, etc)              │
│  ✓ Inject results into conversation history                  │
│  ✓ Resume generation with updated context                    │
│  ✓ Stream responses to user                                   │
│  ✓ Handle tool timeout/failure                               │
└──────────────────────────────────────────────────────────────┘
                           △
                           │ gRPC/HTTP:
                           │ - generate() → with tool_schema_jsons
                           │ - poll SSE stream
                           │
┌──────────────────────────────────────────────────────────────┐
│          GLITTER (C++)                                        │
│  - SparkQwen model                                           │
│  - Inkling Mini model                                        │
│  - Other models (Flux, etc)                                  │
│                                                               │
│  Responsibilities:                                            │
│  ✓ Generate responses with tool_schema_jsons injected        │
│  ✓ Detect when tool is needed (learned patterns)             │
│  ✓ Encode tool call in XML format                            │
│  ✓ Stream tool calls via SSE (name + args)                   │
│  ✓ Set finish_reason="tool_calls"                            │
│  ✓ Resume from injection point with tool results             │
│  ✓ Continue generation (tool_result role)                    │
│  ✓ Output final response to user                             │
│                                                               │
│  NOT responsible for:                                         │
│  ✗ Tool execution                                            │
│  ✗ Result formatting                                         │
│  ✗ Conversation history management                           │
└──────────────────────────────────────────────────────────────┘
```

---

## Tool Classification: Where to Execute?

```
┌─────────────────────────────────────────────────────────────┐
│                    FAST TOOLS (< 100ms)                      │
│          Candidates for In-Glitter Execution (Future)        │
├─────────────────────────────────────────────────────────────┤
│ • GetTime         → std::chrono (< 1ms)                      │
│ • Calculate       → std::stoll, math (< 5ms)                 │
│ • GetDate         → std::chrono (< 1ms)                      │
│ • StringFormat    → sprintf/format (< 10ms)                  │
│                                                              │
│ Benefit: Model has immediate context, no latency             │
│ Cost: Tool execution blocks model (need careful scheduling)  │
│ Recommendation: Execute in gateway first, optimize later     │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│                   ASYNC TOOLS (> 100ms)                      │
│          Execute in Gateway (Standard Pattern)               │
├─────────────────────────────────────────────────────────────┤
│ • WebSearch       → HTTP request + parsing (200-500ms)       │
│ • DatabaseQuery   → Network latency (100-200ms)              │
│ • ExternalAPI     → Variable (100-2000ms)                    │
│ • FileOperation   → Disk I/O (10-100ms)                      │
│ • EmailSend       → SMTP/HTTP (500-1000ms)                   │
│                                                              │
│ Benefit: Voice never blocked, model can prepare response     │
│ Cost: Results arrive asynchronously                          │
│ Pattern: Avatar says "searching..." while tool runs          │
│          Results injected when available                     │
│          Response continues naturally                        │
└─────────────────────────────────────────────────────────────┘

RECOMMENDATION:
├─ Phase 1: All tools in gateway (proven, simple)
├─ Phase 2: Benchmark fast tools (if latency shows bottleneck)
├─ Phase 3: Move fast tools to glitter (if data supports)
└─ Fast tools in glitter = future optimization, not critical
```

---

## Decision Flow: Sync vs Async Execution

```
User: "What is the weather in Seattle?"

Step 1: Does model know the answer?
  ├─ YES → Answer directly (no tool needed)
  └─ NO  → Use tool
       └─ SparkQwen emits: <tool_call><function=SearchWeather>...

Step 2: Can tool result fit in token budget?
  ├─ YES → Execute synchronously
  │       └─ Wait for result
  │       └─ Inject into context
  │       └─ Continue generation
  └─ NO  → Execute asynchronously
          └─ Emit: "Let me search for that..."
          └─ Execute tool in background
          └─ Cache result with tool_call_id
          └─ Continue with cached result if available

Step 3: Is tool latency < 100ms?
  ├─ YES → Execute synchronously (fine)
  │       └─ Total latency: low
  └─ NO  → Execute asynchronously
          └─ Emit interim response
          └─ Update when result arrives

Output:
  Sync (< 100ms):    "It is 72°F, sunny" (immediate)
  Async (> 100ms):   "Searching... It is 72°F, sunny" (after result)
```

---

## Streaming Timeline for Multi-Tool Call

```
User: "Get the time and search for Spartan teddy bears"

TIME    EVENT                           STREAMING
─────────────────────────────────────────────────────
0ms     User question
50ms    SparkQwen analyzing
100ms   First tool detected
        └─ <tool_call><function=GetTime>
120ms   ✓ STREAM: {"name":"GetTime"}      ← User sees tool name
130ms   First tool close
        └─ </tool_call>
150ms   Second tool detected
        └─ <tool_call><function=Search>
170ms   ✓ STREAM: {"name":"Search","arguments":"Spartan teddy bears"}
180ms   Second tool close
        └─ </tool_call>
200ms   finish_reason: "tool_calls"
        ✓ STREAM: finish event

201ms   GATEWAY EXECUTION BEGINS
        GetTime:  < 1ms (immediate)
        Search:   200-500ms (network)

205ms   ✓ Inject GetTime result: "14:30:00"
        └─ Resume generation with result

210ms   SparkQwen continues
        └─ Generates: "The time is 2:30 PM"
220ms   ✓ STREAM: "The time is 2:30 PM"

300ms   Search result arrives (cached)
        └─ No re-prompt needed
        └─ Already answered with GetTime
        └─ Could use Search for follow-up

RESULT:
├─ User hears: "The time is 2:30 PM" (at 350ms)
├─ Search result available for follow-up
├─ No blocked operations
└─ Natural conversation flow
```

---

## State Machine: Tool Execution States

```
START
  │
  ├─→ [Generating]
  │   ├─ Model generating text
  │   └─ finish_reason: "stop" → COMPLETE
  │
  └─→ [ToolDetected]
      ├─ finish_reason: "tool_calls"
      ├─ tool_calls: [{name, arguments_json, tool_call_id}, ...]
      │
      ├─→ [ExecutingTools]
      │   ├─ Execute each tool (parallel possible)
      │   │
      │   ├─→ [FastTool]
      │   │   └─ < 100ms → continue synchronously
      │   │
      │   └─→ [SlowTool]
      │       └─ > 100ms → emit interim response first
      │
      ├─→ [InjectingResults]
      │   ├─ Format as {"role": "tool", "content": "..."}
      │   ├─ Append to conversation
      │   └─ Resume generation
      │
      └─→ [ResumingGeneration]
          ├─ Call glitter.generate() with updated history
          ├─ finish_reason: "stop" → COMPLETE
          └─ finish_reason: "tool_calls" → loop to [ToolDetected]
```

---

## Why Gateway Execution (Not Glitter)

| Aspect | Gateway | Glitter |
|--------|---------|---------|
| **Latency** | Parallel (voice unblocked) | Sequential (voice blocked) |
| **Complexity** | Simpler (Python tools) | Complex (need CUDA kernels) |
| **Flexibility** | Easy add/remove tools | Requires recompilation |
| **Resiliency** | Fail isolated | Affects inference |
| **Scalability** | Spool to external service | Limited by GPU |
| **Testing** | Standard test frameworks | Custom test harness |
| **Maintenance** | High-level Python | Low-level C++ |

**Result**: Gateway execution is industry standard (Claude, ChatGPT, etc.)

---

## Implementation Checklist

### Phase 1: Gateway Integration
- [ ] Detect `finish_reason == "tool_calls"` in adapters.py
- [ ] Parse ToolCall structs from response
- [ ] Create tool dispatcher in tools.py
- [ ] Implement builtin tools (GetTime, Calculate, etc)
- [ ] Format tool results as {"role":"tool", ...}
- [ ] Append to conversation history
- [ ] Resume generation with updated history
- [ ] Handle serial tool execution (phase 2: parallel)

### Phase 2: Async Tool Support
- [ ] Implement async tool executor
- [ ] Support long-running searches/APIs
- [ ] Emit interim response while tool runs
- [ ] Inject result when available
- [ ] Handle tool timeout
- [ ] Handle tool failure/retry

### Phase 3: Optimization
- [ ] Benchmark tool latencies
- [ ] Identify candidates for in-glitter execution
- [ ] (Optional) Move fast tools to glitter
- [ ] Profile avatar voice latency
- [ ] Optimize streaming

---

## Expected Outcomes

After implementation:

✅ User: "What is the time?"  
→ SparkQwen detects need for GetTime tool  
→ Emits tool call (streamed, visible in 100ms)  
→ Gateway executes: std::chrono::system_clock::now()  
→ Result injected: "The current time is 2:30 PM"  
→ Avatar speaks response within 350-500ms  
→ Conversation feels natural, responsive, no pause  

✅ User: "Search for Spartan teddy bears on the web"  
→ SparkQwen detects need for WebSearch tool  
→ Emits tool call (streamed)  
→ Avatar responds: "Let me search for that..."  
→ Gateway executes search asynchronously  
→ Result arrives, injected into context  
→ Avatar continues: "I found..."  
→ No pause, voice unblocked  

✅ User: "Get the time, then search for weather"  
→ Both tools called in one turn  
→ GetTime executes instantly  
→ Search executes in parallel  
→ Results injected as available  
→ Avatar responds with both results  
→ Natural multi-step conversation  
