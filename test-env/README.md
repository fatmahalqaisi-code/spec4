# test environment

shared Lean4 helpers for module tests

import `TestEnv` or individual helpers

| module | purpose |
| --- | --- |
| `Assertions` | LSpec assertions and requirement checks |
| `Http` | Std HTTP parsing and streaming IO |
| `WebSocket` | LeanWs frames and handshake |
| `Echo` | local HTTP and websocket service |
| `Fixtures` | Lake TOML parsing into fixture values |
| `Net` | Std sockets buffers and deadlines |

LSpec and LeanWs revisions are pinned in root `lakefile.toml` and `lake-manifest.json`

## run

from repository root with toolchain from `lean-toolchain`

```text
lake build
lake test
lake exe lh-registry-verify "<path-to-lh-registry-executable>"
```

`lake test` checks shared helpers only

LhRegistry runner starts real proxy and echo processes and cleans them up per case

module cases and fixtures stay under `modules/`

application implementation stays in its separate repository

## extend

reuse helpers before adding protocol code

add browser or other adapters here when a module needs them

keep assertions runners and scenarios in Lean4

external applications are test targets only
