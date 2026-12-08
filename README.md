# spec4

A skill is a saved set of instructions. You select its name in a chat instead of pasting the full instructions every time.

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
Analyze the login feature and propose password reset.
Generate an HTML guide with copyable code. Do not edit the source files.
```

Describe your real feature in place of the example. The guide includes file paths, new-file labels, and prompts you can give a coding agent to run tests or commit and push.

## use spec4steps for the five stages

These are messages to type into the chat, not terminal commands. `s1`, `s2`, and the other stage names are arguments to the `spec4steps` skill.

| Message | Result |
| --- | --- |
| `$spec4steps s1` | Lean specification: what the feature must do. |
| `$spec4steps s2` | Lean API contract: inputs, outputs, constraints, and transport. |
| `$spec4steps s3` | Integration tests and TOML fixture data. |
| `$spec4steps s4 purs` | PureScript declaration blueprints named `*._.purs`. |
| `$spec4steps s5 purs` | Working `.purs` implementations based one-to-one on the blueprints. |

For Haskell, replace `purs` with `hs` in s4 and s5. Include the target feature or module when it is not already clear from the conversation.

Start with a real feature description, for example:

```text
$spec4steps s1
Target: modules/module_one.
Feature: users can add, complete, and delete tasks.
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
