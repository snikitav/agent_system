#!/bin/bash

# agent_system - Find Agent by Capability Script
# Usage: find_agent.sh <capability> [--available] [--type <type>]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

AGENTS_DIR="$AGENT_SYSTEM_DIR/agents"
CONFIG_DIR="$AGENTS_DIR/configs"
STATUS_DIR="$AGENT_SYSTEM_DIR/status"
mkdir -p "$AGENTS_DIR" "$CONFIG_DIR"

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

AVAILABLE_ONLY=false
AGENT_TYPE=""

# Parse arguments
if [ $# -eq 0 ]; then
    echo "Usage: find_agent.sh <capability> [--available] [--type <type>]"
    echo ""
    echo "Examples:"
    echo "  find_agent.sh code_analysis           # Find agents with code analysis capability"
    echo "  find_agent.sh bash --available        # Find available agents with bash"
    echo "  find_agent.sh execution --type llm    # Find LLM agents with execution"
    echo ""
    echo "Common capabilities:"
    echo "  code_analysis, bash_command_execution, file_operations,"
    echo "  api_integration, data_processing, monitoring, testing"
    exit 1
fi

CAPABILITY="$1"
shift

while [[ $# -gt 0 ]]; do
    case $1 in
        --available|-a)
            AVAILABLE_ONLY=true
            shift
            ;;
        --type|-t)
            AGENT_TYPE="$2"
            shift 2
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

echo "=== Finding agents with capability: '$CAPABILITY' ==="
if [ -n "$AGENT_TYPE" ]; then
    echo "Filtering by type: '$AGENT_TYPE'"
fi
if [ "$AVAILABLE_ONLY" = true ]; then
    echo "Only showing available agents"
fi
echo ""

# Find all configured agents
CONFIG_FILES=$(find "$CONFIG_DIR" -name "*.json" -type f)

if [ -z "$CONFIG_FILES" ]; then
    echo "No agents configured in the system."
    echo "Use './scripts/register_agent.sh <name>' to register agents."
    exit 0
fi

COUNT=0
for CONFIG_FILE in $CONFIG_FILES; do
    AGENT_NAME=$(basename "$CONFIG_FILE" .json)
    
    # Check if agent has the capability
    HAS_CAPABILITY=false
    if $JQ_CMD -e ".capabilities | map(. == \"$CAPABILITY\") | any" "$CONFIG_FILE" >/dev/null 2>&1; then
        HAS_CAPABILITY=true
    elif $JQ_CMD -e ".capabilities | map(test(\"$CAPABILITY\"; \"i\")) | any" "$CONFIG_FILE" >/dev/null 2>&1; then
        HAS_CAPABILITY=true
    fi
    
    if [ "$HAS_CAPABILITY" = false ]; then
        continue
    fi
    
    # Check agent type filter
    if [ -n "$AGENT_TYPE" ]; then
        CONFIG_TYPE=$($JQ_CMD -r '.type // ""' "$CONFIG_FILE" 2>/dev/null || echo "")
        if [ "$CONFIG_TYPE" != "$AGENT_TYPE" ]; then
            continue
        fi
    fi
    
    # Check availability if requested
    if [ "$AVAILABLE_ONLY" = true ]; then
        STATUS_FILE="$STATUS_DIR/${AGENT_NAME}_last_active"
        if [ ! -f "$STATUS_FILE" ]; then
            continue
        fi
        
        LAST_ACTIVE=$(cat "$STATUS_FILE")
        CURRENT_TIME=$(date +%s)
        TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
        
        if [ "$TIME_DIFF" -gt 300 ]; then  # 5 minutes
            continue
        fi
    fi
    
    COUNT=$((COUNT + 1))
    
    # Get agent details
    DESCRIPTION=$($JQ_CMD -r '.description // ""' "$CONFIG_FILE" 2>/dev/null || echo "")
    AGENT_TYPE_CONFIG=$($JQ_CMD -r '.type // "unknown"' "$CONFIG_FILE" 2>/dev/null || echo "unknown")
    CAPABILITIES=$($JQ_CMD -r '.capabilities[]' "$CONFIG_FILE" 2>/dev/null | tr '\n' ',' | sed 's/,$//' || echo "")
    
    # Check status
    STATUS_FILE="$STATUS_DIR/${AGENT_NAME}_last_active"
    if [ -f "$STATUS_FILE" ]; then
        LAST_ACTIVE=$(cat "$STATUS_FILE")
        CURRENT_TIME=$(date +%s)
        TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
        
        if [ "$TIME_DIFF" -lt 60 ]; then
            STATUS="🟢 Active"
        elif [ "$TIME_DIFF" -lt 300 ]; then
            STATUS="🟡 Idle"
        else
            STATUS="🔴 Inactive"
        fi
    else
        STATUS="⚪️ Never active"
    fi
    
    echo "Agent: $AGENT_NAME"
    echo "  Type: $AGENT_TYPE_CONFIG"
    echo "  Status: $STATUS"
    
    if [ -n "$DESCRIPTION" ]; then
        echo "  Description: $DESCRIPTION"
    fi
    
    # Show matching capability
    MATCHING_CAPS=$(echo "$CAPABILITIES" | tr ',' '\n' | grep -i "$CAPABILITY" | tr '\n' ',' | sed 's/,$//')
    if [ -n "$MATCHING_CAPS" ]; then
        echo "  Matching capabilities: $MATCHING_CAPS"
    fi
    
    # Show all capabilities
    ALL_CAPS_PREVIEW=$(echo "$CAPABILITIES" | cut -c1-50)
    if [ ${#CAPABILITIES} -gt 50 ]; then
        ALL_CAPS_PREVIEW="$ALL_CAPS_PREVIEW..."
    fi
    echo "  All capabilities: $ALL_CAPS_PREVIEW"
    
    # Show configuration
    echo "  Config: $(realpath --relative-to="$AGENT_SYSTEM_DIR" "$CONFIG_FILE")"
    
    echo ""
done

if [ "$COUNT" -eq 0 ]; then
    echo "No agents found with capability: '$CAPABILITY'"
    if [ -n "$AGENT_TYPE" ]; then
        echo "and type: '$AGENT_TYPE'"
    fi
    if [ "$AVAILABLE_ONLY" = true ]; then
        echo "and availability: active"
    fi
    echo ""
    echo "Try:"
    echo "  1. Remove --available flag to see all agents"
    echo "  2. Remove --type filter"
    echo "  3. Check registered agents: ./scripts/list_agents.sh"
    echo "  4. Register new agents with needed capabilities"
else
    echo "Found $COUNT agent(s) with capability '$CAPABILITY'"
    echo ""
    echo "Send task to agent: ./scripts/send_message.sh <from> <agent_name> TASK 'Task description'"
fi