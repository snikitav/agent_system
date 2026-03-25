#!/bin/bash

# agent_system - Send Message Script
# Usage: send_message.sh <from_agent> <to_agent> <message_type> <content> [metadata_json]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="$AGENT_SYSTEM_DIR/config/default.json"

# Load configuration
INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
OUTBOX_DIR="$AGENT_SYSTEM_DIR/outbox"
LOG_DIR="$AGENT_SYSTEM_DIR/logs"
SCHEDULED_DIR="$AGENT_SYSTEM_DIR/scheduled"

# Create directories if they don't exist
mkdir -p "$INBOX_DIR" "$OUTBOX_DIR" "$LOG_DIR" "$SCHEDULED_DIR"

# Log function
log() {
    local level="$1"
    local message="$2"
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$timestamp] [$level] $message" >> "$LOG_DIR/agent_system.log"
}

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

# Validate arguments
if [ $# -lt 4 ]; then
    echo "Usage: $0 <from_agent> <to_agent> <message_type> <content> [metadata_json]"
    echo "Example: $0 alice bob TASK 'Search for patterns in file.txt' '{\"priority\": \"high\"}'"
    exit 1
fi

FROM_AGENT="$1"
TO_AGENT="$2"
MESSAGE_TYPE="$3"
CONTENT="$4"
METADATA="${5:-{\}}"

# Validate message type (basic check)
VALID_TYPES=("TASK" "RESULT" "ERROR" "STATUS" "CONTROL" "HEARTBEAT")
if [[ ! " ${VALID_TYPES[@]} " =~ " ${MESSAGE_TYPE} " ]]; then
    echo "Error: Invalid message type. Must be one of: ${VALID_TYPES[*]}"
    log "ERROR" "Invalid message type: $MESSAGE_TYPE"
    exit 1
fi

# Parse and validate metadata
if ! echo "$METADATA" | $JQ_CMD . > /dev/null 2>&1; then
    echo "Error: Invalid JSON in metadata"
    log "ERROR" "Invalid JSON in metadata: $METADATA"
    exit 1
fi

# Extract priority from metadata
PRIORITY=$(echo "$METADATA" | $JQ_CMD -r '.priority // "medium"')
# Load priority levels from config
PRIORITY_LEVELS=$($JQ_CMD -r '.priorities.levels | join(" ")' "$CONFIG_FILE" 2>/dev/null || echo "critical high medium low default")
if [[ ! " $PRIORITY_LEVELS " =~ " $PRIORITY " ]]; then
    echo "Error: Invalid priority '$PRIORITY'. Must be one of: $PRIORITY_LEVELS"
    log "ERROR" "Invalid priority: $PRIORITY"
    exit 1
fi

# Extract scheduled_for from metadata (Unix timestamp)
SCHEDULED_FOR=$(echo "$METADATA" | $JQ_CMD -r '.scheduled_for // "0"')
if ! [[ "$SCHEDULED_FOR" =~ ^[0-9]+$ ]]; then
    echo "Error: scheduled_for must be a Unix timestamp (integer)"
    log "ERROR" "Invalid scheduled_for: $SCHEDULED_FOR"
    exit 1
fi

CURRENT_TIME=$(date +%s)
IS_SCHEDULED=false
if [ "$SCHEDULED_FOR" -ne "0" ]; then
    IS_SCHEDULED=true
    # Validate not too far in future (max 30 days) if scheduled for future
    if [ "$SCHEDULED_FOR" -gt "$CURRENT_TIME" ]; then
        MAX_SCHEDULED_DAYS=$($JQ_CMD -r '.system.max_scheduled_days // 30' "$CONFIG_FILE")
        MAX_SECONDS=$((MAX_SCHEDULED_DAYS * 24 * 3600))
        if [ $((SCHEDULED_FOR - CURRENT_TIME)) -gt $MAX_SECONDS ]; then
            echo "Error: scheduled_for too far in future (max $MAX_SCHEDULED_DAYS days)"
            log "ERROR" "scheduled_for too far in future: $SCHEDULED_FOR"
            exit 1
        fi
    fi
fi

# Generate message ID
MESSAGE_ID="msg_$(date +%s)_${RANDOM}"

# Create enhanced metadata with priority and scheduled_for
ENHANCED_METADATA=$(echo "$METADATA" | $JQ_CMD --arg priority "$PRIORITY" --argjson scheduled_for "$SCHEDULED_FOR" \
    '.priority = $priority | .scheduled_for = ($scheduled_for | tonumber)')

# Create message JSON
MESSAGE_JSON=$(cat << EOF
{
  "id": "$MESSAGE_ID",
  "from": "$FROM_AGENT",
  "to": "$TO_AGENT",
  "type": "$MESSAGE_TYPE",
  "timestamp": $(date +%s),
  "content": $(echo -n "$CONTENT" | $JQ_CMD -R .),
  "metadata": $ENHANCED_METADATA
}
EOF
)

# Determine where to store message
if [ "$IS_SCHEDULED" = true ]; then
    # Store in scheduled directory
    SCHEDULED_AGENT_DIR="$SCHEDULED_DIR/$TO_AGENT"
    mkdir -p "$SCHEDULED_AGENT_DIR"
    MESSAGE_FILE="$SCHEDULED_AGENT_DIR/$MESSAGE_ID.json"
    
    echo "$MESSAGE_JSON" > "$MESSAGE_FILE"
    log "INFO" "Scheduled message stored: $MESSAGE_ID from $FROM_AGENT to $TO_AGENT (deliver at: $SCHEDULED_FOR)"
    echo "Scheduled message stored: $MESSAGE_ID (will be delivered at $(date -d "@$SCHEDULED_FOR" '+%Y-%m-%d %H:%M:%S'))"
    echo "File: $MESSAGE_FILE"
else
    # Store in recipient's inbox
    RECIPIENT_INBOX="$INBOX_DIR/$TO_AGENT"
    mkdir -p "$RECIPIENT_INBOX"
    MESSAGE_FILE="$RECIPIENT_INBOX/$MESSAGE_ID.json"
    
    echo "$MESSAGE_JSON" > "$MESSAGE_FILE"
    log "INFO" "Message sent: $MESSAGE_ID from $FROM_AGENT to $TO_AGENT (type: $MESSAGE_TYPE, priority: $PRIORITY)"
    echo "Message sent successfully: $MESSAGE_ID (priority: $PRIORITY)"
    echo "File: $MESSAGE_FILE"
fi

# Also write to sender's outbox for tracking (always)
SENDER_OUTBOX="$OUTBOX_DIR/$FROM_AGENT"
mkdir -p "$SENDER_OUTBOX"
echo "$MESSAGE_JSON" > "$SENDER_OUTBOX/$MESSAGE_ID.json"

# Update sender's status
STATUS_DIR="$AGENT_SYSTEM_DIR/status"
mkdir -p "$STATUS_DIR"
echo "$(date +%s)" > "$STATUS_DIR/${FROM_AGENT}_last_active"