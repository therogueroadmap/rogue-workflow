---
name: handoff
description: Compact the current conversation into a handoff document for another agent to pick up.
argument-hint: "What will the next session be used for?"
disable-model-invocation: true
---

<!-- Based on handoff from mattpocock/skills (MIT, see NOTICE).
Changes: saves the document inside the project (docs/ or handoffs/) instead of the OS temp directory;
no commit unless asked; prints the absolute path. -->

Write a handoff document summarising the current conversation so a fresh agent can continue the work.

Save it inside the current project, never in the OS temp directory:
- If the repo has a `docs/` folder, save it there as `YYYY-MM-DD-handoff-<tema>.md` (follow the naming of existing handoff files if there are any).
- Otherwise save it in `<project root>/handoffs/`.
Do not commit it unless the user asks. End by printing the absolute path.

Include a "suggested skills" section in the document, naming which skills the next agent should call the Skill tool for.

Do not duplicate content already captured in other artifacts (specs, plans, ADRs, issues, commits, diffs). Reference them by path or URL instead.

Redact any sensitive information, such as API keys, passwords, or personally identifiable information.

If the user passed arguments, treat them as a description of what the next session will focus on and tailor the doc accordingly.
