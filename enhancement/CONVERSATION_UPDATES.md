Two separate constraints are working together to produce a conversation behaviour inwhich the avatar when asked to tell a story tells only the start of a story and then asks the user to finish it.

1. The system prompt

Look at this instruction:

Keep replies natural, warm, concise, and spoken
(usually 1-3 short sentences...)


That's quite restrictive.

When you ask Mira to tell a story, she's simultaneously being instructed to:

Tell you a story.
Restrict her answer to approximately three sentences.

A plausible way for the model to reconcile those instructions is to begin a story and invite you to continue it.

That doesn't prove this is why she does it, but it's a strong explanation.

2. The token limit

All five avatars have:

max_tokens: 220


So even if Mira decides to tell a longer story, the generation ceiling is low.

The combination of a three-sentence instruction and a 220-token ceiling is unnecessarily restrictive.

3. My recommendation

I'd make two changes.

A. Improve the default voice prompt

Replace:

DEFAULT_VOICE_SYSTEM_PROMPT = (
    "You are speaking live face-to-face in a real-time voice and video conversation. "
    "Keep replies natural, warm, concise, and spoken (usually 1-3 short sentences, no markdown, "
    "bullet lists, or code blocks unless asked). You may occasionally use subtle inline speech cues "
    "like [laughs], [sighs], or [whispering] when they genuinely fit the moment. A tone cue such as "
    "[whispering] or [excited] holds until you write another one; [normal] returns to your usual voice."
)


With:

DEFAULT_VOICE_SYSTEM_PROMPT = (
    "You are speaking live face-to-face in a real-time voice and video conversation. "
    "Speak naturally, warmly, and conversationally, as a thoughtful person would. "
    "For casual exchanges, keep responses reasonably concise, but adapt their length "
    "to the question and the listener's instructions. "
    "When asked to explain something, provide sufficient detail to answer properly. "
    "When asked to tell a story, tell a complete story with a beginning, development, "
    "and satisfying conclusion. Do not invite the listener to finish the story unless "
    "they specifically request collaborative storytelling. "
    "Do not artificially shorten responses or ask unnecessary follow-up questions. "
    "Respond in the language the listener is using unless explicitly asked otherwise. "
    "Avoid markdown, bullet lists, and code blocks unless requested. "
    "You may occasionally use subtle inline speech cues like [laughs], [sighs], "
    "or [whispering] when they genuinely fit the moment. "
    "A tone cue such as [whispering] or [excited] holds until you write another one; "
    "[normal] returns to your usual voice."
)


This preserves the conversational character without imposing an arbitrary sentence limit.

We are after an instructionlike:

"Speak naturally and conversationally, with warmth and personality. Keep ordinary exchanges reasonably concise. However, when asked to tell a story, explain something in detail, or complete a task, provide a complete response rather than stopping early or asking the listener to finish it. Ask follow-up questions only when they genuinely help the conversation."

B. Increase the default token allowance

In bridge/minds.py, change:

"max_tokens": max(16, min(4096, int(brain.get("max_tokens", 220))))


to:

"max_tokens": max(16, min(4096, int(brain.get("max_tokens", 1024))))


However, that change alone won't affect existing avatars.

Their saved configurations explicitly contain 220.

We would need to update those saved values separately.

4. One important implementation detail

Your gateway runs inside:

sparklive-gateway:latest


Editing /workspace/sparklive/bridge/adapters.py on the host won't necessarily update the code inside the existing Docker image.

We would need to rebuild the gateway image or confirm that its source directory is bind-mounted.

Also, changing minds.json directly while the gateway is running could be overwritten by the application's in-memory MindStore.

I'd prefer using the existing Mind API or Studio interface to update the saved token limits.

5. What I suggest next

Before changing anything, let's check whether Studio already exposes a maximum-token setting.

If it does, we can immediately increase Mira's allowance to 1,024 without modifying code.

Then we can separately improve the default voice prompt and rebuild the gateway.

That keeps the changes isolated and lets us determine which one improves her behaviour.

My preference is to fix the prompt first, then increase the token limit. The prompt is clearly encouraging short answers, whereas the token limit merely imposes a ceiling.

We should also preserve the original prompt in Git so we can compare the conversational behaviour before and after the change.

DISCUSSION:

1,024 tokens is a much more practical default, particularly for a model as capable and fast as our Qwen4.

But I think we can do something more interesting than simply increasing a fixed limit.

1. What the code tells us

We've identified three different defaults:

Location	Default
bridge/minds.py	220 tokens
OpenAI-compatible adapter	256 tokens
Anthropic adapter	320 tokens

The important one for Mira is:

"max_tokens": max(16, min(4096, int(brain.get("max_tokens", 220))))

Because Mira has a saved Mind, this value is passed into her adapter configuration.

So even though the adapter defaults to 256, Mira's saved configuration may be restricting her to 220.

We should inspect her actual saved value before changing anything.

2. A better design: Adaptive response length

I'd separate the maximum permitted response from the desired conversational length.

For example:

| Conversation type	| Suggested length |
| Greetings and casual conversation	| 50–150 tokens |
| Ordinary questions	| 150–400 tokens |
| Technical explanations	| 400–1,024 tokens |
| Stories and detailed explanations	| 1,024–2,048 tokens |
| Explicitly requested long responses	| Up to 4,096 tokens |

These would be guidelines rather than rigid limits.

The model should normally decide how much to say based on the request.

Why this matters

If we simply set:

max_tokens = 1024
 

that doesn't instruct Qwen4 to produce 1,024 tokens.

It merely allows it to generate up to that number.

A good system prompt can still encourage short conversational replies while permitting complete stories and explanations.

That's probably the simplest approach initially.

3. Interactive control

Your suggestion of changing the limit during a conversation is also feasible.

For example:

"Mira, give me the detailed version."

Or:

"Tell me a complete five-minute story."

There are two possible implementations.

Option A: Prompt-controlled length

Set the default ceiling to 1,024 or 2,048 tokens and instruct the model to adjust its response length according to the user's request.

Advantages:

No additional code.
No extra inference calls.
Minimal latency impact.

Limitation:

The model cannot exceed the configured ceiling.

Option B: Application-controlled length

Have the bridge recognise instructions such as:

"Give me the short version."
"Explain in detail."
"Tell me a long story."

It could then dynamically adjust max_tokens for that request.

Advantages:

More precise control.
Can permit longer responses when explicitly requested.
Doesn't require every conversation to have a large generation allowance.

Disadvantages:

Requires changes to the bridge.
Needs careful handling of conversational context.
Adds complexity to the request-processing pipeline.

I'd start with Option A, then consider Option B if we find it necessary.