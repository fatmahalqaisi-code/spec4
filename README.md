# spec4

**spec4 is the software engineering workflow for sapiens4.** This repository is the workspace for the specifications, contracts, integration tests, fixtures, and type-signature blueprints of sapiens4 modules.

Its purpose is to speed up development while keeping the process controlled and structured. Module requirements and constraints are defined before implementation, carried into public contracts and type signatures, and checked through integration tests.

The workflow follows five stages:

**specification → contract → integration tests → declaration blueprints → implementation**

Steps 1 and 2 govern implementation behavior. Step 3 verifies runtime behavior. Step 4 supplies non-compilable declaration blueprints that step 5 copies one-to-one and fills with implementation bodies.

## repository layout

| Directory | Purpose |
| --- | --- |
| `flow/` | Generation prompts and rules for the five development stages. |
| `modules/` | Workspace for the specifications, contracts, tests, fixtures, and signatures of individual sapiens4 modules. |
| `skill/` | Separate assistant skills that help use the workflow from a chat. |

## modules are the unit of work

The workflow is organized around a **module** with a defined scope and public boundary. `<Module>` means the module's name in generated filenames and namespaces.

| Module kind | Meaning |
| --- | --- |
| `microservice` | An HTTP(S) server with a defined scope of functionality, hosted on localhost or a remote host. Its contract explicitly identifies the transport. |
| `library` | A reusable library in Haskell (`.hs`), PureScript (`.purs`), or another language such as C, C++, or JavaScript through a declared FFI boundary. |
| `sapp` | A custom application integrated into the system. |
| `plugin` | A plugin for a UI, GUI, or TUI. |
| `osapp` | An OS-specific tool, wrapper, or application. Browser-specific extensions also belong in this category. |

Keep the module's name, kind, scope, and integration boundary consistent across all five steps. A module can contain several source files; any planned split still preserves the one-to-one relationship between each step 4 blueprint and its step 5 implementation.

Contracts describe the boundary the module actually exposes: HTTP endpoints, public library functions, FFI, or host integration and lifecycle interfaces. A library or plugin does not need an HTTP server unless its requirements call for one. Every HTTP boundary is explicitly labeled localhost HTTP or remote HTTPS under this workflow's transport rules.

The current s4 and s5 commands target Haskell or PureScript. Other languages participate through the declared FFI or host boundaries; a module kind does not select its implementation language automatically.

Generated names use `<Module>.spec.lean`, `<Module>.contract.lean`, `<Module>.test.lean`, and `fixtures/<Module>/`. Step 4 and step 5 map `<Module>._.hs` to `<Module>.hs`, or `<Module>._.purs` to `<Module>.purs`.

## skills for using the workflow

The workflow is defined by the prompts in `flow/`. Skills provide a convenient way to use it from a chat. A skill is a saved set of instructions: select its name instead of pasting those instructions every time.

This repository provides two separate skills:

| Skill | What it does |
| --- | --- |
| `spec4` | Analyzes a code-change request and produces an HTML guide with highlighted, copyable snippets. It does not apply the proposed changes. |
| `spec4steps` | Generates the stage you select in the five-step development workflow. It can create the requested project files. |

Use either skill independently. Select both when you want a workflow stage presented as an HTML guide.

## use spec4 for a guide

Open the project you want to work on, then send a message like this:

```text
$spec4
Analyze the authentication module and propose password reset within its scope.
Generate an HTML guide with copyable code. Do not edit the source files.
```

Describe your real module, its kind, and the requested behavior in place of the example. The guide includes file paths, new-file labels, and prompts you can give a coding agent to run tests or commit and push.

## use spec4steps for the five stages

These are messages to type into the chat, not terminal commands. `s1`, `s2`, and the other stage names are arguments to the `spec4steps` skill.

| Message | Result |
| --- | --- |
| `$spec4steps s1` | Lean specification: the module's scope, behavior, and constraints. |
| `$spec4steps s2` | Lean module contract: public inputs, outputs, constraints, and applicable transport or host boundary. |
| `$spec4steps s3` | Integration tests and TOML fixture data. |
| `$spec4steps s4 purs` | PureScript declaration blueprints named `*._.purs`. |
| `$spec4steps s5 purs` | Working `.purs` implementations based one-to-one on the blueprints. |

For Haskell, replace `purs` with `hs` in s4 and s5. Include the target module, its kind, and scope when they are not already clear from the conversation.

Start with a real module description, for example:

```text
$spec4steps s1
Module: Tasks.
Target: modules/module_one.
Kind: microservice.
Scope: users can add, complete, and delete tasks.
Transport: localhost HTTP.
Ask me about missing requirements or constraints before choosing behavior.
```

Review the specification and request corrections as needed. When ready, continue in the same chat:

```text
$spec4steps s2
Use the step 1 specification for modules/module_one.
```

Then request s3, s4, and s5 individually, keeping the same target. Step 3 can generate the tests before the implementation exists; the runtime checks remain pending until there is an implementation to exercise. Step 4 blueprints intentionally do not compile. Step 5 fills in their bodies, builds the implementation, and uses step 3 for runtime verification.

Steps 1 and 2 always govern behavior. Passing a test is not permission to change their requirements or hardcode fixture answers.

## use both skills together

```text
$spec4 $spec4steps s4 purs
Use the existing specification and contract for modules/module_one.
Present the proposed declaration blueprints in an HTML guide.
```

Here `spec4steps` chooses what to generate, while `spec4` controls how to deliver it. The result is an HTML guide; source changes and test execution become follow-up instructions.

## install the skills on another computer

Ask the skill installer in Codex:

```text
$skill-installer
Install both skills from https://github.com/fatmahalqaisi-code/spec4:
- skill/spec4
- skill/spec4steps
```

Once installed, mention `$spec4` or `$spec4steps`, or choose the skill in the skill picker. If a newly installed skill does not appear, restart the app and try again. You can ask `$spec4steps help` for the command list.

The skill packages are independent:

```text
skill/
  spec4/
    SKILL.md
  spec4steps/
    SKILL.md
    references/
      step_1.spec.lean.yaml
      step_2.contract.lean.yaml
      step_3.test.lean.yaml
      step_4.declarative.hs.yaml
      step_4.declarative.purs.yaml
      step_5.implementation.hs.yaml
      step_5.implementation.purs.yaml
```

The files under `flow/` are the authoring source for the stage prompts. Keep the bundled copies under `skill/spec4steps/references/` synchronized when those prompts change, so installation includes the current workflow.
