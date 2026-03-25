#!/bin/bash

# Priority and Scheduling Test Suite
# Tests the new priority and scheduling features

set -e

echo "=== Priority and Scheduling Tests ==="
echo "====================================="

# Get agent system directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
SCRIPTS="$AGENT_SYSTEM_DIR/scripts"

# Clean any existing test data
cleanup() {
    rm -rf "$AGENT_SYSTEM_DIR"/inbox/test* \
           "$AGENT_SYSTEM_DIR"/outbox/test* \
           "$AGENT_SYSTEM_DIR"/archive/test* \
           "$AGENT_SYSTEM_DIR"/scheduled/test* \
           "$AGENT_SYSTEM_DIR"/status/test* 2>/dev/null || true
}

# Test helper
assert() {
    local condition="$1"
    local message="$2"
    if eval "$condition"; then
        echo "✅ $message"
    else
        echo "❌ $message"
        echo "Assertion failed: $condition"
        exit 1
    fi
}

# Start with clean state
cleanup

echo ""
echo "1. Testing priority validation in send_message.sh..."
echo "---------------------------------------------------"

# Test valid priorities
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "critical"}'
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "high"}'
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "medium"}'
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "low"}'
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "default"}'
echo "✅ All valid priorities accepted"

# Test invalid priority (should fail)
if ! "$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test" '{"priority": "invalid"}' 2>/dev/null; then
    echo "✅ Invalid priority correctly rejected"
else
    echo "❌ Invalid priority should have been rejected"
    exit 1
fi

echo ""
echo "2. Testing priority-based message ordering..."
echo "--------------------------------------------"

# Clean inbox
rm -rf "$AGENT_SYSTEM_DIR/inbox/test_receiver"

# Send messages with different priorities (in reverse order)
"$SCRIPTS/send_message.sh" test1 test_receiver TASK "Low priority" '{"priority": "low"}'
sleep 0.1
"$SCRIPTS/send_message.sh" test2 test_receiver TASK "High priority" '{"priority": "high"}'
sleep 0.1
"$SCRIPTS/send_message.sh" test3 test_receiver TASK "Medium priority" '{"priority": "medium"}'
sleep 0.1
"$SCRIPTS/send_message.sh" test4 test_receiver TASK "Critical priority" '{"priority": "critical"}'

# Process messages and check order
echo "Processing messages in priority order..."
PROCESSED_MESSAGES=""
for i in {1..4}; do
    # Capture the output of process-one
    OUTPUT=$("$SCRIPTS/receive_messages.sh" test_receiver process-one)
    # Extract priority line (look for "Priority: ")
    PRIORITY_LINE=$(echo "$OUTPUT" | grep "Priority:")
    PRIORITY=$(echo "$PRIORITY_LINE" | cut -d' ' -f2)
    PROCESSED_MESSAGES="$PROCESSED_MESSAGES $PRIORITY"
done

# Check that critical was processed first, then high, then medium, then low
EXPECTED="critical high medium low"
if [[ "$PROCESSED_MESSAGES" =~ "critical".*"high".*"medium".*"low" ]]; then
    echo "✅ Messages processed in correct priority order"
else
    echo "❌ Messages not processed in priority order"
    echo "   Processed: $PROCESSED_MESSAGES"
    echo "   Expected order: critical, high, medium, low"
    exit 1
fi

echo ""
echo "3. Testing scheduled message delivery..."
echo "---------------------------------------"

# Clean scheduled directory
rm -rf "$AGENT_SYSTEM_DIR/scheduled/test_receiver"

# Schedule a message for immediate delivery (past timestamp)
SCHEDULED_TIME=$(($(date +%s) - 1))
"$SCRIPTS/send_message.sh" test_scheduler test_receiver TASK "Scheduled task" "{\"scheduled_for\": $SCHEDULED_TIME}"

# Check it's in scheduled directory, not inbox (scheduled_for is past but scheduler hasn't run yet)
SCHEDULED_COUNT=$(find "$AGENT_SYSTEM_DIR/scheduled/test_receiver" -name "*.json" 2>/dev/null | wc -l)
INBOX_COUNT=$(find "$AGENT_SYSTEM_DIR/inbox/test_receiver" -name "*.json" 2>/dev/null | wc -l)

assert "[ $SCHEDULED_COUNT -eq 1 ]" "Scheduled message placed in scheduled directory"
assert "[ $INBOX_COUNT -eq 0 ]" "Scheduled message not in inbox before scheduler run"

# Run scheduler to deliver past scheduled messages
"$SCRIPTS/scheduler.sh" --once

# Now should be in inbox
INBOX_COUNT=$(find "$AGENT_SYSTEM_DIR/inbox/test_receiver" -name "*.json" 2>/dev/null | wc -l)
SCHEDULED_COUNT=$(find "$AGENT_SYSTEM_DIR/scheduled/test_receiver" -name "*.json" 2>/dev/null | wc -l)

assert "[ $INBOX_COUNT -eq 1 ]" "Scheduled message delivered to inbox"
assert "[ $SCHEDULED_COUNT -eq 0 ]" "Scheduled message removed from scheduled directory"

echo ""
echo "4. Testing priority-aware routing..."
echo "-----------------------------------"

# Create test agent configurations
mkdir -p "$AGENT_SYSTEM_DIR/agents/configs"
cat > "$AGENT_SYSTEM_DIR/agents/configs/test_agent1.json" << EOF
{
  "type": "general",
  "description": "General purpose agent",
  "capabilities": ["code_analysis", "testing"]
}
EOF

cat > "$AGENT_SYSTEM_DIR/agents/configs/test_agent2.json" << EOF
{
  "type": "critical",
  "description": "Critical task specialist",
  "capabilities": ["high_priority", "bug_fix"]
}
EOF

# Update agent status to appear available
echo "$(date +%s)" > "$AGENT_SYSTEM_DIR/status/test_agent1_last_active"
echo "$(date +%s)" > "$AGENT_SYSTEM_DIR/status/test_agent2_last_active"

# Test routing normal priority task (should pick any agent)
echo "Testing normal priority routing..."
ROUTE_OUTPUT=$("$SCRIPTS/route_task.sh" test_client "Normal task" --capability code_analysis --dry-run)
if echo "$ROUTE_OUTPUT" | grep -q "Would send task to:"; then
    echo "✅ Normal priority routing works"
else
    echo "❌ Normal priority routing failed"
    exit 1
fi

# Test routing critical priority task (should prefer agent with high_priority capability)
echo "Testing critical priority routing..."
ROUTE_OUTPUT=$("$SCRIPTS/route_task.sh" test_client "Critical task" --priority critical --capability bug_fix --dry-run)
if echo "$ROUTE_OUTPUT" | grep -q "Would send task to:"; then
    echo "✅ Critical priority routing works"
else
    echo "❌ Critical priority routing failed"
    echo "$ROUTE_OUTPUT"
    exit 1
fi

echo ""
echo "5. Testing metadata merging in routing..."
echo "----------------------------------------"

# Test that priority and custom metadata are preserved
ROUTE_OUTPUT=$("$SCRIPTS/route_task.sh" test_client "Task with metadata" \
    --priority high \
    --metadata '{"timeout": 30, "format": "json"}' \
    --dry-run 2>&1)

if echo "$ROUTE_OUTPUT" | grep -q "Priority: high"; then
    echo "✅ Priority preserved in routing"
else
    echo "❌ Priority not shown in routing output"
    exit 1
fi

# Clean up test configs
rm -f "$AGENT_SYSTEM_DIR/agents/configs/test_agent1.json" \
      "$AGENT_SYSTEM_DIR/agents/configs/test_agent2.json"

echo ""
echo "6. Testing edge cases..."
echo "------------------------"

# Clean up from previous tests
rm -rf "$AGENT_SYSTEM_DIR/inbox/test_receiver" "$AGENT_SYSTEM_DIR/scheduled/test_receiver" 2>/dev/null || true

# Test scheduled_for in past (should be delivered by scheduler)
PAST_TIME=$(($(date +%s) - 3600))
"$SCRIPTS/send_message.sh" test_edge test_receiver TASK "Past scheduled" "{\"scheduled_for\": $PAST_TIME}"
# Run scheduler to deliver past scheduled messages
"$SCRIPTS/scheduler.sh" --once
INBOX_COUNT=$(find "$AGENT_SYSTEM_DIR/inbox/test_receiver" -name "*.json" 2>/dev/null | wc -l)
SCHEDULED_COUNT=$(find "$AGENT_SYSTEM_DIR/scheduled/test_receiver" -name "*.json" 2>/dev/null | wc -l)
assert "[ $INBOX_COUNT -eq 1 ]" "Past scheduled message delivered by scheduler"
assert "[ $SCHEDULED_COUNT -eq 0 ]" "Past scheduled message removed from scheduled directory"

# Test invalid scheduled_for (non-numeric) - should be rejected
if ! "$SCRIPTS/send_message.sh" test_edge test_receiver TASK "Test" '{"scheduled_for": "invalid"}' 2>/dev/null; then
    echo "✅ Non-numeric scheduled_for correctly rejected"
else
    echo "❌ Non-numeric scheduled_for should have been rejected"
    exit 1
fi

# Test max scheduled days (should reject too far future)
FAR_FUTURE=$(($(date +%s) + 35 * 24 * 3600))  # 35 days
if ! "$SCRIPTS/send_message.sh" test_edge test_receiver TASK "Far future" "{\"scheduled_for\": $FAR_FUTURE}" 2>/dev/null; then
    echo "✅ Too far future scheduled_for correctly rejected"
else
    echo "❌ Too far future scheduled_for should have been rejected"
    exit 1
fi

# Cleanup
cleanup

echo ""
echo "====================================="
echo "All priority and scheduling tests passed! ✅"
echo ""
echo "Summary:"
echo "- Priority validation working"
echo "- Priority-based message ordering working"
echo "- Scheduled message delivery working"
echo "- Priority-aware routing working"
echo "- Metadata merging working"
echo "- Edge cases handled correctly"