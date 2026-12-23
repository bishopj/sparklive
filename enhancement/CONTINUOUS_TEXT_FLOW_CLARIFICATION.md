# Continuous Text Flow & Tool Decision Timing

## The Core Question

> "Since it must be conversational there must tool call condition would flow from the words, but those words might be 'use the search tool to find references to spartan teddy bears' — In both cases that might be qwen deciding dynamically. I am not sure when would be the opportunity for a schema driven decision based on a continuous text flow."

This is an excellent observation. Let's clarify when **schema-driven** decisions fit into conversational flow, and when **dynamic** decisions are truly what happens.

---

## Scenario Analysis

### Scenario 1: User Explicitly Requests Tool Use

**Conversation**:
```
User: "Use the search tool to find references to spartan teddy bears"
↓
Qwen sees explicit request
↓
Qwen outputs: "Let me search for that.
<tool_call>{"name": "search", "arguments": {"query": "spartan teddy bears"}}</tool_call>"
```

**Decision Process**:
- User's words **explicitly state** which tool to use
- Qwen doesn't need to decide—it's already in the prompt
- **This is Approach 1 (Dynamic)**: Qwen learned to recognize "search for" and call the search tool
- Schema-driven aspect: **Irrelevant here** because the request is explicit

**Key Point**: This is **not** a schema-driven opportunity. This is Qwen demonstrating it learned the tool calling protocol.

---

### Scenario 2: User Implicitly Requests Tool Use (Knowledge Gap)

**Conversation**:
```
User: "What is the time?"
↓
Qwen sees question about real-time knowledge
↓
Qwen MUST decide: "Do I know this?"
  → If trained (Approach 1): Outputs tool_call autonomously
  → If schema hints (Approach 2): System prompt says "tools available", model uses that signal
```

**Decision Process - Approach 1 (Dynamic, Fully Learned)**:
1. Qwen was fine-tuned on examples: ["What's the time?" → `<tool_call>get_current_time</tool_call>`]
2. Qwen sees "What is the time?"
3. Qwen recognizes pattern → outputs tool call
4. **Decision is learned**, not based on schema provided per-request

**Decision Process - Approach 2 (Schema-Driven, Per-Request)**:
1. Gateway includes in HTTP request: `"tools": [{"name": "get_current_time", ...}]`
2. Gateway modifies system prompt: "Available tools: get_current_time, calculate, search"
3. Qwen sees system prompt mention available tools
4. When Qwen encounters "What is the time?", it refers to system prompt
5. Qwen says: "Let me use the available get_current_time tool"
6. Qwen outputs: `<tool_call>{"name": "get_current_time", ...}</tool_call>`
7. **Decision is informed by schema**, not learned pattern

---

## Where Schema-Driven Makes Sense (Revisited)

You're right that in continuous conversational flow, the user's words carry the signal. Schema-driven is not about replacing that signal; it's about **augmenting** the model's decision-making with **available options per request**.

### Use Case 1: Dynamic Tool Availability

**Scenario**: Avatar behavior depends on deployment context.

```
Avatar A (Help Desk):
  Available tools: search_kb, ticket_create, escalate
  
Avatar B (Trivia):
  Available tools: search_web, calculate, explain_term

User says same thing to both: "I need help"

Avatar A's system prompt: "You are a help desk AI. Use ticket_create when user needs assistance."
Avatar B's system prompt: "You are a trivia AI. Use search_web to find accurate information."
```

**Schema-Driven Benefit**: Gateway can include/exclude tools **per avatar per request** without retraining models.

**But**: The model still must **decide** to use them based on conversational context (Approach 1 logic).

### Use Case 2: Testing Without Fine-Tuning

**Scenario**: You want to test if Qwen can call tools **before fine-tuning it**.

```
Request 1 (No schema):
  Input: "What is the time?"
  Result: Qwen says "I don't know the time, I don't have a clock"
  
Request 2 (With schema):
  Input: Same "What is the time?"
  System prompt includes: "Available tools: get_current_time"
  Result: Qwen might recognize from general knowledge and output tool call
```

**Schema-Driven Benefit**: Can test tool calling behavior without training/fine-tuning.

**But**: If this works, it means Qwen learned the pattern already from pre-training (Approach 1 logic partially present).

---

## The Real Picture: Both Approaches Coexist

You've identified something important: **In continuous conversational flow, the user's words (and conversational context) are what trigger tool decisions.**

The two approaches **don't compete**; they **layer**:

```
Layer 1 (Foundational): User words + conversational context
  "What is the time?" → Qwen recognizes this needs real-time knowledge
  
Layer 2a (Approach 1 - Dynamic): Learned Behavior
  Qwen was fine-tuned: "When you see time/date/now questions → call get_current_time"
  Qwen outputs: <tool_call>get_current_time</tool_call>
  Trigger: Learned pattern recognition
  
Layer 2b (Approach 2 - Schema-Driven): Per-Request Hints
  Gateway says: "Available: get_current_time, calculate, search"
  Qwen references system prompt: "I see get_current_time is available"
  Qwen outputs: <tool_call>get_current_time</tool_call>
  Trigger: Explicit schema hint + learned behavior
```

**Layer 2b doesn't replace Layer 1 or 2a; it complements them.**

---

## When Schema-Driven Shines (Real Use Cases)

### Use Case 3: Tool Enabling/Disabling Per Context

**Scenario**: Same Qwen model, different deployments.

```
Production (High trust):
  tools: [search, calculate, ticket_create, escalate]
  
Sandbox (Testing):
  tools: [calculate]  ← Limited for safety
  
Dev (Local testing):
  tools: [calculate, mock_search]  ← Mocks, not production
```

**Why Schema-Driven Works**:
- Same Qwen binary, same model weights
- Gateway changes what tools are available via HTTP schema
- Qwen must decide: "Should I call a tool?" and "Which one?"
- Gateway limits the **options available**, but Qwen still decides to **call**

**Example**:
```
User: "Find me cheap flights to Tokyo"

Production (search enabled):
  Qwen sees: "Search is available"
  Qwen decides: "I should search for flights"
  Qwen outputs: <tool_call>search{"query": "cheap flights Tokyo"}</tool_call>
  
Sandbox (search disabled):
  Qwen sees: "No search tool available"
  Qwen decides: "I cannot search; I'll give general advice"
  Qwen outputs: "I don't have access to real-time flight data..."
```

**Key Insight**: Schema-driven is about **constraining available options**, not **replacing the model's decision logic**.

---

## The Continuous Text Flow: Where Both Approaches Apply

**You're absolutely right that words carry the signal.** Here's how both fit:

```
Continuous Conversation (Multi-turn):

Turn 1:
  User: "What is the weather in Seattle?"
  ├─ Approach 1: Qwen learned → output tool call autonomously
  └─ Approach 2: System prompt says "weather tool available" → Qwen aware
  
  Either way: <tool_call>get_weather{"location": "Seattle"}</tool_call>
  
  Glitter executes, injects result, Qwen continues with result
  
  Qwen: "The weather in Seattle is rainy, 55°F"

Turn 2:
  User: "And what about Portland?"
  ├─ Approach 1: Qwen learned this pattern → output tool call
  └─ Approach 2: System prompt still says "weather available" → Qwen aware
  
  Either way: <tool_call>get_weather{"location": "Portland"}</tool_call>
  
  Qwen: "Portland is also rainy, 52°F"

Turn 3:
  User: "Actually, never mind. Tell me about the history of Portland."
  ├─ Approach 1: Qwen learned that history questions don't need weather tool
  └─ Approach 2: System prompt says "history not available as tool" → Qwen answers from knowledge
  
  Qwen: "Portland was founded in 1844..." [no tool call]
```

**What's Happening**:
- User's words guide what's needed (weather → tool, history → knowledge)
- Qwen decides whether to call tools **based on**: learned patterns (Approach 1) + available schema (Approach 2)
- Both approaches yield the same output; the difference is **training dependency**

---

## The Recommendation: Why Start with Approach 2 (Schema-Driven)

Given continuous conversational flow, **Approach 2 (schema-driven) is better for initial testing** because:

1. **Validation without training**: 
   - You can test if Qwen *can* call tools without fine-tuning
   - If it works, great; if not, you know to invest in fine-tuning (Phase 2)

2. **Safety during development**:
   - Gateway controls which tools are available per request
   - If a bug in a tool emerges, you can disable it instantly
   - No model retraining needed

3. **Avatar-specific behavior**:
   - Different avatars have different tools
   - Same Qwen binary, different system prompts per avatar
   - Gateway makes this easy (HTTP schema per request)

4. **A/B testing**:
   - Compare "with tools" vs "without tools" in same conversation
   - See if schema hints actually help Qwen decide better

5. **Eventual upgrade to Approach 1**:
   - Once you understand Qwen's behavior with tools
   - You can fine-tune it for even better tool usage
   - But start with schema-driven to validate the concept

---

## Updated Phase 1 Checklist

Based on this clarification:

### Verification Steps:

- [ ] **Can Qwen output `<tool_call>` blocks at all?**
  - Try with schema hint (Approach 2): Include tool in system prompt
  - Test: "What is the time?" → Does Qwen output `<tool_call>`?
  
- [ ] **Is tool decision driven by schema alone?**
  - Turn off schema hint, same question → Does Qwen still output `<tool_call>`?
  - If yes: Qwen learned it (Approach 1 partially present)
  - If no: Schema is necessary (Approach 2 is the path forward)

- [ ] **Does Qwen decide correctly based on context?**
  - "Tell me about history" → Should NOT call time tool (even if available)
  - "What's the time?" → SHOULD call time tool
  - Verify decision logic is sound

- [ ] **Can tool results be injected and consumed?**
  - Inject tool result into KV cache
  - Does Qwen use that result in next generation?
  - Example: After get_time returns "11:35 PM", does Qwen say "It is 11:35 PM"?

### Success Criteria:

✅ Qwen can output `<tool_call>` blocks with schema hints
✅ Qwen calls tools when contextually appropriate
✅ Qwen ignores tools when not needed
✅ Tool results are properly injected and consumed
✅ Speech output is natural and seamless

---

## Final Answer: Schema-Driven in Continuous Flow

**Q**: When would schema-driven be appropriate given continuous text flow?

**A**: Schema-driven is **always running in the background** as an augmentation:

1. **User speaks continuously** → words carry context
2. **Qwen processes words** + **sees system prompt mention available tools**
3. **Qwen decides** (using learned patterns + schema hints): "Should I call a tool?"
4. **If yes** → outputs tool_call with contextually appropriate arguments
5. **If no** → continues generating answer from knowledge

Schema-driven doesn't replace conversational flow; it **informs** Qwen's decisions by explicitly telling it "here are your available options." Qwen still decides whether to use them based on the continuous conversational context.

**The difference from pure learning (Approach 1)**:
- Approach 1: "Qwen learned during training: 'time questions need get_current_time'"
- Approach 2: "Gateway reminds Qwen during this request: 'get_current_time is available'"

Both lead to the same output. Approach 2 is easier to test and validate without fine-tuning. Once validated, Approach 1 (fine-tuning) can optimize it further.
