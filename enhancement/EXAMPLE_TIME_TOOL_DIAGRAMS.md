# Time Tool Flow Diagram

## Sequence Diagram: "What is the time?"

```
User          Gateway        Glitter/Inkling       ToolExecutor      Voice
 │                │                  │                    │            │
 ├─ "What is  ───►│                  │                    │            │
 │  the time?"    │                  │                    │            │
 │                │                  │                    │            │
 │                ├─ POST /v1/chat/  │                    │            │
 │                │  completions     │                    │            │
 │                │  model=inkling   │                    │            │
 │                │  tools=[time]    │                    │            │
 │                ├─────────────────►│                    │            │
 │                │                  │                    │            │
 │                │  Inkling generates: "Let me check"   │            │
 │                │                  │                    │            │
 │                │◄─ SSE: "Let"────┤                    │            │
 │                │                  │                    │            ├──► [voice starts]
 │                │◄─ SSE: " me"────┤                    │            ├──► [voice stream]
 │                │                  │                    │            │
 │                │◄─ SSE: " check"─┤                    │            ├──► [voice stream]
 │                │                  │                    │            │
 │                │  Inkling generates tool_call        │            │
 │                │  <tool_call>                         │            │
 │                │  {"name": "get_current_time", ...}  │            │
 │                │  </tool_call>                        │            │
 │                │                  │                    │            │
 │                │◄─ SSE: tool_calls─delta────────────┤            │
 │                │  (name: "get_current_time")         │            │
 │                │                  │                    │            │
 │                │                  ├─ ToolCallDetector ├──► Accumulate JSON
 │                │                  │  Complete!       │            │
 │                │                  │                  │            │
 │                │                  ├─ Parse JSON ◄────┤            │
 │                │                  │  tool_call.name  │            │
 │                │                  │  = get_current_time
 │                │                  │                  │            │
 │                │                  ├─ ToolExecutor.execute()      │
 │                │                  │                  │            │
 │                │                  │                  ├──► Get system time
 │                │                  │                  │            │
 │                │                  │                  ◄─── "5:30 PM"
 │                │                  │  Format result  │            │
 │                │                  │  <tool_result>  │            │
 │                │                  │  {...}          │            │
 │                │                  │  </tool_result> │            │
 │                │                  │                  │            │
 │                │                  │  Inject to KV cache          │
 │                │                  │  (Resume generation)          │
 │                │                  │                  │            │
 │                │  Inkling generates: "It is five thirty pm."     │
 │                │                  │                  │            │
 │                │◄─ SSE: "It"─────┤                  │            │
 │                │                  │                  │            ├──► [voice continues]
 │                │◄─ SSE: " is"────┤                  │            ├──► [voice stream]
 │                │                  │                  │            │
 │                │◄─ SSE: " five"──┤                  │            ├──► [voice stream]
 │                │                  │                  │            │
 │                │◄─ SSE: " thirty"┤                  │            ├──► [voice stream]
 │                │                  │                  │            │
 │                │◄─ SSE: " pm"────┤                  │            ├──► [voice stream]
 │                │                  │                  │            │
 │                │◄─ SSE: "."───────┤                  │            │
 │                │                  │                  │            ├──► [voice ends]
 │                │                  │                  │            │
 │◄─ [hears response]◄──────────────────────────────────────────────┤
 │
 └─ User hears seamless response: "Let me check... It is five thirty pm."
    [No perceivable pause; tool execution invisible]
```

---

## Timeline (Milliseconds)

```
t=0ms      User speaks:
           "What is the time?"
           
t=10ms     Gateway sends to Glitter:
           POST /v1/chat/completions
           {model: inkling, tools: [get_current_time]}

t=20ms     Inkling generates first token: "Let"
           ├─ Emit to SSE
           ├─ Gateway forwards to voice
           └─ Voice queue: ["Let"]

t=30ms     Inkling generates: " me"
           └─ Voice queue: ["Let", " me"]

t=40ms     Inkling generates: " check"
           └─ Voice queue: ["Let", " me", " check"]
           
t=50ms     Inkling generates: " "
           └─ Voice queue: ["Let", " me", " check", " "]

t=60ms     Voice playback starts:
           "Let me check"
           [Avatar's mouth is moving, speaking]

t=70ms     Inkling generates: "<tool_call>"
           ├─ Not spoken; accumulated in ToolCallDetector
           
t=80ms     Inkling continues generating JSON tokens:
           "{", "\"", "name", "\"", ":", "\"", "get_current_time", ...
           ├─ ToolCallDetector accumulates
           ├─ Not sent to voice (not text_delta)
           └─ Sent to SSE as tool_calls delta

t=95ms     Inkling generates: "}"
           ├─ ToolCallDetector: Complete!
           └─ Parse JSON: {"name": "get_current_time", "arguments": {}}

t=96ms     ToolExecutor.execute(tool_call)
           ├─ Detect: built-in tool
           ├─ Call: std::chrono::system_clock::now()
           └─ Get: "5:30 PM"

t=97ms     Format result:
           <tool_result>{"result": "5:30 PM"}</tool_result>

t=98ms     Tokenize result tokens and inject into KV cache
           ├─ KV cache updated
           └─ ToolDetector.reset()

t=99ms     Inkling resumes generation from updated KV cache:
           "It"

t=110ms    Voice finishes: "Let me check"
           [Avatar pauses, thinking expression (optional gesture)]

t=115ms    Inkling generates: " is"

t=120ms    Inkling generates: " five"

t=125ms    Inkling generates: " thirty"

t=130ms    Inkling generates: " pm"
           
t=135ms    Voice starts continuation:
           "It is five thirty pm"
           [Avatar resumes speaking, seamless]

t=200ms    Voice finishes speaking full response

User Experience:
────────────────
t=50ms:  Hears: "Let me check..."
t=135ms: Hears: "...It is five thirty pm."
         [Sounds like one continuous thought; no pause]

Tool Execution Overhead:
────────────────────────
Tool detection + parsing: ~20ms
Tool execution (syscall): ~2ms
Result formatting + injection: ~5ms
─────────────────────────────────
Total overhead: ~27ms

Hidden by voice streaming: ✅ YES
Noticeable to user: ✅ NO (completely transparent)
```

---

## Token Stream Visualization

```
Inkling KV Cache Evolution:
─────────────────────────────

INITIAL STATE:
┌──────────────────────────────────────────────────────────┐
│ [user: "What is the time?"] [assistant: ] [model thinking]
└──────────────────────────────────────────────────────────┘

AFTER "Let me check" TOKENS:
┌──────────────────────────────────────────────────────────┐
│ [user: "What is the time?"] [assistant: "Let me check"]  │
└──────────────────────────────────────────────────────────┘

AFTER TOOL CALL TOKENS (DETECTED):
┌────────────────────────────────────────────────────────────────────┐
│ [user: "What is the time?"] [assistant: "Let me check             │
│ <tool_call>                                                        │
│ {"name": "get_current_time", "arguments": {}}                     │
│ </tool_call>"]                                                     │
└────────────────────────────────────────────────────────────────────┘

AFTER TOOL EXECUTION & RESULT INJECTION:
┌────────────────────────────────────────────────────────────────────┐
│ [user: "What is the time?"] [assistant: "Let me check             │
│ <tool_call>                                                        │
│ {"name": "get_current_time", "arguments": {}}                     │
│ </tool_call>                                                       │
│ <tool_result>                                                      │
│ {"tool_call_id": "call_123", "status": "success", "result": ...}  │
│ </tool_result>"]                                                   │
└────────────────────────────────────────────────────────────────────┘
     ↑
     This is the NEW content Inkling sees during generation

AFTER CONTINUATION ("It is five thirty pm"):
┌────────────────────────────────────────────────────────────────────┐
│ [user: "What is the time?"] [assistant: "Let me check             │
│ <tool_call>                                                        │
│ {"name": "get_current_time", "arguments": {}}                     │
│ </tool_call>                                                       │
│ <tool_result>                                                      │
│ {"tool_call_id": "call_123", "status": "success",                 │
│  "result": "5:30 PM"}                                              │
│ </tool_result>                                                     │
│ It is five thirty pm."]                                            │
└────────────────────────────────────────────────────────────────────┘
     ↑
     FINAL: Complete response with tool call + result + continuation
```

---

## State Machine: Tool Call Detection

```
START (Waiting for tool_call)
   │
   ├─ Token = "Let" → IDLE (not tool_call)
   ├─ Token = " me" → IDLE
   ├─ Token = " check" → IDLE
   │
   ├─ Token = "<" → Check: is this "<tool_call>"?
   │  └─ YES → PARSING_JSON (enter tool call mode)
   │
   PARSING_JSON (Accumulating tool call JSON)
   │
   ├─ Token = "{" → Accumulate, brace_depth = 1
   ├─ Token = "\"" → Accumulate
   ├─ Token = "name" → Accumulate
   ├─ Token = "\"" → Accumulate
   ├─ Token = ":" → Accumulate
   ├─ Token = "\"" → Accumulate
   ├─ Token = "get_current_time" → Accumulate
   ├─ Token = "\"" → Accumulate
   ├─ Token = "," → Accumulate
   ├─ Token = "\"" → Accumulate
   ├─ Token = "arguments" → Accumulate
   ├─ Token = "\"" → Accumulate
   ├─ Token = ":" → Accumulate
   ├─ Token = "{" → Accumulate, brace_depth = 2
   ├─ Token = "}" → Accumulate, brace_depth = 1
   ├─ Token = "}" → Accumulate, brace_depth = 0 (JSON complete!)
   ├─ Token = "</tool_call>" → Accumulate, EXIT JSON mode
   │
   └─ COMPLETE
       └─ json_str = '{"name": "get_current_time", "arguments": {}}'
       └─ Parse & execute tool
       └─ Inject result
       └─ Back to START
```

---

## Code Path: Execution

```
User Input: "What is the time?"
│
▼
gateway/webrtc_gateway.py:call_session.py
  │ Create VoiceCallBridge
  │ User VAD → utterance detected
  │ Parakeet STT → "What is the time?"
  │
  ▼
bridge/adapters.py:OpenAISSEAdapter
  │ POST http://glitter:8791/v1/chat/completions
  │ model=inkling, tools=[get_current_time]
  │
  ▼
glitter:avatar_server.cpp
  │ Receive request
  │ Load tools from request.tools
  │ Call Inkling sparkle
  │
  ▼
glitter:sparkles/inkling/sparkle_inkling.cpp
  │ while (generating tokens) {
  │   token = next_token(kv_cache)
  │   emit_to_sse(token)
  │   
  │   detection = tool_detector.feed_token(token)
  │   if (detection.is_complete) {
  │     tool_call = parse_json(detection.json_str)
  │
  │     ▼
  │  glitter:sparkles/inkling/tool_executor.hpp
  │     result = execute(tool_call)
  │
  │     ▼
  │  glitter:sparkles/inkling/tool_registry.hpp
  │     // Built-in tool
  │     if (tool_call.name == "get_current_time") {
  │       auto now = std::chrono::system_clock::now()
  │       return format_time(now)  // "5:30 PM"
  │     }
  │
  │   }
  │   
  │   if (tool_executed) {
  │     result_tokens = tokenize(result_json)
  │     kv_cache.append(result_tokens)
  │     tool_detector.reset()
  │   }
  │ }
  │
  ▼
bridge/adapters.py:OpenAISSEAdapter
  │ Parse SSE stream
  │ Emit BotEvent(kind="tool_call") [logged]
  │ Emit BotEvent(kind="text_delta", text="It")
  │ Emit BotEvent(kind="text_delta", text=" is")
  │ ... continue streaming ...
  │
  ▼
bridge/call_session.py:VoiceCallBridge
  │ For each text_delta:
  │   Sentence splitter → "It is five thirty pm."
  │   Send to Drama 3 TTS
  │
  ▼
glitter:/v1/live/speak
  │ Tokenize & stream audio + lip-sync
  │ 12ms per frame, 0 underruns
  │
  ▼
Voice Output
  "It is five thirty pm."
  [With natural lip-sync, thinking expression during tool execution]
```

---

## Success: Yes! ✅

```
Input:    "What is the time?"
          ↓
Tool Call: get_current_time() 
          ↓
Result:   "5:30 PM"
          ↓
Output:   "It is five thirty pm."
          ↓
Voice:    [Seamless, natural, no pause]

This is EXACTLY what the architecture supports. ✅
```
