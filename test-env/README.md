# test environment

shared Lean4 helpers for module tests

import `TestEnv` or individual helpers

| module | purpose |
| --- | --- |
| `TestEnv` | assertions fixtures case metadata and cancellable timeouts |
| `TestEnv.Network` | sockets HTTP streaming and websockets |
| `TestEnv.Echo` | local HTTP and websocket service plus captured process lifecycle |
| `TestEnv.Checks` | shared environment tests |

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

use `withTimeout` with cooperative `TestEnv` socket and wait helpers

it stops its timer and joins cancelled work before returning

keep assertions runners and scenarios in Lean4

external applications are test targets only
