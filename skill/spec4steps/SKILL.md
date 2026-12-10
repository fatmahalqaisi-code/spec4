---
name: spec4steps
description: Generate selected workflow stage — s1 Lean specs, s2 contracts, s3 executable Lean4 tests and TOML fixtures, s4 hs or purs declarations, s5 hs or purs implementation
---

# spec4steps

read and follow [convo.md](../spec4/convo.md) before responding

run requested stage using its yaml prompt
independent of `spec4` — when both are requested deliver through its html guide without applying code or running tests

## select stage

| command | prompt | required inputs |
| --- | --- | --- |
| s1 | [spec](references/step_1.spec.lean.yaml) | module name kind scope requirements and relevant code |
| s2 | [contract](references/step_2.contract.lean.yaml) | step 1 and boundary requirements |
| s3 | [Lean4 tests](references/step_3.test.lean.yaml) | steps 1 and 2 and module test environment |
| s4 hs | [hs declarations](references/step_4.declarative.hs.yaml) | steps 1 and 2 |
| s4 purs | [purs declarations](references/step_4.declarative.purs.yaml) | steps 1 and 2 |
| s5 hs | [hs implementation](references/step_5.implementation.hs.yaml) | steps 1 and 2 and hs declarations |
| s5 purs | [purs implementation](references/step_5.implementation.purs.yaml) | steps 1 and 2 and purs declarations |

accept `haskell` as `hs` and `purescript` as `purs`
use established module and language choices or ask when unclear
ask for stage when missing
all tests runners and assertions are Lean4 regardless of implementation language
keep module tests and fixtures under `modules/` and reuse root `test-env/` helpers

## load context

- read selected yaml and referenced rules in full
- for `extends` read base first — apply language differences by rule number and retain unaffected instructions
- use bundled prompts unless user selects project versions
- resolve artifact paths against target project and preserve module identity across stages
- report missing or contradictory inputs without inventing upstream artifacts
- generate requested stages only without editing prompt templates or installed skills
- create only requested module artifacts — no extra modules files or alternative versions

## s5 isolation

- start implementation in fresh context with steps 1/2/4 and relevant project code — exclude step 3 tests fixtures expected results and history containing them
- during s5 give step 3 only to separate verification agent which runs the existing Lean4 tests after implementation without translating them into another language
- if isolated agents are unavailable provide handoff prompts for separate sessions

## finish

report artifacts checks actually performed and unresolved issues
stage generation does not authorize commit or push
ask before pushing unless user already explicitly requested push
“commit push” authorizes both for established branch and remote
