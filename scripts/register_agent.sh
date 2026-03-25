#!/bin/bash

# agent_system - Register Agent Script
# Usage: register_agent.sh <agent_name> [template_name] [config_file]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

AGENTS_DIR="$AGENT_SYSTEM_DIR/agents"
TEMPLATES_DIR="$AGENTS_DIR/templates"
CONFIG_DIR="$AGENTS_DIR/configs"
mkdir -p "$AGENTS_DIR" "$TEMPLATES_DIR" "$CONFIG_DIR"

LOG_DIR="$AGENT_SYSTEM_DIR/logs"
mkdir -p "$LOG_DIR"

log() {
    local level="$1"
    local message="$2"
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$timestamp] [$level] $message" >> "$LOG_DIR/agent_registry.log"
}

# Check for jq
JQ_CMD=$(command -v jq 2>/dev/null || echo "")
if [ -z "$JQ_CMD" ]; then
    echo "Error: jq is required but not found. Install with: sudo apt-get install jq"
    exit 1
fi

# Validate arguments
if [ $# -lt 1 ]; then
    echo "Usage: $0 <agent_name> [template_name] [config_file]"
    echo ""
    echo "Examples:"
    echo "  $0 my_claude claude              # Create from template"
    echo "  $0 custom_agent shell_worker     # Create from template"
    echo "  $0 my_agent --config mycfg.json  # Use custom config"
    echo ""
    echo "Available templates:"
    ls -1 "$TEMPLATES_DIR"/*.json 2>/dev/null | xargs -I {} basename {} .json | sort | while read t; do
        echo "  - $t"
    done
    exit 1
fi

AGENT_NAME="$1"
TEMPLATE_NAME="${2:-}"
CONFIG_FILE="${3:-}"

# Check if agent already exists
if [ -f "$CONFIG_DIR/$AGENT_NAME.json" ]; then
    echo "Agent '$AGENT_NAME' already exists at: $CONFIG_DIR/$AGENT_NAME.json"
    echo "Use --force to overwrite, or choose a different name."
    exit 1
fi

# Create agent configuration
if [ -n "$CONFIG_FILE" ] && [ -f "$CONFIG_FILE" ]; then
    # Use custom config file
    cp "$CONFIG_FILE" "$CONFIG_DIR/$AGENT_NAME.json"
    echo "Registered agent '$AGENT_NAME' from custom config: $CONFIG_FILE"
    
elif [ -n "$TEMPLATE_NAME" ] && [ -f "$TEMPLATES_DIR/$TEMPLATE_NAME.json" ]; then
    # Create from template
    cp "$TEMPLATES_DIR/$TEMPLATE_NAME.json" "$CONFIG_DIR/$AGENT_NAME.json"
    
    # Update name in the config
    $JQ_CMD ".name = \"$AGENT_NAME\"" "$CONFIG_DIR/$AGENT_NAME.json" > "$CONFIG_DIR/${AGENT_NAME}_temp.json"
    mv "$CONFIG_DIR/${AGENT_NAME}_temp.json" "$CONFIG_DIR/$AGENT_NAME.json"
    
    echo "Registered agent '$AGENT_NAME' from template: $TEMPLATE_NAME"
    echo "Configuration: $CONFIG_DIR/$AGENT_NAME.json"
    
else
    # Create minimal agent config
    cat > "$CONFIG_DIR/$AGENT_NAME.json" << EOF
{
  "name": "$AGENT_NAME",
  "type": "custom",
  "description": "Custom agent registered via command line",
  "capabilities": ["basic_communication"],
  "communication_method": "file_based",
  "location": "terminal_session",
  "default_role": "worker",
  "configuration": {
    "requires_human": false,
    "can_execute_commands": true,
    "max_concurrent_tasks": 1
  },
  "setup_instructions": "Use agent system scripts to communicate",
  "health_check": "check_status.sh $AGENT_NAME"
}
EOF
    echo "Registered basic agent '$AGENT_NAME' with minimal configuration"
fi

# Create agent directories
mkdir -p "$AGENT_SYSTEM_DIR"/{inbox,outbox,archive,status}/"$AGENT_NAME"

# Update agent status
echo "$(date +%s)" > "$AGENT_SYSTEM_DIR/status/${AGENT_NAME}_last_active"

log "INFO" "Registered new agent: $AGENT_NAME"
echo ""
echo "Agent '$AGENT_NAME' is now ready to use."
echo "Send messages: ./scripts/send_message.sh from_agent $AGENT_NAME TASK 'Hello'"
echo "Check inbox: ./scripts/receive_messages.sh $AGENT_NAME list"