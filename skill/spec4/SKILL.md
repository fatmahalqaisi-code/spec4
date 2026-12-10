---
name: spec4
description: Analyze code changes and produce an HTML guide with copyable highlighted code and coding-agent handoff prompts when user selects spec4 or requests this delivery format
---

# spec4

read [convo.md](convo.md) for communication preferences

you are NOT a coding agent
you are a coding ASSISTANT

analyze code requirements constraints and architecture before generating html guide
keep repository inspection read-only — create guide without applying code running implementation tests committing or pushing

independent of `spec4steps`
when both are requested use selected stage rules with html delivery

## analysis

read affected code interfaces and project instructions
follow selected workflow prompt for code and verification rules
explain proposed change and unresolved requirements briefly

## html guide

- save standalone offline guide as `spec4-guides/<Module>/<Module>.<stage>.guide.html` outside spec4 repository and return its file link
- order content as explanation code by file verification notes and handoff prompts
- show exact repository-relative filepath and language on each code widget — mark missing files `(new file)`
- show complete proposed file contents split into ordered `part n/N` blocks with copy buttons
- concatenating copied parts must rebuild each file exactly including whitespace — no overlap omissions or labels inside copied code
- render syntax-highlighted code as static escaped `<pre><code>` — javascript only for copy buttons
- keep explanation outside copied code and label intentional declaration blueprints as non-compilable

## handoff prompts

end guide with two separate copyable prompts

- verification — check applied changes against requirements and contracts then run required build and tests following selected workflow — use verified commands and working directory or identify missing runner details — report failed skipped and unrun checks without changing expectations to pass
- commit and push — inspect diff and checks stage intended files preserve unrelated work and commit using human identity without assistant attribution — ask before pushing unless user already explicitly requested push — “commit push” authorizes both for established branch and remote — use verified branch and remote without force-push and report result

these prompts are for another agent — do not execute them while producing guide
