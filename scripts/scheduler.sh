#!/bin/bash

# agent_system - Message Scheduler Daemon
# Moves scheduled messages to inbox when their scheduled time arrives
# Usage: scheduler.sh [--daemon] [--interval SECONDS] [--once]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
CONFIG_FILE="$AGENT_SYSTEM_DIR/config/default.json"

# Load configuration
SCHEDULED_DIR="$AGENT_SYSTEM_DIR/scheduled"
INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
LOG_DIR="$AGENT_SYSTEM_DIR/logs"

# Create directories if they don't exist
mkdir -p "$SCHEDULED_DIR" "$INBOX_DIR" "$LOG_DIR"

# Log function
log() {
    local level="$1"
    local message="$2"
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$timestamp] [$level] $message" >> "$LOG_DIR/scheduler.log"
}

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

# Parse arguments
DAEMON_MODE=false
INTERVAL_SECONDS=60
RUN_ONCE=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --daemon|-d)
            DAEMON_MODE=true
            shift
            ;;
        --interval|-i)
            INTERVAL_SECONDS="$2"
            shift 2
            ;;
        --once|-o)
            RUN_ONCE=true
            shift
            ;;
        --help|-h)
            echo "Usage: $0 [options]"
            echo "Options:"
            echo "  --daemon, -d     Run as daemon (continuous)"
            echo "  --interval, -i N Interval in seconds (default: 60)"
            echo "  --once, -o       Run once and exit (default if no daemon)"
            echo "  --help, -h       Show this help"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Default behavior: run once if not daemon
if [ "$DAEMON_MODE" = false ] && [ "$RUN_ONCE" = false ]; then
    RUN_ONCE=true
fi

# Function to process scheduled messages
process_scheduled_messages() {
    local current_time=$(date +%s)
    local moved=0
    
    # Find all scheduled message files
    while read -r msg_file; do
        # Extract scheduled_for timestamp
        scheduled_for=$($JQ_CMD -r '.metadata.scheduled_for // 0' "$msg_file" 2>/dev/null || echo "0")
        
        # Validate it's a number
        if ! [[ "$scheduled_for" =~ ^[0-9]+$ ]]; then
            log "WARNING" "Invalid scheduled_for in $msg_file, moving to inbox"
            scheduled_for=0
        fi
        
        # If scheduled time has arrived (or past), move to inbox
        if [ "$scheduled_for" -le "$current_time" ]; then
            # Determine recipient agent from message
            to_agent=$($JQ_CMD -r '.to' "$msg_file" 2>/dev/null || echo "")
            if [ -z "$to_agent" ] || [ "$to_agent" = "null" ]; then
                log "ERROR" "Cannot determine recipient for $msg_file"
                continue
            fi
            
            # Create recipient's inbox directory
            recipient_inbox="$INBOX_DIR/$to_agent"
            mkdir -p "$recipient_inbox"
            
            # Move the file
            msg_id=$(basename "$msg_file" .json)
            mv "$msg_file" "$recipient_inbox/"
            
            log "INFO" "Delivered scheduled message $msg_id to $to_agent (scheduled for: $scheduled_for)"
            echo "Delivered scheduled message $msg_id to $to_agent"
            moved=$((moved + 1))
        fi
    done < <(find "$SCHEDULED_DIR" -name "*.json" -type f)
    
    if [ "$moved" -gt 0 ]; then
        log "INFO" "Delivered $moved scheduled messages"
    fi
    
    echo "Processed scheduled messages: $moved delivered"
    # Always return success (0) since delivering messages is not an error
    return 0
}

# Main execution
if [ "$DAEMON_MODE" = true ]; then
    echo "Starting scheduler daemon with interval ${INTERVAL_SECONDS}s"
    echo "Press Ctrl+C to stop"
    log "INFO" "Scheduler daemon started with interval ${INTERVAL_SECONDS}s"
    
    while true; do
        process_scheduled_messages
        sleep "$INTERVAL_SECONDS"
    done
else
    # Run once
    process_scheduled_messages
fi