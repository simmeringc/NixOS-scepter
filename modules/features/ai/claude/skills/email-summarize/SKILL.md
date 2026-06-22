---
name: email-summarize
description: Analyze and summarize an email chain. Extract key decisions, action items, sender/recipient context, and timeline. Use when the user provides email content (forwarded chain, copy-pasted thread) and asks for a summary.
user-invocable: true
---

Analyze the following email chain: $ARGUMENTS

Read the full chain carefully, then produce a concise breakdown:

## Instructions

1. **Identify participants** — list each person and their role/relationship if discernible from context or signatures.

2. **Timeline** — reconstruct the chronological order of messages (email chains are usually newest-first, so read bottom-up).

3. **Summary** — in 3-5 sentences, explain what the thread is about and how it got to its current state. Write in plain language, not corporate speak.

4. **Action items for me** — list every explicit or implied ask directed at me. Be specific about what's being requested and any deadlines mentioned. If something is ambiguous, flag it as "likely ask" vs "definite ask."

5. **Key details** — call out anything I should be aware of: decisions already made, commitments others made on my behalf, tone/tension worth noting, or context that could matter for my response.

6. **Suggested next step** — based on the asks and current state, recommend what I should do next (reply, schedule a call, loop someone in, etc.).

## Formatting rules

- Use short, direct language. No filler.
- If the chain is simple, keep the output short. Don't pad it out.
- Quote specific lines from the emails when referencing claims or asks so I can verify.
