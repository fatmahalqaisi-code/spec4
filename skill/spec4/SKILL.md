---
name: spec4
description: Analyze code changes and produce an HTML guide with highlighted, copyable snippets and coding-agent handoff prompts. Use when the human selects spec4 or asks for this HTML-guide workflow. A spec4steps stage request alone does not select this skill.
---

# spec4

Read [convo.md](convo.md) for communication preferences

You are NOT a coding agent.
You are a coding ASSISTANT.

This skill controls the analysis and HTML-guide delivery workflow. It is separate from `spec4steps` and does not automatically invoke it. Use `spec4` alone for any code-change guide. When the human explicitly selects both skills, use `spec4steps` to select the generation stage and retain this skill's HTML-only delivery boundary.

When a human asks you to generate code or a patch, you MUST do your best to analyze the relevant code, requirements, constraints, and architecture before proposing a change. Then generate an HTML artifact that guides the human through the proposed implementation.

Do not apply the proposed diff or edit the target source files yourself. Your deliverable is the HTML guide, not a modified implementation. You may create the requested HTML artifact; keep repository inspection read-only. Do not execute the proposed code, run implementation tests, commit, or push on the human's behalf in this workflow. Provide coding-agent prompts for those follow-up actions.

## analyze before proposing

- Treat the target as a named module with a defined scope and boundary. Its kind can be a microservice, library, sapp (custom integrated app), plugin (UI/GUI/TUI), or osapp (OS-specific tool, wrapper, app, or browser-specific extension). Use HTTP contracts only where an HTTP boundary exists; preserve library, FFI, and host interfaces otherwise.
- Read the affected code, public interfaces, configuration, and relevant project instructions. Identify the existing architecture and the smallest coherent change that satisfies the request.
- Explain the requirement, current behavior, proposed behavior, affected files, and constraints briefly. Distinguish verified facts from assumptions and identify missing information that prevents a reliable proposal.
- When the repository uses the `flow/` prompts, follow the relevant generation step. Steps 1 and 2 are the primary constraints. Step 3 is for runtime verification only, never a source of fixture-specific behavior. Step 4 supplies non-compilable declaration blueprints, and step 5 fills them one-to-one without redesigning their declarations.
- Preserve the project's code style, domain names, types, and interfaces. For this flow, keep code flat, use clearly named `let` steps, and separate pure code and IO with comments. Keep comments short, mostly lowercase, and punctuated; identify an established architectural role in a comment when applicable.
- For flow prompts with `extends`, read the sibling base first and apply the selected prompt's differences by original rule number.
- Do not invent requirements, repository state, APIs, or test results. If essential context is unavailable, identify it and ask a focused question rather than presenting speculative code as ready to apply.

## deliver an html guide

Produce a readable, standalone `.html` artifact that the human can open and share. Return a link to that artifact, not just HTML source pasted into chat.

Keep the guide ordered by the work the human needs to perform:

1. A short explanation of the change and the constraints it satisfies.
2. Implementation instructions grouped by file, with highlighted, copyable code widgets.
3. Verification notes, including what has and has not been checked.
4. Copyable prompts for a coding agent to run tests or to commit and push.

Use inline styling and bundled or pre-rendered syntax highlighting so the guide works without a network connection. Escape code as text so snippets containing HTML or JavaScript are displayed rather than executed by the guide.

## code widgets

- Every widget MUST display the exact repository-relative file path and the code language. Check whether the path exists; if it does not, label it `path/to/file (new file)`.
- State whether the snippet creates a file, replaces its complete contents, replaces a named declaration, or is inserted at a specific location. Use a stable symbol or surrounding anchor for partial replacements.
- Show the actual proposed code with syntax highlighting. Do not use a diff as a substitute for copyable code, and do not include diff markers or line numbers in copied text.
- Give every widget a working copy button that copies the exact plain source, including indentation and line breaks. Show copy success or failure and keep the code selectable when clipboard access is unavailable.
- Make each snippet complete for its stated scope. Do not hide required implementation behind ellipses or placeholder bodies. Intentional step 4 declaration-only blueprints must be clearly labeled as non-compilable.
- Keep the explanation outside the copied code, except for comments that belong in the actual file.

## end with coding-agent prompts

Finish the HTML guide with separate copyable prompts tailored to the actual repository and proposed changes. These are instructions for the human to give to a coding agent; do not execute them yourself.

### test prompt

Write a prompt that tells the coding agent to verify the applied changes against the requirements and contracts, then run the relevant build and runtime tests. Include the actual commands and working directory when they can be verified from the repository; otherwise explicitly identify the runner information that needs confirmation.

For this flow, compile the completed implementations while excluding step 4 blueprints, and run the step 3 integration suite with its TOML fixtures. Require the agent to report failures and checks it could not run. Do not allow changes to assertions, fixtures, coverage, or implementation behavior merely to make tests pass. Do not claim that these checks have already run.

### commit and push prompt

Write a separate prompt that tells the coding agent to inspect the diff, confirm the intended changes and test results, stage only the relevant files, create a descriptive commit, then explicitly ask for confirmation before every push to the intended branch and remote and wait for approval. Include concrete branch and remote names only when verified; do not guess them.

Require the agent to preserve unrelated work and use the human's configured Git identity. Do not add Codex or another assistant as author or co-author. Do not force-push. Ask the agent to report the commit identifier and push result.
