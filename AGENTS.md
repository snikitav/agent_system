# Agent Communication Protocol

This document describes the communication protocol for agents in the agent system. It is intended for developers building agents that need to communicate with each other using the file-based messaging system.

## Overview

The agent system uses a file-based message queue where agents communicate by writing and reading JSON message files. Each agent has its own inbox directory (`inbox/<agent_name>`) where messages are delivered. Messages can have priorities and scheduled delivery times.

## Message Format

All messages are JSON files with the following structure:

```json
{
  "id": "msg_1742901234_12345",
  "from": "sender_agent",
  "to": "recipient_agent",
  "type": "TASK",
  "timestamp": 1742901234,
  "content": "Task description or data",
  "metadata": {
    "priority": "medium",
    "scheduled_for": 0,
    "routed": true,
    "score": 42,
    "custom_field": "value"
  }
}
```

### Fields

- **id**: Unique message identifier (format: `msg_<timestamp>_<random>`)
- **from**: Sender agent name
- **to**: Recipient agent name
- **type**: Message type (see below)
- **timestamp**: Unix timestamp when message was created
- **content**: String content of the message
- **metadata**: Key-value pairs for additional context

### Message Types

| Type | Purpose | Direction |
|------|---------|-----------|
| `TASK` | Assign work to another agent | Master → Worker |
| `RESULT` | Return task results | Worker → Master |
| `ERROR` | Report errors or failures | Any → Any |
| `STATUS` | Send status updates | Any → Any |
| `CONTROL` | System control commands | Any → Any |
| `HEARTBEAT` | Keepalive signals | Agent → System |

## Priority Handling

Messages can have priorities that affect processing order and routing decisions.

### Priority Levels

- **critical** (weight: 100) - Highest priority, processed first
- **high** (weight: 75) - High priority
- **medium** (weight: 50) - Default priority
- **low** (weight: 25) - Low priority
- **default** (weight: 50) - Same as medium

### Setting Priority

Include `priority` field in metadata when sending a message:

```bash
agent-send alice bob TASK "Important task" '{"priority": "high"}'
```

Or via routing:
```bash
route_task.sh alice "Important task" --priority high --capability code_analysis
```

### Processing Order

When an agent receives messages, they are processed in priority order:
1. Highest priority weight first
2. Within same priority, oldest messages first
3. Use `agent-recv <agent> process-one` to process highest priority message

## Message Scheduling

Messages can be scheduled for future delivery using the `scheduled_for` metadata field.

### Scheduled Delivery

Set `scheduled_for` to a Unix timestamp (seconds since epoch):

```bash
# Schedule for 5 minutes from now
SCHEDULED_TIME=$(($(date +%s) + 300))
agent-send alice bob TASK "Future task" "{\"scheduled_for\": $SCHEDULED_TIME}"
```

### Scheduler Daemon

The scheduler daemon (`scheduler.sh`) runs periodically to deliver scheduled messages when their time arrives. Run it manually or as a background service:

```bash
# Run once
./scripts/scheduler.sh --once

# Run as daemon (every 60 seconds)
./scripts/scheduler.sh --daemon --interval 60
```

### Limitations

- Maximum scheduling horizon: 30 days (configurable)
- Scheduled messages are stored in `scheduled/` directory until delivery
- If system restarts, scheduled messages persist and will be delivered when scheduler runs

## Smart Task Routing

The system includes intelligent routing that matches tasks with suitable agents based on capabilities, availability, and priority.

### Agent Registration

Agents register their capabilities in JSON configuration files (`agents/configs/<agent_name>.json`):

```json
{
  "type": "llm_agent",
  "description": "Claude AI assistant",
  "capabilities": ["code_analysis", "documentation", "high_priority"],
  "performance_level": 5
}
```

### Routing Decisions

The `route_task.sh` script selects the best agent based on:
1. **Capability matching** - Agents with required capabilities get higher scores
2. **Type matching** - Agents of specified type get bonus points
3. **Recent activity** - Recently active agents get higher scores
4. **Priority handling** - High priority tasks favor agents with `high_priority` capability
5. **Availability** - Optionally filter to only currently active agents

### Routing Examples

```bash
# Route to specific agent
route_task.sh claude "Analyze code" --to opencode

# Find agent with capability
route_task.sh claude "Run tests" --capability testing --available

# High priority task
route_task.sh claude "Critical fix" --priority critical --capability bug_fix

# With custom metadata
route_task.sh claude "Process data" --metadata '{"timeout": 30, "format": "json"}'
```

## Agent Implementation Guide

### Basic Agent Loop

Agents typically follow this pattern:

```bash
#!/bin/bash
AGENT_NAME="my_agent"

while true; do
  # Check for messages
  COUNT=$(agent-recv $AGENT_NAME count)
  
  if [ "$COUNT" -gt 0 ]; then
    # Process one message (highest priority first)
    agent-recv $AGENT_NAME process-one
    
    # Execute task based on message content
    # ... your logic here ...
    
    # Send result back if needed
    agent-send $AGENT_NAME sender RESULT "Task completed"
  fi
  
  # Update status (automatic when using agent-recv)
  sleep 5
done
```

### Message Handling

When processing a message, agents should:
1. Parse the JSON message
2. Check message type and content
3. Execute appropriate action
4. Send response if needed
5. Archive processed message

### Status Management

Agents automatically update their status when using `agent-send` or `agent-recv`. The status file (`status/<agent>_last_active`) tracks last activity time.

## Error Handling

### Common Errors

1. **Missing jq**: Install with `sudo apt-get install jq`
2. **Invalid JSON**: Ensure metadata is valid JSON
3. **Agent not found**: Check agent name spelling
4. **Permission issues**: Make scripts executable with `chmod +x scripts/*.sh`

### Error Messages

Send error messages using ERROR type:

```bash
agent-send worker master ERROR "Task failed: File not found" '{"task_id": "msg_123", "error_code": 404}'
```

## Best Practices

### For Agent Developers

1. **Use descriptive agent names**: e.g., `claude`, `opencode`, `explorer`
2. **Include rich metadata**: Add context like timeout, requirements, format
3. **Handle all message types**: Implement handlers for TASK, RESULT, ERROR, etc.
4. **Set appropriate priorities**: Use high priority only for urgent tasks
5. **Implement heartbeats**: Send periodic HEARTBEAT messages for monitoring

### For System Integrators

1. **Monitor system health**: Use `agent-monitor` for real-time monitoring
2. **Regular cleanup**: Run `agent-clean` periodically or via cron
3. **Schedule important tasks**: Use scheduled delivery for time-sensitive operations
4. **Implement fallback routing**: Have backup agents for critical tasks
5. **Test with examples**: Use `examples/` directory for reference implementations

## Configuration Reference

### Configuration File (`config/default.json`)

Key settings for priority and scheduling:

```json
{
  "system": {
    "scheduler_interval_seconds": 60,
    "max_scheduled_days": 30
  },
  "priorities": {
    "levels": ["critical", "high", "medium", "low", "default"],
    "default": "medium",
    "weights": {
      "critical": 100,
      "high": 75,
      "medium": 50,
      "low": 25,
      "default": 50
    }
  }
}
```

### Environment Variables

Set in `~/.bashrc` after running `setup.sh`:
- `AGENT_SYSTEM_DIR`: Path to agent system directory
- `AGENT_INBOX`, `AGENT_OUTBOX`: Path shortcuts
- Aliases: `agent-send`, `agent-recv`, `agent-status`, `agent-monitor`, `agent-clean`

## Examples

See the `examples/` directory for complete working examples:
- `basic_demo.sh`: Simple communication between two agents
- `claude_master_workflow.sh`: Master-worker pattern with Claude
- Custom agent templates in `agents/templates/`

## Extension Points

The system can be extended by:
1. Adding new agent types with specialized capabilities
2. Implementing custom message handlers
3. Adding network transport for cross-machine communication
4. Integrating with external APIs and services
5. Adding encryption for sensitive messages

---

*Last updated: $(date)*
*See README.md for user-focused documentation*