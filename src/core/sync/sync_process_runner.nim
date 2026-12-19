import core/trusted/layer_declaration
axiomLayer "domain"
{.push raises: [].}

## Compatibility shim for the retired duplicate process runner.
## The canonical implementation lives in `core/sync/sync_utils_process`.

import core/sync/sync_utils_process
export sync_utils_process

{.pop.}
