---
name: spec4steps
description: Generate one selected stage of a spec-driven development workflow. Use s1 for Lean specifications, s2 for API contracts, s3 for integration tests and TOML fixtures, s4 hs or purs for declaration blueprints, and s5 hs or purs for implementations. This skill is independent of spec4's HTML-guide workflow.
---

# spec4steps

Select and carry out the requested generation stage using the corresponding YAML prompt. `s1` through `s5` are arguments to this one skill, not separate skill names.

This skill is independent of `spec4`. Do not load or invoke `spec4` automatically. By itself, `spec4steps` generates the selected stage's project artifacts within the human's requested scope. If the human explicitly invokes both skills, follow the selected step's content rules but deliver its proposed files through `spec4`'s HTML guide without modifying project source or running implementation tests.

## select one stage

Accept prompts such as `$spec4steps s1 ...` or `$spec4steps s4 purs ...`. If the human asks for help, invokes the skill without a stage, or is unfamiliar with skills, explain the five commands briefly and ask which module or stage they want. Do not start generating an unspecified stage.

| Command | Read this prompt | Required inputs | Produce |
| --- | --- | --- | --- |
| `s1` | [step 1](references/step_1.spec.lean.yaml) | Module name, kind, scope, requirements, and relevant existing code. | Lean specification types, signatures, and declarative rules. |
| `s2` | [step 2](references/step_2.contract.lean.yaml) | Step 1 specification and boundary requirements. | Lean module contracts with typed inputs, outputs, constraints, and the applicable transport or host boundary. |
| `s3` | [step 3](references/step_3.test.lean.yaml) | Step 1 specification and step 2 contracts. | Integration tests and TOML fixtures covering user, falls, and edge scenarios. |
| `s4 hs` | [Haskell step 4](references/step_4.declarative.hs.yaml) | Step 1 specification and step 2 contracts. | Non-compilable `*._.hs` declaration blueprints. |
| `s4 purs` | [PureScript step 4](references/step_4.declarative.purs.yaml) | Step 1 specification and step 2 contracts. | Non-compilable `*._.purs` declaration blueprints. |
| `s5 hs` | [Haskell step 5](references/step_5.implementation.hs.yaml) | steps 1 and 2 and matching Haskell blueprints | One-to-one `.hs` implementations. |
| `s5 purs` | [PureScript step 5](references/step_5.implementation.purs.yaml) | steps 1 and 2 and matching PureScript blueprints | One-to-one `.purs` implementations. |

Accept `haskell` as `hs` and `purescript` as `purs`. For s4 or s5 without a language, use a language already chosen for this module or identified unambiguously by its existing artifacts. Otherwise ask which language to use; do not generate both by default.

## module scope

`<Module>` names the unit being specified, tested, declared, and implemented. Keep its identity and scope consistent across stages. Supported module kinds are:

- `microservice`: an HTTP(S) server with a defined scope, hosted on localhost or a remote host.
- `library`: reusable Haskell, PureScript, or other-language code such as C/C++ or JavaScript through a declared FFI boundary.
- `sapp`: a custom application integrated into the system.
- `plugin`: a plugin for a UI, GUI, or TUI.
- `osapp`: an OS-specific tool, wrapper, application, or browser-specific extension.

Use an established module kind or infer it from unambiguous project context. Ask when its scope or integration boundary is unclear. Do not turn a library, sapp, plugin, or osapp into an HTTP service without a requirement. Use the actual public functions, host interfaces, lifecycle, or FFI as its contract and test boundary.

Module kind and implementation language are separate choices. The current s4 and s5 commands target Haskell and PureScript; other languages integrate through the declared FFI or host boundary. Planned submodules remain inside the module's scope and retain the step 4 to step 5 file mapping.

## load the instructions and context

- start s5 implementation in fresh context without step 3 tests fixtures expected results or history containing them
- give step 3 only to separate verification agent which generates and runs executable tests after implementation
- Read the selected YAML prompt in full before generating its artifacts. Load other stage prompts only when needed to understand an upstream dependency.
- For `extends`, read the named sibling prompt first. PureScript excerpts override the corresponding Haskell details by original rule number; inherit all other instructions and generate only PureScript artifacts.
- The bundled references are portable copies of this workflow's `flow/` prompts. If the human explicitly selects a project's own version of a prompt, use that version for the current task and identify the choice. Do not silently replace the bundled workflow with an unrelated project's instructions.
- Resolve target module paths against the human's project, not against this installed skill's directory. Reuse an established target such as `modules/module_one`; ask when the target is genuinely ambiguous.
- Inspect existing upstream artifacts, relevant source, and project instructions. If an input is missing or contradictory, identify the missing requirement or prerequisite stage. Do not invent an upstream artifact or silently run additional stages.
- Do not edit the YAML prompt templates or the installed skill while carrying out a generation request.

## preserve the workflow's constraints

- Steps 1 and 2 are authoritative. Preserve their requirements, constraints, schemas, transports, and observable behavior.
- Step 3 is for runtime verification only. Do not derive implementation behavior from expected fixture values or weaken tests to make an implementation pass.
- Step 4 produces intentionally non-compilable declaration blueprints. Keep them outside build inputs and do not fill their bodies during s4.
- Step 5 copies the matching step 4 declarations one-to-one and fills their bodies. If a blueprint contradicts steps 1 or 2, resolve that upstream conflict before implementation.
- Apply the selected prompt's flat code, naming, comment, and pure/IO section rules. Keep PureScript as close to Haskell as its native language permits.
- Preserve the human's existing edits. Generating a stage does not by itself authorize unrelated refactoring, a commit, or a push.

## finish the selected stage

Report the artifacts produced, checks actually performed, and any unresolved requirement. Do not claim that runtime tests passed when only test files were generated or typechecked. If s3 is generated before the implementation exists, report that runtime verification is pending. Perform s5's required build and runtime checks when the implementation and environment are available; identify any missing prerequisite honestly.

Suggest the next stage as a short copyable chat prompt using the same target and language. Stop after the requested stage unless the human explicitly asked for several stages. When combined with `spec4`, put proposed artifacts and follow-up checks in the HTML guide and let the human choose when to apply them.
