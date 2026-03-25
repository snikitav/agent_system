#!/bin/bash

# Basic Agent System Demo
# Shows how two agents can communicate

set -e

echo "=== Agent System Demo ==="
echo "This demo shows communication between two agents: Alice and Bob"
echo ""

# Get agent system directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
SCRIPTS_DIR="$AGENT_SYSTEM_DIR/scripts"

# Check if scripts exist
if [ ! -f "$SCRIPTS_DIR/send_message.sh" ]; then
    echo "Error: Agent system not properly set up."
    echo "Run: $AGENT_SYSTEM_DIR/scripts/setup.sh"
    exit 1
fi

# Clean any existing demo data
echo "Cleaning up previous demo data..."
rm -rf "$AGENT_SYSTEM_DIR"/inbox/{alice,bob} 2>/dev/null || true
rm -rf "$AGENT_SYSTEM_DIR"/outbox/{alice,bob} 2>/dev/null || true

echo ""
echo "Step 1: Alice sends a task to Bob"
echo "---------------------------------"
"$SCRIPTS_DIR/send_message.sh" alice bob TASK "Count files in /tmp directory" '{"priority": "medium"}'

echo ""
echo "Step 2: Check Bob's inbox"
echo "-------------------------"
"$SCRIPTS_DIR/receive_messages.sh" bob list

echo ""
echo "Step 3: Bob processes the message"
echo "---------------------------------"
"$SCRIPTS_DIR/receive_messages.sh" bob process-one

echo ""
echo "Step 4: Bob executes the task and sends result back"
echo "---------------------------------------------------"
# Simulate Bob doing work
FILE_COUNT=$(ls -1 /tmp 2>/dev/null | wc -l)
"$SCRIPTS_DIR/send_message.sh" bob alice RESULT "Found $FILE_COUNT files in /tmp" '{"file_count": '$FILE_COUNT'}'

echo ""
echo "Step 5: Check Alice's inbox for the result"
echo "------------------------------------------"
"$SCRIPTS_DIR/receive_messages.sh" alice list

echo ""
echo "Step 6: Alice processes the result"
echo "----------------------------------"
"$SCRIPTS_DIR/receive_messages.sh" alice process-one

echo ""
echo "Step 7: Check system status"
echo "---------------------------"
"$SCRIPTS_DIR/check_status.sh"

echo ""
echo "=== Demo Complete ==="
echo ""
echo "Summary:"
echo "1. Alice sent task to Bob"
echo "2. Bob received and processed task"
echo "3. Bob executed task and sent result back"
echo "4. Alice received result"
echo ""
echo "All messages are now in archive. Check:"
echo "  ls $AGENT_SYSTEM_DIR/archive/*/"
echo ""
echo "Try these commands next:"
echo "  agent-monitor          # Live monitoring dashboard"
echo "  agent-status alice     # Check Alice's status"
echo "  agent-status bob       # Check Bob's status"
echo "  agent-clean 1 true     # Dry run cleanup (1 day)"