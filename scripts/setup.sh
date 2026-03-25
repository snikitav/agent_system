#!/bin/bash

# agent_system - Setup Script
# Usage: source setup.sh OR ./setup.sh

set -e

# Get script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

echo "=== Agent System Setup ==="
echo "System directory: $AGENT_SYSTEM_DIR"
echo ""

# Check dependencies
echo "Checking dependencies..."
MISSING_DEPS=""

# Check for jq
if ! command -v jq &> /dev/null; then
    MISSING_DEPS="$MISSING_DEPS jq"
    echo "❌ jq not found. Install with: sudo apt-get install jq"
else
    echo "✅ jq found"
fi

# Check for other dependencies
if ! command -v date &> /dev/null; then
    echo "⚠️  date command not found (unexpected)"
fi

if [ -n "$MISSING_DEPS" ]; then
    echo ""
    echo "Missing dependencies:$MISSING_DEPS"
    echo "Please install them before using the agent system."
    exit 1
fi

# Create necessary directories
echo ""
echo "Creating directory structure..."
mkdir -p "$AGENT_SYSTEM_DIR"/{inbox,outbox,archive,status,logs,sessions,config,scripts,scheduled}

# Make scripts executable
echo "Making scripts executable..."
chmod +x "$AGENT_SYSTEM_DIR"/scripts/*.sh 2>/dev/null || true

# Create aliases
echo ""
echo "Creating directory structure..."
mkdir -p "$AGENT_SYSTEM_DIR"/{agents/{templates,configs},inbox,outbox,archive,status,logs,sessions,config,scripts,examples,scheduled}

# Make scripts executable
echo "Making scripts executable..."
chmod +x "$AGENT_SYSTEM_DIR"/scripts/*.sh 2>/dev/null || true

echo ""
echo "Creating aliases (add to your ~/.bashrc if desired):"
echo ""
echo "alias agent-send='$AGENT_SYSTEM_DIR/scripts/send_message.sh'"
echo "alias agent-recv='$AGENT_SYSTEM_DIR/scripts/receive_messages.sh'"
echo "alias agent-status='$AGENT_SYSTEM_DIR/scripts/check_status.sh'"
echo "alias agent-monitor='$AGENT_SYSTEM_DIR/scripts/monitor.sh'"
echo "alias agent-clean='$AGENT_SYSTEM_DIR/scripts/cleanup.sh'"
echo "alias agent-register='$AGENT_SYSTEM_DIR/scripts/register_agent.sh'"
echo "alias agent-list='$AGENT_SYSTEM_DIR/scripts/list_agents.sh'"
echo "alias agent-find='$AGENT_SYSTEM_DIR/scripts/find_agent.sh'"
echo "alias agent-route='$AGENT_SYSTEM_DIR/scripts/route_task.sh'"
echo "alias agent-schedule='$AGENT_SYSTEM_DIR/scripts/scheduler.sh'"
echo ""

# Create environment variables
echo "Setting environment variables:"
echo "export AGENT_SYSTEM_DIR=\"$AGENT_SYSTEM_DIR\""
echo "export PATH=\"\$PATH:$AGENT_SYSTEM_DIR/scripts\""
echo ""

# Ask if user wants to add to bashrc
read -p "Do you want to add aliases to your ~/.bashrc? (y/N): " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    cat >> ~/.bashrc << EOF

# Agent System Aliases
export AGENT_SYSTEM_DIR="$AGENT_SYSTEM_DIR"
alias agent-send='$AGENT_SYSTEM_DIR/scripts/send_message.sh'
alias agent-recv='$AGENT_SYSTEM_DIR/scripts/receive_messages.sh'
alias agent-status='$AGENT_SYSTEM_DIR/scripts/check_status.sh'
alias agent-monitor='$AGENT_SYSTEM_DIR/scripts/monitor.sh'
alias agent-clean='$AGENT_SYSTEM_DIR/scripts/cleanup.sh'
alias agent-register='$AGENT_SYSTEM_DIR/scripts/register_agent.sh'
alias agent-list='$AGENT_SYSTEM_DIR/scripts/list_agents.sh'
alias agent-find='$AGENT_SYSTEM_DIR/scripts/find_agent.sh'
alias agent-route='$AGENT_SYSTEM_DIR/scripts/route_task.sh'
alias agent-schedule='$AGENT_SYSTEM_DIR/scripts/scheduler.sh'
export PATH="\$PATH:$AGENT_SYSTEM_DIR/scripts"
EOF
    echo "Added to ~/.bashrc. Run 'source ~/.bashrc' to apply."
fi

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Quick start:"
echo "1. Send a message:   agent-send alice bob TASK 'Hello world'"
echo "2. Check messages:   agent-recv bob list"
echo "3. Process messages: agent-recv bob process-one"
echo "4. Monitor system:   agent-monitor"
echo "5. Check status:     agent-status"
echo ""
echo "For more details, see the README.md file in $AGENT_SYSTEM_DIR"