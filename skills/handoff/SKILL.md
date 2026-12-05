---
name: handoff
description: Compact the current conversation into a handoff for another agent to pick up: a full document by default, or only a short continuation prompt with --prompt.
argument-hint: "[--prompt] What will the next session be used for?"
disable-model-invocation: true
---

<!-- Based on handoff from mattpocock/skills (MIT, see NOTICE).
Changes: saves the document inside the project (docs/ or handoffs/) instead of the OS temp directory;
no commit unless asked; prints the absolute path; adds a short prompt mode (--prompt) that prints
a continuation prompt in the chat instead of writing a file. -->

## Mode

- **Document (default):** write a handoff document, as described below.
- **Prompt:** print only a short continuation prompt. Use it when the arguments contain `--prompt` or `--corto`, or when they clearly ask for just a prompt (for example "give me a prompt to continue X", "solo un prompt"). If unsure, use the document mode.

Remove the flag from the arguments before using them. What remains describes what the next session will focus on; tailor the output to it in both modes. If nothing remains, summarise what the conversation was working on.

Both modes: do not duplicate content already captured in other artifacts (specs, plans, ADRs, issues, commits, diffs), reference them by path or URL instead. Redact any sensitive information, such as API keys, passwords, or personally identifiable information.

## Document mode

Write a handoff document summarising the current conversation so a fresh agent can continue the work.

Save it inside the current project, never in the OS temp directory:
- If the repo has a `docs/` folder, save it there as `YYYY-MM-DD-handoff-<tema>.md` (follow the naming of existing handoff files if there are any).
- Otherwise save it in `<project root>/handoffs/`.
Do not commit it unless the user asks. End by printing the absolute path.

Include a "suggested skills" section in the document, naming which skills the next agent should call the Skill tool for.

## Prompt mode

Do not create any file and do not commit. The prompt must stand out from the rest of the output, so present it exactly like this:

1. One label line in bold, in the conversation's language, for example `**Prompt para la nueva sesión:**`.
2. The prompt as a block quote with every line in italic code: each line is `> *` + backtick + the line + backtick + `*`, and each blank line between paragraphs is a lone `>`. Example of one line, written here with a placeholder: `> *`<line of the prompt>`*`.
3. Nothing after the last quoted line. Do not add "ready to copy" or any other closing line: it blends into the prompt.

Write the prompt as plain text: no Markdown headings, bold or horizontal rules, and no backticks of its own (write paths, branches and commands bare), because a backtick would close the inline code on that line. Keep each line a single physical line.

The prompt is an instruction addressed to the fresh agent, 5 to 15 lines, in the language the conversation used, with:
- **Goal:** what is being done and why.
- **State:** what is already done and what is half-done or decided.
- **Next step:** the first concrete action to take.
- **References:** paths or URLs of the artifacts to read (spec, plan, handoff, branch, key files).

Name a skill only if the next agent must call it to do the work.
