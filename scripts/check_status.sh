#!/bin/bash

# agent_system - Check System Status Script
# Usage: check_status.sh [agent_name]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

# Load configuration
INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
STATUS_DIR="$AGENT_SYSTEM_DIR/status"
LOG_DIR="$AGENT_SYSTEM_DIR/logs"

# Create directories if they don't exist
mkdir -p "$INBOX_DIR" "$STATUS_DIR" "$LOG_DIR"

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

# Check if specific agent or all agents
if [ $# -eq 0 ]; then
    # Show system-wide status
    echo "=== Agent System Status ==="
    echo "System directory: $AGENT_SYSTEM_DIR"
    echo "Timestamp: $(date '+%Y-%m-%d %H:%M:%S')"
    echo ""
    
    # Find all agents with inboxes or status files
    ALL_AGENTS=$(find "$INBOX_DIR" -maxdepth 1 -type d -name "*" ! -name "inbox" -exec basename {} \; | sort)
    ALL_AGENTS="$ALL_AGENTS $(find "$STATUS_DIR" -name "*_last_active" -type f -exec basename {} _last_active \; | sort)"
    ALL_AGENTS=$(echo "$ALL_AGENTS" | tr ' ' '\n' | sort -u)
    
    if [ -z "$ALL_AGENTS" ]; then
        echo "No agents found in the system"
        exit 0
    fi
    
    echo "Active Agents:"
    echo "--------------"
    
    for AGENT in $ALL_AGENTS; do
        INBOX_PATH="$INBOX_DIR/$AGENT"
        STATUS_FILE="$STATUS_DIR/${AGENT}_last_active"
        
        # Count messages in inbox
        if [ -d "$INBOX_PATH" ]; then
            MSG_COUNT=$(find "$INBOX_PATH" -name "*.json" -type f | wc -l)
        else
            MSG_COUNT=0
        fi
        
        # Check last activity
        if [ -f "$STATUS_FILE" ]; then
            LAST_ACTIVE=$(cat "$STATUS_FILE")
            CURRENT_TIME=$(date +%s)
            TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
            
            if [ "$TIME_DIFF" -lt 60 ]; then
                STATUS="🟢 Active ($TIME_DIFF seconds ago)"
            elif [ "$TIME_DIFF" -lt 300 ]; then
                STATUS="🟡 Idle ($TIME_DIFF seconds ago)"
            else
                STATUS="🔴 Inactive ($TIME_DIFF seconds ago)"
            fi
        else
            STATUS="⚪️ Never active"
        fi
        
        printf "%-15s %-40s Inbox: %d messages\n" "$AGENT" "$STATUS" "$MSG_COUNT"
    done
    
    # Show disk usage
    echo ""
    echo "System Health:"
    echo "--------------"
    du -sh "$AGENT_SYSTEM_DIR"/* | while read -r line; do
        echo "  $line"
    done
    
    # Show recent log entries
    LOG_FILE="$LOG_DIR/agent_system.log"
    if [ -f "$LOG_FILE" ]; then
        echo ""
        echo "Recent Log Entries (last 5):"
        echo "----------------------------"
        tail -5 "$LOG_FILE"
    fi
    
else
    # Show specific agent status
    AGENT_NAME="$1"
    INBOX_PATH="$INBOX_DIR/$AGENT_NAME"
    STATUS_FILE="$STATUS_DIR/${AGENT_NAME}_last_active"
    
    echo "=== Agent Status: $AGENT_NAME ==="
    
    # Check inbox
    if [ -d "$INBOX_PATH" ]; then
        MSG_COUNT=$(find "$INBOX_PATH" -name "*.json" -type f | wc -l)
        echo "Inbox: $MSG_COUNT message(s)"
        
        if [ "$MSG_COUNT" -gt 0 ]; then
            echo "Recent messages:"
            find "$INBOX_PATH" -name "*.json" -type f -printf '%T+ %p\n' | sort -r | head -3 | while read -r line; do
                file=$(echo "$line" | cut -d' ' -f2-)
                msg_id=$(basename "$file" .json)
                from=$($JQ_CMD -r '.from' "$file" 2>/dev/null || echo "unknown")
                type=$($JQ_CMD -r '.type' "$file" 2>/dev/null || echo "unknown")
                echo "  - $msg_id from $from ($type)"
            done
        fi
    else
        echo "Inbox: No inbox directory"
    fi
    
    # Check status
    if [ -f "$STATUS_FILE" ]; then
        LAST_ACTIVE=$(cat "$STATUS_FILE")
        CURRENT_TIME=$(date +%s)
        TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
        
        echo "Last active: $(date -d "@$LAST_ACTIVE" '+%Y-%m-%d %H:%M:%S')"
        echo "Time since last activity: $TIME_DIFF seconds"
        
        if [ "$TIME_DIFF" -lt 60 ]; then
            echo "Status: 🟢 Active"
        elif [ "$TIME_DIFF" -lt 300 ]; then
            echo "Status: 🟡 Idle"
        else
            echo "Status: 🔴 Inactive"
        fi
    else
        echo "Status: ⚪️ Never active"
    fi
    
    # Check outbox
    OUTBOX_PATH="$AGENT_SYSTEM_DIR/outbox/$AGENT_NAME"
    if [ -d "$OUTBOX_PATH" ]; then
        SENT_COUNT=$(find "$OUTBOX_PATH" -name "*.json" -type f | wc -l)
        echo "Outbox: $SENT_COUNT sent message(s)"
    fi
    
    # Check archive
    ARCHIVE_PATH="$AGENT_SYSTEM_DIR/archive/$AGENT_NAME"
    if [ -d "$ARCHIVE_PATH" ]; then
        ARCHIVED_COUNT=$(find "$ARCHIVE_PATH" -name "*.json" -type f | wc -l)
        echo "Archive: $ARCHIVED_COUNT archived message(s)"
    fi
fi