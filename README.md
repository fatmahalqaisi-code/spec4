# spec4

swe workflow for sapiens4

specs and signatures for controlling and structuring module development

## repository rules

keep and commit module artifacts only inside `modules/`

allowed: specifications contracts executable Lean4 tests TOML fixtures and declaration signatures

implementation belongs in a separate repository for each module

use `spec4` skill to produce an html guide and copy implementation there by hand

keep application implementation and html guides outside this repository

keep build outputs untracked

`flow/` and `skill/` contain workflow tooling

`test-env/` contains shared Lean4 test helpers

## workflow

1. step 1 defines module behavior types and schemas
2. step 2 imports schemas and defines interface constraints
3. step 3 generates executable Lean4 tests and TOML fixtures under `modules/`
4. step 4 generates non-compilable signatures
5. step 5 prepares implementation for manual placement in module repository

steps 1 and 2 govern behavior

haskell defines shared rules with purescript differences in separate prompts

all tests runners and assertions are Lean4 only regardless of implementation language

separate verification agent runs existing step 3 tests after implementation without translating them

steps 3 and 5 recommend 2000 tokens per core code file with a hard limit of 7000

implementation agent does not read tests fixtures or expected results

## modules

| folder | modules |
| --- | --- |
| `microservices/` | grouped under `localhost/` `remotehost/` and `browser/` |
| `sapps/` | custom apps integrated into system |
| `plugins/` | ui gui or tui plugins |
| `ostools/` | os tools wrappers apps and browser extensions |
| `libs/` | reusable libraries including declared ffi boundaries |

include signatures for selected language only

module may contain multiple files with 1:1 signature-to-implementation mapping

## skills

`spec4` produces html guides with copyable code and verification prompts

`spec4steps` selects workflow stage

both skills follow [convo.md](skill/spec4/convo.md) for communication style

use s1 s2 and s4 for module artifacts in this repository

use s3 for executable Lean4 tests under `modules/` importing shared `TestEnv` helpers

```text
$spec4steps s1
module: Tasks
kind: microservice
target: modules/microservices/localhost/Tasks
scope: add complete and delete tasks
transport: localhost HTTP
```

continue with s2 then s3 then s4 hs or s4 purs

for implementation use both skills

```text
$spec4 $spec4steps s5 hs
module: Tasks
source: modules/microservices/localhost/Tasks
target: <module-repository>
return html guide outside spec4 repository
keep implementation agent blind to step 3
provide verification prompt for a separate agent
implementation will be copied into target repository by hand
```

use purs instead of hs for purescript

## test environment

shared helpers in [test-env](test-env/README.md) use Std HTTP LSpec and LeanWs

run from repository root

```text
lake build
lake test
lake exe lh-registry-verify "<path-to-lh-registry-executable>"
```

`lake test` checks shared helpers

module runners test real implementations from their separate repositories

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

edit prompts in `flow/` and keep bundled references synchronized
