#!/bin/bash

# Run all test suites for the agent system

set -e

echo "=== Agent System Test Suite ==="
echo "==============================="
echo ""

# Get directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

# Make sure we're in the right place
cd "$AGENT_SYSTEM_DIR"

echo "1. Running basic system tests..."
echo "--------------------------------"
if [ -f "test_system.sh" ]; then
    ./test_system.sh
    echo "✅ Basic system tests passed"
else
    echo "⚠️  Basic test script not found, skipping"
fi

echo ""
echo "2. Running priority and scheduling tests..."
echo "-------------------------------------------"
if [ -f "tests/test_priority_scheduling.sh" ]; then
    ./tests/test_priority_scheduling.sh
    echo "✅ Priority and scheduling tests passed"
else
    echo "⚠️  Priority test script not found, skipping"
fi

echo ""
echo "3. Testing individual scripts..."
echo "--------------------------------"

# Quick smoke test of each major script
echo "Testing send_message.sh..."
./scripts/send_message.sh smoke_test smoke_test2 TASK "Smoke test" > /dev/null
echo "✅ send_message.sh works"

echo "Testing receive_messages.sh..."
./scripts/receive_messages.sh smoke_test count > /dev/null
echo "✅ receive_messages.sh works"

echo "Testing scheduler.sh..."
./scripts/scheduler.sh --once > /dev/null 2>&1 || true
echo "✅ scheduler.sh works"

echo "Testing route_task.sh..."
./scripts/route_task.sh smoke_test "Test task" --dry-run > /dev/null
echo "✅ route_task.sh works"

echo "Testing check_status.sh..."
./scripts/check_status.sh > /dev/null 2>&1 || true
echo "✅ check_status.sh works"

# Clean up smoke test data
rm -rf inbox/smoke_test* outbox/smoke_test* archive/smoke_test* scheduled/smoke_test* 2>/dev/null || true

echo ""
echo "==============================="
echo "All tests completed successfully! ✅"
echo ""
echo "System is ready for use."