#!/bin/bash

# agent_system - Smart Task Routing Script
# Usage: route_task.sh <from_agent> <task_description> [--to <agent_name>] [--capability <capability>]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"
SCRIPTS_DIR="$AGENT_SYSTEM_DIR/scripts"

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

# Parse arguments
if [ $# -lt 2 ]; then
    echo "Usage: route_task.sh <from_agent> <task_description> [options]"
    echo ""
    echo "Options:"
    echo "  --to <agent_name>          Send directly to specified agent"
    echo "  --capability <capability>  Find agent with specific capability"
    echo "  --type <agent_type>        Find agent of specific type"
    echo "  --available                Only consider available agents"
    echo "  --dry-run                  Show routing decision without sending"
    echo "  --help                     Show this help"
    echo ""
    echo "Examples:"
    echo "  route_task.sh claude 'Search for pattern in code' --capability code_analysis"
    echo "  route_task.sh alice 'Run tests' --to test_runner"
    echo "  route_task.sh bob 'Monitor system' --type shell_executor --available"
    exit 1
fi

FROM_AGENT="$1"
TASK_DESCRIPTION="$2"
shift 2

TARGET_AGENT=""
CAPABILITY=""
AGENT_TYPE=""
AVAILABLE_ONLY=false
DRY_RUN=false
PRIORITY="medium"
METADATA="{}"

while [[ $# -gt 0 ]]; do
    case $1 in
        --to)
            TARGET_AGENT="$2"
            shift 2
            ;;
        --capability|-c)
            CAPABILITY="$2"
            shift 2
            ;;
        --type|-t)
            AGENT_TYPE="$2"
            shift 2
            ;;
        --available|-a)
            AVAILABLE_ONLY=true
            shift
            ;;
        --dry-run|-d)
            DRY_RUN=true
            shift
            ;;
        --priority|-p)
            PRIORITY="$2"
            shift 2
            ;;
        --metadata|-m)
            METADATA="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: route_task.sh <from_agent> <task_description> [options]"
            echo ""
            echo "Options:"
            echo "  --to <agent_name>          Send directly to specified agent"
            echo "  --capability <capability>  Find agent with specific capability"
            echo "  --type <agent_type>        Find agent of specific type"
            echo "  --available                Only consider available agents"
            echo "  --priority <priority>      Task priority (critical/high/medium/low/default)"
            echo "  --metadata <json>          Additional metadata as JSON"
            echo "  --dry-run                  Show routing decision without sending"
            echo "  --help                     Show this help"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

echo "=== Smart Task Routing ==="
echo "From: $FROM_AGENT"
echo "Task: $TASK_DESCRIPTION"
echo "Priority: $PRIORITY"
echo ""

# Validate priority
PRIORITY_LEVELS=$($JQ_CMD -r '.priorities.levels | join(" ")' "$CONFIG_FILE" 2>/dev/null || echo "critical high medium low default")
if [[ ! " $PRIORITY_LEVELS " =~ " $PRIORITY " ]]; then
    echo "Error: Invalid priority '$PRIORITY'. Must be one of: $PRIORITY_LEVELS"
    exit 1
fi

# Validate metadata JSON
if ! echo "$METADATA" | $JQ_CMD . > /dev/null 2>&1; then
    echo "Error: Invalid JSON in metadata"
    exit 1
fi

# Merge metadata with priority
MERGED_METADATA=$(echo "$METADATA" | $JQ_CMD --arg priority "$PRIORITY" '.priority = $priority')

# If target agent is specified, route directly
if [ -n "$TARGET_AGENT" ]; then
    echo "Routing directly to specified agent: $TARGET_AGENT"
    
    if [ "$DRY_RUN" = true ]; then
        echo "[DRY RUN] Would send task to: $TARGET_AGENT"
        exit 0
    fi
    
    # Send the message with merged metadata
    ROUTING_METADATA="{\"routed\": true, \"description\": \"$TASK_DESCRIPTION\"}"
    FINAL_METADATA=$(echo "$MERGED_METADATA" "$ROUTING_METADATA" | $JQ_CMD -s '.[0] * .[1]')
    "$SCRIPTS_DIR/send_message.sh" "$FROM_AGENT" "$TARGET_AGENT" TASK "$TASK_DESCRIPTION" "$FINAL_METADATA"
    echo "Task sent to $TARGET_AGENT"
    exit 0
fi

# Find suitable agents based on capability and type
echo "Finding suitable agents..."
echo ""

CONFIG_FILES=$(find "$CONFIG_DIR" -name "*.json" -type f)

if [ -z "$CONFIG_FILES" ]; then
    echo "No agents configured. Using fallback routing."
    
    # Fallback: find any active agent
    ACTIVE_AGENTS=$(find "$STATUS_DIR" -name "*_last_active" -type f -exec basename {} _last_active \; | sort)
    
    if [ -z "$ACTIVE_AGENTS" ]; then
        echo "Error: No agents available for routing."
        echo "Register agents first: ./scripts/register_agent.sh <name>"
        exit 1
    fi
    
    # Pick first active agent
    TARGET_AGENT=$(echo "$ACTIVE_AGENTS" | head -1)
    echo "Fallback: routing to first active agent: $TARGET_AGENT"
    
    if [ "$DRY_RUN" = true ]; then
        echo "[DRY RUN] Would send task to: $TARGET_AGENT (fallback)"
        exit 0
    fi
    
    # Send the message with merged metadata
    ROUTING_METADATA="{\"routed\": true, \"method\": \"fallback\"}"
    FINAL_METADATA=$(echo "$MERGED_METADATA" "$ROUTING_METADATA" | $JQ_CMD -s '.[0] * .[1]')
    "$SCRIPTS_DIR/send_message.sh" "$FROM_AGENT" "$TARGET_AGENT" TASK "$TASK_DESCRIPTION" "$FINAL_METADATA"
    echo "Task sent to $TARGET_AGENT (fallback routing)"
    exit 0
fi

# Score agents based on suitability
declare -A AGENT_SCORES
declare -A AGENT_TYPES
declare -A AGENT_DESCRIPTIONS

for CONFIG_FILE in $CONFIG_FILES; do
    AGENT_NAME=$(basename "$CONFIG_FILE" .json)
    SCORE=0
    
    # Skip the sender
    if [ "$AGENT_NAME" = "$FROM_AGENT" ]; then
        continue
    fi
    
    # Check availability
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
    
    # Get agent details
    AGENT_TYPE_CONFIG=$($JQ_CMD -r '.type // ""' "$CONFIG_FILE" 2>/dev/null || echo "")
    DESCRIPTION=$($JQ_CMD -r '.description // ""' "$CONFIG_FILE" 2>/dev/null || echo "")
    CAPABILITIES=$($JQ_CMD -r '.capabilities[]' "$CONFIG_FILE" 2>/dev/null || echo "")
    
    AGENT_TYPES["$AGENT_NAME"]="$AGENT_TYPE_CONFIG"
    AGENT_DESCRIPTIONS["$AGENT_NAME"]="$DESCRIPTION"
    
    # Score based on capability match
    if [ -n "$CAPABILITY" ]; then
        if echo "$CAPABILITIES" | grep -qi "$CAPABILITY"; then
            SCORE=$((SCORE + 10))
            # Exact match bonus
            if echo "$CAPABILITIES" | grep -q "^$CAPABILITY$"; then
                SCORE=$((SCORE + 5))
            fi
        fi
    fi
    
    # Score based on type match
    if [ -n "$AGENT_TYPE" ] && [ "$AGENT_TYPE_CONFIG" = "$AGENT_TYPE" ]; then
        SCORE=$((SCORE + 5))
    fi
    
    # Score based on priority
    if [[ "$PRIORITY" == "critical" || "$PRIORITY" == "high" ]]; then
        # Bonus for agents that handle high priority tasks
        if echo "$CAPABILITIES" | grep -qi "high_priority\|critical_tasks"; then
            SCORE=$((SCORE + 15))
        fi
        # Extra importance on recent activity for high priority tasks
        # (already covered by recent activity score)
    fi
    
    # Score based on recent activity
    STATUS_FILE="$STATUS_DIR/${AGENT_NAME}_last_active"
    if [ -f "$STATUS_FILE" ]; then
        LAST_ACTIVE=$(cat "$STATUS_FILE")
        CURRENT_TIME=$(date +%s)
        TIME_DIFF=$((CURRENT_TIME - LAST_ACTIVE))
        
        if [ "$TIME_DIFF" -lt 60 ]; then
            SCORE=$((SCORE + 3))  # Recently active
        elif [ "$TIME_DIFF" -lt 300 ]; then
            SCORE=$((SCORE + 1))  # Somewhat active
        fi
    fi
    
    # Base score for being configured
    SCORE=$((SCORE + 1))
    
    if [ $SCORE -gt 0 ]; then
        AGENT_SCORES["$AGENT_NAME"]=$SCORE
    fi
done

if [ ${#AGENT_SCORES[@]} -eq 0 ]; then
    echo "No suitable agents found with given criteria."
    echo ""
    echo "Suggestions:"
    echo "  1. Remove --available flag"
    echo "  2. Use different capability or type"
    echo "  3. Register new agents: ./scripts/register_agent.sh"
    echo "  4. Check agent status: ./scripts/list_agents.sh"
    exit 1
fi

# Sort agents by score
echo "Candidate agents (sorted by suitability):"
echo "----------------------------------------"

# Convert associative array to list for sorting
for AGENT_NAME in "${!AGENT_SCORES[@]}"; do
    SCORE=${AGENT_SCORES[$AGENT_NAME]}
    printf "%-20s Score: %2d  Type: %-15s\n" "$AGENT_NAME" "$SCORE" "${AGENT_TYPES[$AGENT_NAME]}"
done | sort -k3,3nr | head -5

# Pick best agent
BEST_AGENT=$(for AGENT_NAME in "${!AGENT_SCORES[@]}"; do
    echo "${AGENT_SCORES[$AGENT_NAME]} $AGENT_NAME"
done | sort -rn | head -1 | cut -d' ' -f2-)

BEST_SCORE=${AGENT_SCORES[$BEST_AGENT]}

echo ""
echo "Selected agent: $BEST_AGENT (score: $BEST_SCORE)"
echo "Type: ${AGENT_TYPES[$BEST_AGENT]}"
if [ -n "${AGENT_DESCRIPTIONS[$BEST_AGENT]}" ]; then
    echo "Description: ${AGENT_DESCRIPTIONS[$BEST_AGENT]}"
fi

if [ "$DRY_RUN" = true ]; then
    echo ""
    echo "[DRY RUN] Would send task to: $BEST_AGENT"
    echo "Use without --dry-run to actually send."
    exit 0
fi

echo ""
echo "Sending task to $BEST_AGENT..."

# Send the message with merged metadata
ROUTING_METADATA="{\"routed\": true, \"score\": $BEST_SCORE, \"criteria\": {\"capability\": \"$CAPABILITY\", \"type\": \"$AGENT_TYPE\", \"available_only\": $AVAILABLE_ONLY}}"
FINAL_METADATA=$(echo "$MERGED_METADATA" "$ROUTING_METADATA" | $JQ_CMD -s '.[0] * .[1]')
"$SCRIPTS_DIR/send_message.sh" "$FROM_AGENT" "$BEST_AGENT" TASK "$TASK_DESCRIPTION" "$FINAL_METADATA"

echo "Task successfully routed to $BEST_AGENT"