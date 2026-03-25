#!/bin/bash

# Claude-as-Master Workflow Example
# Shows how Claude can coordinate with Opencode for parallel work

set -e

echo "=== Claude-as-Master Workflow Example ==="
echo "This example shows how Claude (master) can delegate tasks to Opencode (worker)"
echo "for the ETS-CTS debugging task or similar parallel work."
echo ""

# Get agent system directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
SCRIPTS_DIR="$AGENT_SYSTEM_DIR/scripts"

# Clean up any existing data
echo "Cleaning up previous data..."
rm -rf "$AGENT_SYSTEM_DIR"/inbox/{claude,opencode} 2>/dev/null || true
rm -rf "$AGENT_SYSTEM_DIR"/outbox/{claude,opencode} 2>/dev/null || true

echo ""
echo "WORKFLOW: Debugging ETS-CTS Test Failure"
echo "========================================"
echo ""
echo "Scenario: Claude needs to debug why test"
echo "  'inheritance_multiple_default_methods_n.ets'"
echo "  passes when it should fail with INTERFACE_METHOD_COLLISION"
echo ""
echo "Claude can delegate parallel investigation tasks to Opencode."
echo ""

echo "Step 1: Claude sends investigation tasks to Opencode"
echo "----------------------------------------------------"
echo "Task 1: Search for CheckInterfaceFunctions in object.cpp"
"$SCRIPTS_DIR/send_message.sh" claude opencode TASK "Search for CheckInterfaceFunctions in checker/ets/object.cpp and report line numbers" '{"priority": "high", "context": "ETS-CTS debugging"}'

echo ""
echo "Task 2: Search for INTERFACE_METHOD_COLLISION diagnostic"
"$SCRIPTS_DIR/send_message.sh" claude opencode TASK "Search for INTERFACE_METHOD_COLLISION in all .cpp files" '{"priority": "high", "context": "ETS-CTS debugging"}'

echo ""
echo "Task 3: Check builtinsInitialized logic"
"$SCRIPTS_DIR/send_message.sh" claude opencode TASK "Find all references to builtinsInitialized in checker code" '{"priority": "medium", "context": "ETS-CTS debugging"}'

echo ""
echo "Step 2: Check Opencode's task queue"
echo "-----------------------------------"
echo "Opencode has $(cd "$AGENT_SYSTEM_DIR" && ./scripts/receive_messages.sh opencode count) pending tasks"

echo ""
echo "Step 3: Simulate Opencode processing tasks"
echo "------------------------------------------"
echo "(In real usage, you would switch to Opencode terminal and run:"
echo "  cd ~/projects/agent_system"
echo "  ./scripts/receive_messages.sh opencode process-one"
echo "  # Execute the task..."
echo "  # Send result back with: ./scripts/send_message.sh opencode claude RESULT 'Findings...')"
echo ""

echo "Step 4: Simulate Opencode completing Task 1"
echo "-------------------------------------------"
"$SCRIPTS_DIR/send_message.sh" opencode claude RESULT "Found CheckInterfaceFunctions at line 1148 in object.cpp. Also found guard at line 669: if (builtinsInitialized) { CheckInterfaceFunctions(interfaceType); }" '{"file": "checker/ets/object.cpp", "lines": [669, 1148], "finding": "guard may skip check"}'

echo ""
echo "Step 5: Claude checks for results"
echo "---------------------------------"
echo "Claude has $(cd "$AGENT_SYSTEM_DIR" && ./scripts/receive_messages.sh claude count) result(s) waiting"

echo ""
echo "Step 6: Claude processes the result"
echo "-----------------------------------"
echo "Claude analyzes the finding:"
echo "  - builtinsInitialized guard may be skipping interface method collision check"
echo "  - After ETSGLOBAL patch, initialization order may have changed"
echo ""
echo "Claude sends follow-up task:"
"$SCRIPTS_DIR/send_message.sh" claude opencode TASK "Check if builtinsInitialized is false during test compilation. Add debug print or check initialization order." '{"priority": "high", "follow_up": "from previous finding"}'

echo ""
echo "Step 7: Monitor the workflow"
echo "----------------------------"
echo "Run in a separate terminal:"
echo "  cd ~/projects/agent_system"
echo "  ./scripts/monitor.sh"
echo ""
echo "Or check status:"
cd "$AGENT_SYSTEM_DIR" && ./scripts/check_status.sh

echo ""
echo "=== Workflow Summary ==="
echo ""
echo "Claude (Master) tasks:"
echo "  1. Decompose problem into parallelizable tasks"
echo "  2. Send tasks to Opencode via: ./scripts/send_message.sh"
echo "  3. Monitor results via: ./scripts/receive_messages.sh"
echo "  4. Analyze results and send follow-up tasks"
echo ""
echo "Opencode (Worker) tasks:"
echo "  1. Check for tasks: ./scripts/receive_messages.sh opencode list"
echo "  2. Process tasks: ./scripts/receive_messages.sh opencode process-one"
echo "  3. Execute the requested investigation"
echo "  4. Send results back: ./scripts/send_message.sh opencode claude RESULT"
echo ""
echo "Communication Pipeline:"
echo "  Claude -> [TASK] -> Opencode"
echo "  Opencode -> [RESULT] -> Claude"
echo "  Both can monitor with: ./scripts/monitor.sh"
echo ""
echo "Next steps for ETS-CTS debugging:"
echo "  1. Claude continues analysis based on findings"
echo "  2. Delegates more specific code investigation"
echo "  3. Coordinates test compilation and verification"
echo "  4. Both agents work in parallel on different files"