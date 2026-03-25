#!/bin/bash

# Quick test of agent system

set -e

echo "Testing Agent System..."
echo "======================="

# Directory
AGENT_SYSTEM_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$AGENT_SYSTEM_DIR/scripts"

# Clean any existing test data
rm -rf "$AGENT_SYSTEM_DIR"/inbox/test* "$AGENT_SYSTEM_DIR"/outbox/test* 2>/dev/null || true

echo ""
echo "1. Sending test message..."
"$SCRIPTS/send_message.sh" test_sender test_receiver TASK "Test message content"

echo ""
echo "2. Checking receiver inbox..."
"$SCRIPTS/receive_messages.sh" test_receiver list

echo ""
echo "3. Checking message count..."
COUNT=$("$SCRIPTS/receive_messages.sh" test_receiver count)
echo "Message count: $COUNT"

if [ "$COUNT" -eq 1 ]; then
    echo "✅ Message count correct"
else
    echo "❌ Expected 1 message, got $COUNT"
    exit 1
fi

echo ""
echo "4. Processing message..."
"$SCRIPTS/receive_messages.sh" test_receiver process-one

echo ""
echo "5. Checking count after processing..."
COUNT=$("$SCRIPTS/receive_messages.sh" test_receiver count)
echo "Message count: $COUNT"

if [ "$COUNT" -eq 0 ]; then
    echo "✅ Message processed correctly"
else
    echo "❌ Expected 0 messages after processing, got $COUNT"
    exit 1
fi

echo ""
echo "6. Checking status..."
"$SCRIPTS/check_status.sh" test_sender > /dev/null
"$SCRIPTS/check_status.sh" test_receiver > /dev/null
echo "✅ Status checks passed"

echo ""
echo "7. Testing message with metadata..."
"$SCRIPTS/send_message.sh" test1 test2 RESULT "Result with metadata" '{"duration": 5.2, "success": true}'

echo ""
echo "8. Peeking at message..."
MSG_FILE=$(find "$AGENT_SYSTEM_DIR/inbox/test2" -name "*.json" -type f)
if [ -n "$MSG_FILE" ]; then
    MSG_ID=$(basename "$MSG_FILE" .json)
    "$SCRIPTS/receive_messages.sh" test2 peek "$MSG_ID" | grep -q "duration" && echo "✅ Metadata preserved"
fi

echo ""
echo "All tests passed! ✅"
echo ""
echo "System is working correctly."
echo "Run './examples/basic_demo.sh' for a full demonstration."