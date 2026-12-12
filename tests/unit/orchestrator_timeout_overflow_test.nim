import core/orchestrator/orchestrator_topology_worker
import core/orchestrator/orchestrator_request_types
import core/types/hubs/sorter_node_id
import core/utils/constants

proc requestWithTimeout(timeoutMs: int): OrchestrationProofRequest =
  initOrchestrationProofRequest(SorterNodeId(""), "", 0, 0, timeoutMs = timeoutMs)

proc main() =
  let zero = requestWithTimeout(0)
  let negative = requestWithTimeout(-1)
  let one = requestWithTimeout(1)
  let tooLarge = requestWithTimeout(120_001)

  doAssert calcDynamicTimeout(zero, 12, 0) == maxDynamicTimeoutMs
  doAssert calcDynamicTimeout(negative, 12, 0) == maxDynamicTimeoutMs
  doAssert calcDynamicTimeout(one, high(int), high(int)) == minDynamicTimeoutMs
  doAssert calcDynamicTimeout(tooLarge, high(int), high(int)) == maxDynamicTimeoutMs
  doAssert calcDynamicTimeout(zero, 0, 0) >= minDynamicTimeoutMs
  doAssert calcDynamicTimeout(zero, 0, 0) <= maxDynamicTimeoutMs
  echo "PASS: timeout overflow caps"

main()