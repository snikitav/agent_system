#!/bin/bash

# agent_system - List Agents Script
# Usage: list_agents.sh [filter] [--verbose]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

AGENTS_DIR="$AGENT_SYSTEM_DIR/agents"
CONFIG_DIR="$AGENTS_DIR/configs"
INBOX_DIR="$AGENT_SYSTEM_DIR/inbox"
STATUS_DIR="$AGENT_SYSTEM_DIR/status"
mkdir -p "$AGENTS_DIR" "$CONFIG_DIR"

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

VERBOSE=false
FILTER=""

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --verbose|-v)
            VERBOSE=true
            shift
            ;;
        --help|-h)
            echo "Usage: list_agents.sh [filter] [--verbose]"
            echo ""
            echo "Examples:"
            echo "  list_agents.sh                        # List all agents"
            echo "  list_agents.sh --verbose              # Detailed listing"
            echo "  list_agents.sh llm                    # Filter by type"
            echo "  list_agents.sh execution --verbose    # Filter by capability"
            exit 0
            ;;
        *)
            FILTER="$1"
            shift
            ;;
    esac
done

echo "=== Agent Registry ==="
echo ""

# Find all configured agents
CONFIGURED_AGENTS=$(find "$CONFIG_DIR" -name "*.json" -type f -exec basename {} .json \; | sort)

# Find all active agents (with inboxes or status)
ACTIVE_AGENTS=$(find "$INBOX_DIR" -maxdepth 1 -type d -name "*" ! -name "inbox" -exec basename {} \; | sort)
ACTIVE_AGENTS="$ACTIVE_AGENTS $(find "$STATUS_DIR" -name "*_last_active" -type f -exec basename {} _last_active \; | sort)"
ACTIVE_AGENTS=$(echo "$ACTIVE_AGENTS" | tr ' ' '\n' | sort -u)

ALL_AGENTS=$(echo -e "$CONFIGURED_AGENTS\n$ACTIVE_AGENTS" | sort -u)

if [ -z "$ALL_AGENTS" ]; then
    echo "No agents found in the system."
    echo "Use './scripts/register_agent.sh <name>' to register a new agent."
    exit 0
fi

COUNT=0
for AGENT in $ALL_AGENTS; do
    CONFIG_FILE="$CONFIG_DIR/$AGENT.json"
    INBOX_PATH="$INBOX_DIR/$AGENT"
    STATUS_FILE="$STATUS_DIR/${AGENT}_last_active"
    
    # Check agent status
    if [ -f "$STATUS_FILE" ]; then
        LAST_ACTIVE=$(cat "$STATUS_FILE")
        CURRENT_TIME=$(date +%s)
        TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
        
        if [ "$TIME_DIFF" -lt 60 ]; then
            STATUS="🟢"
        elif [ "$TIME_DIFF" -lt 300 ]; then
            STATUS="🟡"
        else
            STATUS="🔴"
        fi
    else
        STATUS="⚪️"
    fi
    
    # Message count
    if [ -d "$INBOX_PATH" ]; then
        MSG_COUNT=$(find "$INBOX_PATH" -name "*.json" -type f | wc -l)
    else
        MSG_COUNT=0
    fi
    
    # Get agent info from config if available
    if [ -f "$CONFIG_FILE" ]; then
        AGENT_TYPE=$($JQ_CMD -r '.type // "unknown"' "$CONFIG_FILE" 2>/dev/null || echo "unknown")
        DESCRIPTION=$($JQ_CMD -r '.description // ""' "$CONFIG_FILE" 2>/dev/null || echo "")
        CAPABILITIES=$($JQ_CMD -r '.capabilities[]' "$CONFIG_FILE" 2>/dev/null | tr '\n' ',' | sed 's/,$//' || echo "")
    else
        AGENT_TYPE="unconfigured"
        DESCRIPTION=""
        CAPABILITIES=""
    fi
    
    # Apply filter if specified
    if [ -n "$FILTER" ]; then
        AGENT_INFO="$AGENT_TYPE $DESCRIPTION $CAPABILITIES"
        if ! echo "$AGENT_INFO" | grep -qi "$FILTER"; then
            continue
        fi
    fi
    
    COUNT=$((COUNT + 1))
    
    if [ "$VERBOSE" = true ]; then
        echo "Agent: $AGENT"
        echo "  Status: $STATUS"
        echo "  Type: $AGENT_TYPE"
        echo "  Inbox: $MSG_COUNT message(s)"
        
        if [ -n "$DESCRIPTION" ]; then
            echo "  Description: $DESCRIPTION"
        fi
        
        if [ -n "$CAPABILITIES" ]; then
            echo "  Capabilities: $CAPABILITIES"
        fi
        
        if [ -f "$CONFIG_FILE" ]; then
            CONFIG_PATH=$(realpath --relative-to="$AGENT_SYSTEM_DIR" "$CONFIG_FILE")
            echo "  Config: $CONFIG_PATH"
        else
            echo "  Config: Not registered"
        fi
        
        # Last activity
        if [ -f "$STATUS_FILE" ]; then
            echo "  Last active: $(date -d "@$LAST_ACTIVE" '+%Y-%m-%d %H:%M:%S')"
        fi
        
        echo ""
    else
        # Compact display
        CAPS_PREVIEW=$(echo "$CAPABILITIES" | cut -c1-30)
        printf "%s %-20s %-15s %-30s 📨 %d\n" "$STATUS" "$AGENT" "$AGENT_TYPE" "$CAPS_PREVIEW" "$MSG_COUNT"
    fi
done

if [ "$VERBOSE" = false ]; then
    echo ""
fi

echo "Total agents: $COUNT"
echo ""
echo "Legend: 🟢 Active  🟡 Idle  🔴 Inactive  ⚪️ Unconfigured"

if [ "$COUNT" -eq 0 ] && [ -n "$FILTER" ]; then
    echo ""
    echo "No agents match filter: '$FILTER'"
    echo "Try without filter or check available agents."
fi