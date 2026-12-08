# spec4

swe workflow for sapiens4

workspace for module specs, contracts, tests, fixtures, and type signatures

speed up development

control behavior through specs and contracts

structure generation and runtime verification

## workflow

specification → contract → integration tests → declaration blueprints → implementation

- steps 1 and 2 define behavior and constraints
- step 3 verifies runtime behavior
- step 4 generates non-compilable declaration blueprints
- step 5 copies declarations 1:1 and adds implementation bodies

steps 2–5 put required rules first, optional guidance and omissions last

haskell prompts define shared s4/s5 rules

purescript prompts extend them with language differences only

## repository layout

| path | purpose |
| --- | --- |
| `flow/` | generation prompts and rules |
| `modules/` | sapiens4 module specs, contracts, tests, fixtures, and signatures |
| `skill/` | assistant skills for using workflow through chat |

## modules

`<Module>` means module name in filenames and namespaces

| kind | scope |
| --- | --- |
| `microservice` | scoped http/s server on localhost or remote host |
| `library` | reusable haskell or purescript code, or C/C++ and javascript through ffi |
| `sapp` | custom app integrated into system |
| `plugin` | plugin for ui, gui, or tui |
| `osapp` | os-specific tool, wrapper, app, or browser-specific extension |

keep module name, kind, scope, and interfaces consistent across all five steps

module can contain multiple source files

keep blueprint → implementation mapping 1:1

contracts follow actual boundaries: public functions, http endpoints, ffi, or host interfaces

only require http when module needs it

label http boundaries explicitly: `localhost HTTP` or `remote HTTPS`

choose module kind and implementation language separately

s4 and s5 target haskell or purescript

other languages integrate through declared ffi or host boundaries

| artifact | path or mapping |
| --- | --- |
| specification | `<Module>.spec.lean` |
| contract | `<Module>.contract.lean` |
| integration tests | `<Module>.test.lean` |
| fixtures | `fixtures/<Module>/` |
| haskell blueprint → implementation | `<Module>._.hs` → `<Module>.hs` |
| purescript blueprint → implementation | `<Module>._.purs` → `<Module>.purs` |

## skills

skills = saved instructions selected by name

`flow/` defines workflow

skills help use it through chat

| skill | output |
| --- | --- |
| `spec4` | html guide with highlighted, copyable snippets and file paths — no source edits |
| `spec4steps` | project files for selected workflow stage |

use separately or together

examples below use codex syntax

see [install](#install) for other clients

## spec4

open project and send

```text
$spec4
analyze authentication module
propose password reset within declared scope
return html guide with copyable code
keep source files unchanged
```

guide includes file paths, new-file labels, and test or commit/push prompts

## spec4steps

chat messages, not terminal commands

`s1` through `s5` select stages

| message | output |
| --- | --- |
| `$spec4steps s1` | module scope, behavior, and constraints in lean |
| `$spec4steps s2` | public inputs, outputs, constraints, and boundaries |
| `$spec4steps s3` | integration tests and toml fixtures |
| `$spec4steps s4 hs` | non-compilable `*._.hs` blueprints |
| `$spec4steps s5 hs` | `.hs` implementations copied 1:1 from blueprints |

use `purs` instead of `hs` for purescript

start with module details

```text
$spec4steps s1
module: Tasks
target: modules/module_one
kind: microservice
scope: add, complete, and delete tasks
transport: localhost HTTP
ask about missing requirements before choosing behavior
```

review output

request corrections if needed

continue in same chat

```text
$spec4steps s2
use step 1 specification for modules/module_one
```

request s3, s4, and s5 separately

keep target module consistent

s3 can generate tests before implementation exists

runtime checks stay pending until implementation is available

s4 blueprints intentionally do not compile

s5 adds bodies, builds implementation, and runs s3 checks

steps 1 and 2 govern behavior

never hardcode fixture answers or weaken requirements to pass tests

## combine skills

```text
$spec4 $spec4steps s4 purs
use existing specification and contract for modules/module_one
show declaration blueprints in html guide
```

`spec4steps` selects content

`spec4` selects html delivery

source edits and test execution remain follow-up instructions

## install

paste into your coding agent

```text
install spec4 and spec4steps from https://github.com/fatmahalqaisi-code/spec4

skill folders
- skill/spec4
- skill/spec4steps

detect your coding-agent environment
install into its supported skill directory for current project
include complete folders and bundled references
verify both skills are available
show how to invoke spec4 and spec4steps s1 through s5
```

## skill packages

- `skill/spec4/SKILL.md` — html-guide instructions
- `skill/spec4steps/SKILL.md` — stage selection and workflow rules
- `skill/spec4steps/references/` — bundled stage prompts

edit prompt sources in `flow/`

keep bundled references synchronized before installing or updating skills
