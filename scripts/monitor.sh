#!/bin/bash

# agent_system - System Monitor Dashboard
# Usage: monitor.sh [refresh_interval_seconds]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

REFRESH_INTERVAL="${1:-5}"

# Function to clear screen and show header
clear_screen() {
    clear
    echo "=================================================================================="
    echo "                     AGENT SYSTEM MONITOR - $(date '+%Y-%m-%d %H:%M:%S')"
    echo "=================================================================================="
    echo ""
}

# Function to show agent status
show_agent_status() {
    INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
    STATUS_DIR="$AGENT_SYSTEM_DIR/status"
    
    # Find all agents
    ALL_AGENTS=$(find "$INBOX_DIR" -maxdepth 1 -type d -name "*" ! -name "inbox" -exec basename {} \; | sort)
    ALL_AGENTS="$ALL_AGENTS $(find "$STATUS_DIR" -name "*_last_active" -type f -exec basename {} _last_active \; | sort)"
    ALL_AGENTS=$(echo "$ALL_AGENTS" | tr ' ' '\n' | sort -u)
    
    if [ -z "$ALL_AGENTS" ]; then
        echo "No agents registered in the system"
        echo ""
        return
    fi
    
    echo "AGENTS:"
    echo "-------"
    
    for AGENT in $ALL_AGENTS; do
        INBOX_PATH="$INBOX_DIR/$AGENT"
        STATUS_FILE="$STATUS_DIR/${AGENT}_last_active"
        
        # Message count
        if [ -d "$INBOX_PATH" ]; then
            MSG_COUNT=$(find "$INBOX_PATH" -name "*.json" -type f | wc -l)
        else
            MSG_COUNT=0
        fi
        
        # Status indicator
        if [ -f "$STATUS_FILE" ]; then
            LAST_ACTIVE=$(cat "$STATUS_FILE")
            CURRENT_TIME=$(date +%s)
            TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
            
            if [ "$TIME_DIFF" -lt 30 ]; then
                INDICATOR="🟢"
            elif [ "$TIME_DIFF" -lt 120 ]; then
                INDICATOR="🟡"
            else
                INDICATOR="🔴"
            fi
        else
            INDICATOR="⚪️"
        fi
        
        # Highlight if has messages
        if [ "$MSG_COUNT" -gt 0 ]; then
            MSG_DISPLAY="📨 $MSG_COUNT"
        else
            MSG_DISPLAY="   $MSG_COUNT"
        fi
        
        printf "%s %-15s %-10s\n" "$INDICATOR" "$AGENT" "$MSG_DISPLAY"
    done
    echo ""
}

# Function to show recent messages
show_recent_messages() {
    echo "RECENT MESSAGES (last 10 minutes):"
    echo "----------------------------------"
    
    LOG_FILE="$AGENT_SYSTEM_DIR/logs/agent_system.log"
    if [ -f "$LOG_FILE" ]; then
        # Show messages from last 10 minutes
        awk -v now="$(date +%s)" '
        /\[.*\] \[INFO\] Message sent:/ {
            # Extract timestamp from log line
            split($1 " " $2, datetime, /[\[\]]/);
            cmd = "date -d \"" datetime[2] "\" +%s 2>/dev/null";
            cmd | getline logtime;
            close(cmd);
            
            if (now - logtime < 600) {
                print $0;
            }
        }
        ' "$LOG_FILE" | tail -5
        
        COUNT=$(awk -v now="$(date +%s)" '
        /\[.*\] \[INFO\] Message sent:/ {
            split($1 " " $2, datetime, /[\[\]]/);
            cmd = "date -d \"" datetime[2] "\" +%s 2>/dev/null";
            cmd | getline logtime;
            close(cmd);
            
            if (now - logtime < 600) count++;
        }
        END {print count+0}
        ' "$LOG_FILE")
        
        if [ "$COUNT" -eq 0 ]; then
            echo "No messages in the last 10 minutes"
        fi
    else
        echo "No log file found"
    fi
    echo ""
}

# Function to show system info
show_system_info() {
    echo "SYSTEM INFO:"
    echo "------------"
    
    # Disk usage
    echo "Disk usage:"
    du -sh "$AGENT_SYSTEM_DIR"/* 2>/dev/null | while read -r line; do
        echo "  $line"
    done
    
    # Total messages
    TOTAL_MSGS=0
    if [ -d "$AGENT_SYSTEM_DIR/inbox" ]; then
        TOTAL_MSGS=$(find "$AGENT_SYSTEM_DIR/inbox" -name "*.json" -type f | wc -l)
    fi
    
    echo "Total pending messages: $TOTAL_MSGS"
    echo "Refresh interval: $REFRESH_INTERVAL seconds"
    echo ""
}

# Main loop
trap 'echo "Monitor stopped."; exit 0' INT

while true; do
    clear_screen
    show_agent_status
    show_recent_messages
    show_system_info
    echo "Press Ctrl+C to exit"
    sleep "$REFRESH_INTERVAL"
done