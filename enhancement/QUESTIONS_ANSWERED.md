# Your Questions Answered - Architecture Refinement

## Your Original Questions

> "Firstly what role is inkling normally meant to fulfill in the sparklive/glitter architecture - because you are right that inkling seems to be involved, but the main "brain" as it is currently set up is qwen4 35B which is also installed in the glitter architecture..."

### Answer: 

**Inkling's Role**: Alternative/fallback LLM, not the main brain
- Inkling 2 Mini: 26.4B/3.4B MoE, 42-44 tok/s
- Used when lower latency is needed or SparkQwen is saturated
- Can run simultaneously with SparkQwen (20.9 GiB + 14.3 GiB = 35.2 GiB used)

**SparkQwen's Role**: PRIMARY BRAIN (as you said)
- Qwen4-35B-A3B: 35B parameters, 62.3 tok/s
- Maintained hot in GPU for < 62ms latency
- Default model for all conversations
- Stronger reasoning due to larger capacity

**Key Realization**: Both are **equally capable of tool calling**—it's not an Inkling-only feature.

---

## "...it is also possible to use other models - for example I could turn on Flux if needed. The glitter system can host multiple models simultaneously up to the limit of the VRAM."

### Answer:

✅ **Correct understanding**. Here's what can run simultaneously on GB10:

| Model | VRAM | Use |
|-------|------|-----|
| drama3 | 19.53 GiB | TTS voice |
| flashhead | 1.09 GiB | Lip-sync video |
| sparkqwen | 21.23 GiB | Main brain (tool calling) |
| inkling | 14.33 GiB | Alternative brain |
| parakeet | 1.3 GiB priv | Speech-to-text |
| sparkscore | 18.11 GiB | Quality scorer |
| flux2/ltx25 | on-demand | Portrait/video generation |
| **Total in use** | ~72 GiB | Out of 121 GiB available |
| **Free headroom** | ~49 GiB | For other models |

**Tool Calling**: Works with SparkQwen OR Inkling, depending on which one is active. No need to swap—both can be loaded.

---

## "...I am trying to avoid going off the machine but you are right to consider the option. So is inking just an alternattive to qwen or is it doing something else?"

### Answer:

**Inkling is an alternative to Qwen**, not something different:
- Both are LLMs (language models)
- Both can understand and generate text
- Both can call tools with same interface
- **Difference**: Speed vs capacity trade-off
  - SparkQwen: Slower (62 tok/s) but stronger reasoning (35B)
  - Inkling: Faster (44 tok/s) but lighter (26.4B/3.4B MoE)

**Choice Decision**:
- Default: SparkQwen (better reasoning for complex queries)
- Fallback: Inkling (when you need lower latency)
- Dev: Both can be tested in parallel

**Tool Calling**: Same feature for both. No "Inkling has tools, Qwen doesn't" distinction.

---

## "Also with qwen the model would need to decide whether a tool was needed or it could answer from its pre-existing knowledge base wouldn't it?"

### Answer: Exactly! 

**Two Approaches to Tool Decision**:

### **Approach 1: Dynamic (Model Decides)**
- Model sees: "Tools available: get_time, calculate, search"
- Model decides: "I don't have real-time knowledge → I need get_time"
- Model outputs: `<tool_call>{"name": "get_time"}</tool_call>`
- Model continues: "It is 11:35 PM."
- **Requires**: Fine-tuning or specific system prompt training
- **Advantage**: Natural, flexible, model learns when to use tools

### **Approach 2: Schema-Driven (Gateway Suggests)**
- Gateway says: "Here are the available tools, use them if needed"
- Gateway includes in HTTP request: `{"tools": [{"name": "get_time", ...}]}`
- Model system prompt: "If you have available tools and need them, use them"
- Model decides: "I could answer this from memory, but let me use the tool for accuracy"
- Model outputs: `<tool_call>{"name": "get_time"}</tool_call>`
- **Requires**: Model trained on tool calling, but not tool-specific
- **Advantage**: Easy to test; gateway controls tool availability per request

**Key Point**: Both approaches rely on **model decision-making**, not forced tool calling.

---

## Example: "What is the time?"

### **With Approach 1 (Dynamic - After Fine-tuning)**:
```
User: "What is the time?"
↓
SparkQwen (sees tool available):
  - Checks pre-trained knowledge: "I don't have real-time time"
  - Decides: "Tool needed"
  - Generates: "Let me check the current time."
  - Outputs: <tool_call>{"name": "get_time", "arguments": {}}</tool_call>
  - Continues: "It is 11:35 PM."
↓
Voice: "Let me check the current time. It is 11:35 PM."
```

### **With Approach 2 (Schema-Driven - No Fine-tuning Needed)**:
```
Gateway HTTP Request:
{
  "model": "sparkqwen",
  "messages": [{"role": "user", "content": "What is the time?"}],
  "tools": [{"name": "get_time", "description": "Get current time"}],
  "tool_choice": "auto"
}
↓
SparkQwen (sees tools in schema):
  - System prompt includes: "Available tools: get_time"
  - Decides: "Tool available, I should use it"
  - Outputs: <tool_call>{"name": "get_time", "arguments": {}}</tool_call>
  - Continues: "It is 11:35 PM."
↓
Voice: "It is 11:35 PM."
```

**Key Difference**: 
- Approach 1 requires model to **learn** when to use tools
- Approach 2 requires model to **recognize** tools in schema

**Recommendation**: Start with Approach 2 (schema-driven) for Phase 1, then explore Approach 1 (dynamic) for Phase 2+ if needed.

---

## Architecture Update Summary

### **Before Your Clarification**: 
❌ Assumed Inkling was primary model for tool calling

### **After Your Clarification**: 
✅ SparkQwen is primary brain, Inkling is alternative
✅ Both support tool calling with shared execution layer
✅ Tool decision is model capability, not tool-specific behavior
✅ Gateway can suggest tools via schema; model decides to use them

### **What This Means for Implementation**:
1. **Phase 1**: Build shared tool registry (used by both sparkqwen & inkling)
2. **Phase 1b**: Test both models with schema-driven tool calling
3. **Phase 2**: Choose default model (probably SparkQwen)
4. **Phase 2+**: Fine-tune for dynamic approach (Approach 1) if needed

---

## Practical Flow: "What is the time?" (Updated for SparkQwen)

```
Step 1: User speaks or types
  User: "What is the time?"
  
Step 2: Gateway receives and routes to SparkQwen
  POST /v1/chat/completions (Glitter endpoint)
  model: "sparkqwen"
  messages: [{"role": "user", "content": "What is the time?"}]
  tools: [{"name": "get_time", ...}]
  
Step 3: SparkQwen token generation loop
  - Tokenizer starts: user_message → tokens
  - SparkQwen processes: "What is the time?"
  - SparkQwen decides: "I should use get_time tool"
  - SparkQwen generates: `<tool_call>` token sequence
  
Step 4: Glitter tool detector intercepts
  - Detects: `<tool_call>` start marker
  - Accumulates: JSON tokens → {"name": "get_time", "arguments": {}}
  - Validates: JSON is valid
  - Calls: global_tool_registry.execute_tool("get_time", {})
  
Step 5: Tool executor runs
  - Executes: std::chrono::system_clock::now()
  - Returns: "2026-12-15T23:35:28Z"
  - Formats: <tool_result>{"result": "2026-12-15T23:35:28Z", "formatted": "11:35 PM"}</tool_result>
  
Step 6: Result injected to KV cache
  - SparkQwen KV cache checkpoint made
  - Tool result injected as tokens
  - SparkQwen state updated with result context
  
Step 7: SparkQwen continues generation
  - Resumes from: tool_result context
  - Generates: "It is 11:35 PM."
  - Continues streaming: token by token
  
Step 8: Gateway streams to voice engine
  - SSE stream: "It is 11:35 PM."
  - voice_engine.synthesize()
  
Step 9: User hears
  - Voice: "It is 11:35 PM." (seamless, no pause)
  - Latency: <100ms (hidden by token streaming)
  - Real-time: 0 audio underruns maintained
```

---

## Critical Insights You Provided

1. **"The main brain is Qwen4 35B"**
   - Forces us to think about Qwen-first, not Inkling-first
   - Means tool calling must work with Qwen primary
   - Shared execution layer makes sense

2. **"Inkling is just an alternative"**
   - Not a special case; just another LLM
   - Can be swapped in/out based on needs
   - Both support same tools, same logic

3. **"The model needs to decide whether a tool was needed"**
   - Exactly right—this is key to good tool calling
   - Model shouldn't call tools blindly
   - Two approaches (dynamic & schema-driven) both respect this

4. **"I'm trying to avoid going off the machine"**
   - Native Glitter execution is perfect for this
   - No external service calls needed
   - Everything stays on-box

---

## Updated Documents Reflect This

| Document | What Changed |
|----------|--------------|
| `tool_calling_architecture_plan.md` | Option 1 now covers both models; shared tool layer |
| `TOOL_DECISION_LOGIC.md` | NEW: Explains how both models decide to call tools |
| `INDEX.md` | Updated TL;DR; model roles clarified |
| `EXAMPLE_TIME_TOOL.md` | Still accurate; now explicitly mentioning SparkQwen option |

---

## Ready to Proceed?

**Phase 1 Checklist** (Updated):
- [ ] Verify SparkQwen can output `<tool_call>` blocks (or just needs system prompt)
- [ ] Build shared tool registry in `/glitter/src/tools/`
- [ ] Integrate into both sparkqwen and inkling sparkles
- [ ] Test both models with schema-driven approach
- [ ] Benchmark: Latency, underruns, barge-in
- [ ] Decision: Which model as default?

**You have the clarity needed to start Phase 1.**

---

**Status**: ✅ All your questions answered, architecture refined accordingly
