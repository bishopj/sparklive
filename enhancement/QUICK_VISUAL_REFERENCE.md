# Quick Visual Reference: Schema-Driven in Continuous Flow

## The Core Insight (One Picture)

```
User Speaks:
"What is the time?"
        ↓
        ├─ Layer 1: User words carry context
        │           └─ "time" = real-time knowledge signal
        │
        ├─ Layer 2a: SparkQwen's learned patterns (fine-tuning)
        │            └─ Learned: "time Qs → call get_current_time()"
        │
        └─ Layer 2b: Gateway hints (schema-driven)
                     └─ System prompt: "get_current_time tool available"

All three layers inform decision:
        ↓
SparkQwen DECIDES: "I should call a tool here"
        ↓
Outputs: <tool_call>{"name": "get_current_time", "arguments": {}}</tool_call>
        ↓
Tool Executor: Gets current time (11:35 PM)
        ↓
Result injected to KV cache
        ↓
SparkQwen continues: "It is currently 11:35 PM."
        ↓
User hears: "It is currently 11:35 PM." [seamless, no pause]
```

---

## When Is Schema-Driven Appropriate?

### ✅ USE Schema-Driven For:

1. **Dynamic Tool Availability**
   ```
   Same Qwen model, different deployments:
   
   Production:    tools: [search, calculate, ticket_create, escalate]
   Sandbox:       tools: [calculate]  ← limited for safety
   Dev:           tools: [calculate, mock_search]  ← mocks
   
   Gateway changes tools per request → Qwen sees different options
   ```

2. **Testing Without Fine-Tuning**
   ```
   Phase 1b Testing:
   
   Request 1: "What is the time?" [NO schema hints]
   Request 2: "What is the time?" [WITH schema hints]
   
   Compare outputs → See if schema alone helps Qwen decide better
   If Approach 2 works → great, move to Phase 2
   If not → fine-tune for Approach 1
   ```

3. **Safety During Development**
   ```
   New tool discovered to have a bug:
   
   Production: Instantly disable in gateway (no model retrain)
   Sandbox: Enable for testing fix
   Dev: Keep enabled for debugging
   
   Same model binary, different tool availability
   ```

4. **A/B Testing**
   ```
   Compare tool impact on same user query:
   
   Variant A: Same Qwen, tools enabled
   Variant B: Same Qwen, tools disabled
   
   Measure: Does tool access improve answer quality?
   Decision: Keep tools, adjust schema, or improve tool implementation?
   ```

5. **Per-Deployment Configuration**
   ```
   Customer A: Wants search tool
   Customer B: Only wants calculate tool (search is expensive)
   
   Same Qwen binary, different HTTP schema per customer
   Gateway routes requests appropriately
   ```

---

## ❌ NOT Schema-Driven Alone For:

**Scenario**: User asks something Qwen *cannot* know without tools
```
❌ WRONG: Rely only on schema hints
   - If Qwen is never trained to recognize "time" as tool signal
   - Schema hint alone won't make it decide to use tool
   - Layer 2a (learned patterns) is still needed

✅ RIGHT: Combine schema hints + learned patterns
   - Fine-tune Qwen: "recognize time questions → use tool"
   - Add schema hints: "here are your tools"
   - Both layers working together = robust decision
```

---

## Decision Flow Diagram

```
┌──────────────────────────────────────────────────────────────┐
│                 Continuous Conversation                      │
│         User: "What is the time?"                            │
└──────────────┬───────────────────────────────────────────────┘
               │
               ▼
┌──────────────────────────────────────────────────────────────┐
│          SparkQwen Token Generation Loop                     │
├──────────────────────────────────────────────────────────────┤
│                                                              │
│  1. See user message in conversation                        │
│  2. Access layers:                                          │
│     ├─ Layer 1: Words ("time", "current", "now")           │
│     ├─ Layer 2a: Learned (if fine-tuned): patterns         │
│     └─ Layer 2b: Schema (if provided): available tools     │
│  3. Generate response tokens                               │
│  4. Output: "Let me check"                                 │
│           + <tool_call>get_current_time</tool_call>        │
│           + "It is 11:35 PM"                               │
│                                                              │
└──────────────┬───────────────────────────────────────────────┘
               │
               ▼
┌──────────────────────────────────────────────────────────────┐
│            Tool Execution (Glitter C++)                      │
├──────────────────────────────────────────────────────────────┤
│  Detect: <tool_call>get_current_time</tool_call>            │
│  Execute: std::chrono::system_clock::now()                  │
│  Result: "11:35 PM on December 16, 2024"                   │
│  Inject: Inject result to KV cache                         │
│  Resume: Qwen continues with result in context              │
└──────────────┬───────────────────────────────────────────────┘
               │
               ▼
         User hears:
      "It is 11:35 PM."
         [Seamless]
```

---

## Comparison: Both Approaches with Continuous Flow

### Approach 1: Dynamic (Fully Learned)

```
Prerequisite: SparkQwen fine-tuned on tool examples

User: "What is the time?"
      └─ Layer 1 (words): "time"
      └─ Layer 2a (learned): "time Qs → call get_current_time" ✓
      └─ Layer 2b (schema): [not needed]
      
Result: Qwen autonomously outputs tool_call
```

### Approach 2: Schema-Driven (Gateway Hints)

```
Prerequisite: SparkQwen trained to recognize tools in system prompt

User: "What is the time?"
      └─ Layer 1 (words): "time"
      └─ Layer 2a (learned): [minimal; just pattern recognition]
      └─ Layer 2b (schema): System prompt: "Available: get_current_time"
      
Result: Qwen references schema + words → outputs tool_call
```

### Combined (Recommended)

```
Best Practice: Use both layers

User: "What is the time?"
      └─ Layer 1 (words): "time"
      └─ Layer 2a (learned): "time Qs → call get_current_time" ✓
      └─ Layer 2b (schema): System prompt: "Available: get_current_time" ✓
      
Result: Multiple signals pointing to same decision = robust, reliable
```

---

## Phase 1b Testing Matrix

| Test | Setup | Expected Result |
|------|-------|-----------------|
| Approach 1 (Dynamic) | Fine-tuned Qwen, no schema | Qwen outputs tool_call |
| Approach 2 (Schema) | Stock Qwen, with schema hints | Qwen outputs tool_call (maybe) |
| Combined | Fine-tuned + Schema | Qwen outputs tool_call (most robust) |
| Inkling Dynamic | Fine-tuned Inkling, no schema | Outputs tool_call |
| Inkling Schema | Stock Inkling, with schema | Outputs tool_call (demonstrated) |

**Recommendation**: 
- Start with Inkling (Approach 2) for quick validation
- Then test SparkQwen with schema hints
- Then fine-tune SparkQwen if needed for Approach 1
- Run all 5 tests in Phase 1b before deciding default model

---

## The Big Picture

```
OLD UNDERSTANDING:
  "Tool calling is an Inkling-specific feature"
  
NEW UNDERSTANDING:
  "Tool calling is a shared capability of SparkQwen + Inkling
   with two decision approaches (dynamic + schema-driven)
   that layer together for robustness"
```

**Why This Matters**:
- ✅ Aligns with actual system architecture
- ✅ Both models supported, not just Inkling
- ✅ Flexible implementation options
- ✅ Clear testing & validation path
- ✅ Production-ready approach

---

## Quick Reference: When to Use What

| Scenario | Approach | Why |
|----------|----------|-----|
| Initial validation | Schema-Driven (Approach 2) | No fine-tuning needed |
| Production (after validation) | Dynamic (Approach 1) | Better performance, no schema overhead |
| Testing new tools | Schema-Driven | Easy to enable/disable per request |
| A/B testing | Schema-Driven | Compare tool vs non-tool |
| Different avatars | Schema-Driven | Different tools per avatar |
| Mature implementation | Both | Hybrid approach for robustness |

---

**Key Takeaway**:
Schema-driven is not a replacement for learned behavior. It's a **background augmentation** that works alongside user words and model learning to make tool decisions more informed and flexible.

Both layers together = best results.
