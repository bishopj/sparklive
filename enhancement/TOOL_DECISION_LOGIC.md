# Tool Decision Logic & Model Roles

## Overview

This document clarifies **how** SparkQwen (or Inkling) decides to call tools, and **why** both models can support tool calling with the shared execution layer.

---

## Model Roles (Clarified)

### SparkQwen (Qwen4-35B-A3B) - Primary Brain ✅

- **Role**: Main conversational engine for voice calls
- **Capacity**: 35B parameters → strong reasoning, contextual understanding
- **Performance**: 62.3 tok/s (measured on GB10)
- **Training**: Pre-trained on broad knowledge base
- **Tool Integration**: Can be fine-tuned or prompted to call tools when needed
- **Decision Making**: Model learns (or is instructed) to decide: "Do I need to call a tool, or can I answer from pre-trained knowledge?"

### Inkling (Inkling 2 Mini 26.4B/3.4B MoE) - Alternative/Fallback

- **Role**: Lower-latency alternative or concurrent model
- **Capacity**: 26.4B total (3.4B active via MoE)
- **Performance**: 42-44 tok/s (slightly slower, but sufficient)
- **Training**: Specialized for fast, accurate inference with tool calls
- **Tool Integration**: Already demonstrated to work with SSE tool calling (per glitter README)
- **Decision Making**: Same logic as SparkQwen

**Both models are LLMs** with equivalent tool-calling capability; the difference is speed/capacity trade-off.

---

## Tool Decision: Two Approaches

### Approach 1: Dynamic (Model-Driven)

**How it works**:

User: *"What is the time?"*

1. **Model sees query** (via system message indicating tools are available)
2. **Model decides**: "I don't have real-time knowledge; I should call get_current_time()"
3. **Model outputs**:
   ```
   Let me check the current time for you.
   <tool_call>
   {"name": "get_current_time", "arguments": {}}
   </tool_call>
   ```
4. **Tool execution** (Glitter): `std::chrono::system_clock::now()` → `"2026-12-15T23:35:28Z"`
5. **Result injected to KV cache**:
   ```
   <tool_result>
   {"result": "2026-12-15T23:35:28Z", "formatted": "11:35 PM"}
   </tool_result>
   ```
6. **Model continues generating**:
   ```
   It is currently 11:35 PM.
   ```
7. **Gateway streams to client**: Token stream with `get_current_time` JSON block embedded
8. **User hears**: "Let me check the current time for you. It is currently 11:35 PM." (seamless, no pause)

**Requirements**:
- Model **learns** (via training/fine-tuning) to output `<tool_call>` XML/JSON blocks
- Tokenizer has `<tool_call>` and `</tool_call>` as special tokens (high frequency = low token IDs)
- System message includes: "Tools available: get_current_time, calculate. Use when needed."

**Advantages**:
- ✅ **Natural**: Model decides freely when tools are helpful
- ✅ **Composable**: Model can decide mid-response "I need a tool here"
- ✅ **Teachable**: Fine-tuning teaches model when to use each tool
- ✅ **Stateless**: No external state needed; decision is in-token

**Disadvantages**:
- 🟡 **Requires fine-tuning**: Can't just use off-the-shelf Qwen4
- 🟡 **Token overhead**: Each tool_call block takes ~20-50 tokens
- 🟡 **Learned behavior**: Model might call tools unnecessarily or miss them

**Current Status**:
- **Inkling**: Already supports this (per glitter README: "tool calls + SSE")
- **SparkQwen**: Needs investigation—may already support it, or needs fine-tuning

---

### Approach 2: Schema-Driven (Gateway Hints)

**How it works**:

User: *"What is the time?"*

1. **Gateway sends request with schema** (HTTP POST):
   ```json
   {
     "model": "sparkqwen",
     "messages": [{"role": "user", "content": "What is the time?"}],
     "tools": [
       {
         "type": "function",
         "function": {
           "name": "get_current_time",
           "description": "Get the current time",
           "parameters": {"type": "object", "properties": {}}
         }
       }
     ],
     "tool_choice": "auto"  // or "none" to disable
   }
   ```

2. **Model sees tools in schema** (via system prompt modification):
   ```
   Available tools:
   - get_current_time: Get the current time
   
   When you need to use a tool, output: <tool_call>{"name": "...", "arguments": {...}}</tool_call>
   ```

3. **Model generates response**:
   ```
   <tool_call>
   {"name": "get_current_time", "arguments": {}}
   </tool_call>
   It is currently 11:35 PM.
   ```

4. **Rest is identical to Approach 1** (tool execution, injection, continuation)

**Requirements**:
- System prompt includes dynamic tool schema
- Model trained to recognize `tools` parameter in request
- Same `<tool_call>` token format needed

**Advantages**:
- ✅ **Flexible**: Gateway can enable/disable tools per request
- ✅ **A/B testing**: Can compare "with tools" vs "without tools" generations
- ✅ **Avatar-scoped**: Different avatars can have different tool sets
- ✅ **Less training**: Can work with stock Qwen if system prompt is good

**Disadvantages**:
- 🟡 **Context overhead**: Tool schema takes ~50-100 tokens per request
- 🟡 **Still needs training**: Model still needs to learn to output tool_call blocks
- 🟡 **Complex system prompt**: Harder to test and iterate

**Current Status**:
- **Both approaches work** with Inkling (demonstrated in glitter README)
- **SparkQwen**: Needs testing to see which approach works better

---

## Why Both Approaches Matter

### Scenario 1: SparkQwen is Already Trained for Tools
- **Use Approach 1 (Dynamic)**: Just send request, model decides
- **Why**: Less context overhead, faster inference
- **Action**: Verify if SparkQwen can already generate tool_call blocks

### Scenario 2: SparkQwen Needs to Be Fine-Tuned
- **Use Approach 2 (Schema-Driven) initially**: Easier to test without fine-tuning
- **Why**: Gateway can teach model via system prompt
- **Action**: Fine-tune SparkQwen with tool examples later (Phase 2+)

### Scenario 3: Testing & Development
- **Use Approach 2 (Schema-Driven)**: Easy to modify tool definitions per request
- **Why**: No need to redeploy models; just change HTTP request schema
- **Action**: Iterate on tool definitions before committing to fine-tune

---

## Implementation: Tool Call Detection

Regardless of approach, the **token generation loop** looks for tool_calls the same way:

```cpp
// In sparkle_sparkqwen.cpp or sparkle_inkling.cpp
// Token generation loop:

std::string accumulated_json = "";
bool in_tool_call = false;

for (auto token : token_stream) {
  // Check for tool_call start
  if (token_text.contains("<tool_call>")) {
    in_tool_call = true;
    accumulated_json = "";
    continue;  // Don't stream this marker token
  }
  
  // Accumulate JSON
  if (in_tool_call) {
    accumulated_json += token_text;
    
    // Check for tool_call end
    if (accumulated_json.contains("</tool_call>")) {
      // Parse JSON, execute tool, inject result
      json tool_call = parse_json(accumulated_json);
      std::string result = co_await global_tool_registry.execute_tool(
        tool_call.name, tool_call.arguments
      );
      
      // Inject result into KV cache
      inject_to_kv_cache(format_tool_result(result));
      
      in_tool_call = false;
      accumulated_json = "";
      continue;  // Don't stream tool_call markers
    }
  }
  
  // Stream regular tokens
  if (!in_tool_call) {
    emit_token_to_sse_stream(token);
  }
}
```

**Key point**: The **same detection logic** works for both Approach 1 and Approach 2. The only difference is in the system prompt / request schema.

---

## Decision: Which Approach for Phase 1?

### Recommendation: **Start with Approach 2 (Schema-Driven)**

**Why**:
1. **No fine-tuning needed** immediately
2. **Easy to test** with SparkQwen off-the-shelf
3. **Can fall back to Approach 1** (Inkling) if needed
4. **Flexible**: Gateway can enable/disable per avatar
5. **A/B testing friendly**: Compare tool vs non-tool generations

### Phase 1 Checklist:
- [ ] Implement shared tool registry in `/workspace/glitter/src/tools/`
- [ ] Hook token generation in `sparkqwen` sparkle (token accumulation for `<tool_call>`)
- [ ] Test: Can SparkQwen output `<tool_call>` blocks with schema-driven approach?
- [ ] If yes: Move to Phase 2 (HTTP endpoint, gateway integration)
- [ ] If no: Investigate fine-tuning or switch to Inkling for initial rollout

### Phase 2: Validation with Inkling
- [ ] Run same tests with Inkling
- [ ] Confirm Approach 1 (dynamic) works (since it's already demonstrated)
- [ ] Benchmark: SparkQwen vs Inkling tool execution latency
- [ ] Decision: Which model should be default? (SparkQwen primary, Inkling fallback)

---

## Final Answer: "What is the time?" Flow with SparkQwen

**Complete Walkthrough (Approach 2: Schema-Driven)**:

```
User Input: "What is the time?"
├─ Gateway builds HTTP request:
│  {
│    "model": "sparkqwen",
│    "messages": [{"role": "user", "content": "What is the time?"}],
│    "tools": [{"name": "get_current_time", ...}],
│    "tool_choice": "auto"
│  }
│
├─ Glitter (SparkQwen) generates:
│  "Let me check"
│  <tool_call>{"name": "get_current_time", "arguments": {}}</tool_call>
│  → Token detector intercepts
│  → Calls: global_tool_registry.execute_tool("get_current_time", {})
│  → Returns: "11:35 PM on December 15, 2026"
│  → Injects to KV cache: <tool_result>{"result": "11:35 PM..."}</tool_result>
│  → Resumes generation with result in context
│
├─ Glitter continues:
│  "It is currently 11:35 PM."
│
├─ Gateway receives SSE stream:
│  token: "Let", "me", "check"
│  tool_call: {"name": "get_current_time", "arguments": {}}
│  token: "It", "is", "currently", "11:35", "PM"
│
├─ SDK/Client:
│  Streams to voice engine
│
└─ User hears:
  "Let me check. It is currently 11:35 PM."
  [No pause, seamless, natural speech]
```

This design **accommodates the flow perfectly** because:
1. ✅ SparkQwen (main brain) handles the conversation
2. ✅ Tool decision (time needed) is made in-token
3. ✅ Execution happens inside Glitter (<100ms, hidden by streaming)
4. ✅ Result is injected back so model can respond naturally
5. ✅ Gateway remains stateless (just relays tokens/tool_calls)
6. ✅ No new harness needed; same real-time guarantees maintained
