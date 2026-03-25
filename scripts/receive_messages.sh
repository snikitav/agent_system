#!/bin/bash

# agent_system - Receive Messages Script
# Usage: receive_messages.sh <agent_name> [action] [options]
# Actions: list, peek, process, count, purge

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="$AGENT_SYSTEM_DIR/config/default.json"

# Load configuration
INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
ARCHIVE_DIR="$AGENT_SYSTEM_DIR/archive"
LOG_DIR="$AGENT_SYSTEM_DIR/logs"
SCHEDULED_DIR="$AGENT_SYSTEM_DIR/scheduled"

# Create directories if they don't exist
mkdir -p "$INBOX_DIR" "$ARCHIVE_DIR" "$LOG_DIR" "$SCHEDULED_DIR"

# Log function
log() {
    local level="$1"
    local message="$2"
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$timestamp] [$level] $message" >> "$LOG_DIR/agent_system.log"
}

# Load priority weights from config
load_priority_weights() {
    local config_file="$CONFIG_FILE"
    if [ -f "$config_file" ]; then
        # Load weights as JSON and convert to bash associative array (simplified)
        CRITICAL_WEIGHT=$($JQ_CMD -r '.priorities.weights.critical // 100' "$config_file")
        HIGH_WEIGHT=$($JQ_CMD -r '.priorities.weights.high // 75' "$config_file")
        MEDIUM_WEIGHT=$($JQ_CMD -r '.priorities.weights.medium // 50' "$config_file")
        LOW_WEIGHT=$($JQ_CMD -r '.priorities.weights.low // 25' "$config_file")
        DEFAULT_WEIGHT=$($JQ_CMD -r '.priorities.weights.default // 50' "$config_file")
    else
        CRITICAL_WEIGHT=100
        HIGH_WEIGHT=75
        MEDIUM_WEIGHT=50
        LOW_WEIGHT=25
        DEFAULT_WEIGHT=50
    fi
}

# Get weight for a priority string
get_priority_weight() {
    local priority="$1"
    case "$priority" in
        critical) echo "$CRITICAL_WEIGHT" ;;
        high) echo "$HIGH_WEIGHT" ;;
        medium) echo "$MEDIUM_WEIGHT" ;;
        low) echo "$LOW_WEIGHT" ;;
        default) echo "$DEFAULT_WEIGHT" ;;
        *) echo "$MEDIUM_WEIGHT" ;;
    esac
}

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

# Load weights
load_priority_weights

# Validate arguments
if [ $# -lt 1 ]; then
    echo "Usage: $0 <agent_name> [action] [options]"
    echo "Actions:"
    echo "  list          - List all messages in inbox (default)"
    echo "  peek <id>     - View a specific message"
    echo "  process       - Process all messages (move to archive)"
    echo "  process-one   - Process one message"
    echo "  count         - Count messages in inbox"
    echo "  purge <days>  - Purge old archived messages (default: 7 days)"
    exit 1
fi

AGENT_NAME="$1"
ACTION="${2:-list}"
INBOX_PATH="$INBOX_DIR/$AGENT_NAME"
ARCHIVE_PATH="$ARCHIVE_DIR/$AGENT_NAME"

# Create agent directories if they don't exist
mkdir -p "$INBOX_PATH" "$ARCHIVE_PATH"

# Update agent status
STATUS_DIR="$AGENT_SYSTEM_DIR/status"
mkdir -p "$STATUS_DIR"
echo "$(date +%s)" > "$STATUS_DIR/${AGENT_NAME}_last_active"

# Check if inbox exists and has messages
if [ ! -d "$INBOX_PATH" ]; then
    echo "No inbox found for agent: $AGENT_NAME"
    log "WARNING" "No inbox found for agent: $AGENT_NAME"
    exit 0
fi

# Count messages
MESSAGE_COUNT=$(find "$INBOX_PATH" -name "*.json" -type f | wc -l)

case "$ACTION" in
    list)
        if [ "$MESSAGE_COUNT" -eq 0 ]; then
            echo "No messages in inbox for $AGENT_NAME"
            exit 0
        fi
        
        echo "=== Messages in inbox for $AGENT_NAME ($MESSAGE_COUNT total) ==="
        echo ""
        
        # List all messages with basic info
        find "$INBOX_PATH" -name "*.json" -type f | sort | while read -r msg_file; do
            msg_id=$(basename "$msg_file" .json)
            from_agent=$($JQ_CMD -r '.from' "$msg_file" 2>/dev/null || echo "unknown")
            msg_type=$($JQ_CMD -r '.type' "$msg_file" 2>/dev/null || echo "unknown")
            timestamp=$($JQ_CMD -r '.timestamp' "$msg_file" 2>/dev/null || echo "0")
            human_time=$(date -d "@$timestamp" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "invalid time")
            priority=$($JQ_CMD -r '.metadata.priority // "medium"' "$msg_file" 2>/dev/null || echo "medium")
            content_preview=$($JQ_CMD -r '.content | .[0:50]' "$msg_file" 2>/dev/null || echo "error reading")
            
            echo "ID: $msg_id"
            echo "  From: $from_agent"
            echo "  Type: $msg_type"
            echo "  Priority: $priority"
            echo "  Time: $human_time"
            echo "  Preview: $content_preview..."
            echo ""
        done
        ;;
        
    peek)
        if [ $# -lt 3 ]; then
            echo "Usage: $0 <agent_name> peek <message_id>"
            exit 1
        fi
        
        MSG_ID="$3"
        MSG_FILE="$INBOX_PATH/$MSG_ID.json"
        
        if [ ! -f "$MSG_FILE" ]; then
            echo "Message not found: $MSG_ID"
            exit 1
        fi
        
        echo "=== Message $MSG_ID ==="
        $JQ_CMD '.' "$MSG_FILE"
        ;;
        
    process)
        if [ "$MESSAGE_COUNT" -eq 0 ]; then
            echo "No messages to process"
            exit 0
        fi
        
        # Create temporary file for sorting
        TEMP_FILE=$(mktemp)
        
        # Collect messages with priority weight and timestamp for sorting
        find "$INBOX_PATH" -name "*.json" -type f | while read -r msg_file; do
            priority=$($JQ_CMD -r '.metadata.priority // "medium"' "$msg_file" 2>/dev/null || echo "medium")
            timestamp=$($JQ_CMD -r '.timestamp' "$msg_file" 2>/dev/null || echo "0")
            weight=$(get_priority_weight "$priority")
            # Use negative weight for descending sort, then timestamp ascending
            printf "%d %d %s\n" "$((10000 - weight))" "$timestamp" "$msg_file"
        done | sort -n -k1,1 -k2,2 > "$TEMP_FILE"
        
        PROCESSED=0
        while read -r _ _ msg_file; do
            [ -z "$msg_file" ] && continue
            msg_id=$(basename "$msg_file" .json)
            
            # Here you would typically call a message handler
            # For now, just move to archive
            mv "$msg_file" "$ARCHIVE_PATH/"
            
            log "INFO" "Processed message $msg_id for agent $AGENT_NAME"
            PROCESSED=$((PROCESSED + 1))
            
            echo "Processed: $msg_id"
        done < "$TEMP_FILE"
        
        rm -f "$TEMP_FILE"
        echo "Processed $PROCESSED message(s) in priority order"
        ;;
        
    process-one)
        # Process the highest priority message (by weight, then oldest)
        BEST_MSG=""
        BEST_WEIGHT=-1
        BEST_TIMESTAMP=0
        
        # Use process substitution to avoid subshell variable scope issues
        while read -r msg_file; do
            priority=$($JQ_CMD -r '.metadata.priority // "medium"' "$msg_file" 2>/dev/null || echo "medium")
            timestamp=$($JQ_CMD -r '.timestamp' "$msg_file" 2>/dev/null || echo "0")
            weight=$(get_priority_weight "$priority")
            
            # Compare: higher weight better, if equal weight then older timestamp (lower number) better
            if [ -z "$BEST_MSG" ] || \
               [ "$weight" -gt "$BEST_WEIGHT" ] || \
               { [ "$weight" -eq "$BEST_WEIGHT" ] && [ "$timestamp" -lt "$BEST_TIMESTAMP" ]; }; then
                BEST_MSG="$msg_file"
                BEST_WEIGHT="$weight"
                BEST_TIMESTAMP="$timestamp"
            fi
        done < <(find "$INBOX_PATH" -name "*.json" -type f)
        
        if [ -z "$BEST_MSG" ]; then
            echo "No messages to process"
            exit 0
        fi
        
        msg_id=$(basename "$BEST_MSG" .json)
        msg_content=$($JQ_CMD -r '.content' "$BEST_MSG" 2>/dev/null)
        msg_from=$($JQ_CMD -r '.from' "$BEST_MSG" 2>/dev/null)
        msg_type=$($JQ_CMD -r '.type' "$BEST_MSG" 2>/dev/null)
        priority=$($JQ_CMD -r '.metadata.priority // "medium"' "$BEST_MSG" 2>/dev/null || echo "medium")
        
        echo "=== Processing message $msg_id ==="
        echo "From: $msg_from"
        echo "Type: $msg_type"
        echo "Priority: $priority"
        echo "Content: $msg_content"
        echo ""
        
        # Move to archive
        mv "$BEST_MSG" "$ARCHIVE_PATH/"
        log "INFO" "Processed one message $msg_id for agent $AGENT_NAME (priority: $priority)"
        
        echo "Message processed and archived"
        ;;
        
    count)
        echo "$MESSAGE_COUNT"
        ;;
        
    purge)
        DAYS="${3:-7}"
        PURGE_DIR="$ARCHIVE_PATH"
        
        if [ ! -d "$PURGE_DIR" ]; then
            echo "No archive directory for agent: $AGENT_NAME"
            exit 0
        fi
        
        # Find files older than X days
        OLD_FILES=$(find "$PURGE_DIR" -name "*.json" -type f -mtime "+$DAYS")
        OLD_COUNT=$(echo "$OLD_FILES" | wc -l)
        
        if [ "$OLD_COUNT" -eq 0 ]; then
            echo "No files older than $DAYS days to purge"
            exit 0
        fi
        
        echo "Purging $OLD_COUNT file(s) older than $DAYS days from archive..."
        echo "$OLD_FILES" | xargs -I {} rm -v {}
        
        log "INFO" "Purged $OLD_COUNT old messages from $AGENT_NAME archive (older than $DAYS days)"
        echo "Purged $OLD_COUNT file(s)"
        ;;
        
    *)
        echo "Unknown action: $ACTION"
        echo "Available actions: list, peek, process, process-one, count, purge"
        exit 1
        ;;
esac