#!/bin/bash

# agent_system - Cleanup Script
# Usage: cleanup.sh [days_to_keep] [dry_run]

set -e

# Set PATH to include common locations
export PATH="/usr/bin:/bin:/usr/local/bin:/usr/sbin:/sbin:$PATH"

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_SYSTEM_DIR="$(dirname "$SCRIPT_DIR")"

DAYS_TO_KEEP="${1:-7}"
DRY_RUN="${2:-false}"

LOG_DIR="$AGENT_SYSTEM_DIR/logs"
mkdir -p "$LOG_DIR"

log() {
    local level="$1"
    local message="$2"
    local timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    echo "[$timestamp] [$level] $message" >> "$LOG_DIR/cleanup.log"
}

echo "=== Agent System Cleanup ==="
echo "Removing files older than $DAYS_TO_KEEP days"
echo "Dry run: $DRY_RUN"
echo ""

TOTAL_REMOVED=0
TOTAL_SIZE=0

# Function to clean directory
clean_directory() {
    local dir="$1"
    local pattern="$2"
    local description="$3"
    
    if [ ! -d "$dir" ]; then
        return
    fi
    
    echo "Cleaning $description..."
    
    # Find old files
    OLD_FILES=$(find "$dir" -name "$pattern" -type f -mtime "+$DAYS_TO_KEEP")
    COUNT=$(echo "$OLD_FILES" | wc -l)
    
    if [ "$COUNT" -eq 0 ]; then
        echo "  No files to remove"
        return
    fi
    
    echo "  Found $COUNT file(s)"
    
    # Calculate total size
    SIZE=0
    for file in $OLD_FILES; do
        if [ -f "$file" ]; then
            FILESIZE=$(stat -c%s "$file" 2>/dev/null || echo "0")
            SIZE=$((SIZE + FILESIZE))
        fi
    done
    
    SIZE_MB=$(echo "scale=2; $SIZE / 1048576" | bc)
    echo "  Total size: $SIZE_MB MB"
    
    # Remove or dry run
    if [ "$DRY_RUN" = "true" ] || [ "$DRY_RUN" = "1" ]; then
        echo "  [DRY RUN] Would remove:"
        echo "$OLD_FILES" | head -5 | while read -r file; do
            echo "    - $file"
        done
        if [ "$COUNT" -gt 5 ]; then
            echo "    ... and $((COUNT - 5)) more"
        fi
    else
        echo "$OLD_FILES" | xargs -I {} rm -v {}
        log "INFO" "Removed $COUNT files from $dir ($SIZE_MB MB)"
        TOTAL_REMOVED=$((TOTAL_REMOVED + COUNT))
        TOTAL_SIZE=$((TOTAL_SIZE + SIZE))
    fi
    
    echo ""
}

# Clean archived messages
clean_directory "$AGENT_SYSTEM_DIR/archive" "*.json" "archived messages"

# Clean old log files (keep for 30 days)
clean_directory "$LOG_DIR" "*.log" "log files (keeping 30 days)"

# Clean old status files (keep for 14 days)
clean_directory "$AGENT_SYSTEM_DIR/status" "*_last_active" "status files (keeping 14 days)"

# Clean empty directories
echo "Removing empty directories..."
if [ "$DRY_RUN" = "true" ] || [ "$DRY_RUN" = "1" ]; then
    find "$AGENT_SYSTEM_DIR"/{inbox,outbox,archive} -type d -empty 2>/dev/null | while read -r dir; do
        echo "  [DRY RUN] Would remove empty directory: $dir"
    done
else
    find "$AGENT_SYSTEM_DIR"/{inbox,outbox,archive} -type d -empty 2>/dev/null -delete
    EMPTY_COUNT=$(find "$AGENT_SYSTEM_DIR"/{inbox,outbox,archive} -type d -empty 2>/dev/null | wc -l)
    echo "  Removed empty directories"
fi

if [ "$DRY_RUN" = "false" ] && [ "$DRY_RUN" != "1" ]; then
    TOTAL_SIZE_MB=$(echo "scale=2; $TOTAL_SIZE / 1048576" | bc)
    echo ""
    echo "=== Cleanup Summary ==="
    echo "Total files removed: $TOTAL_REMOVED"
    echo "Total space freed: $TOTAL_SIZE_MB MB"
    log "INFO" "Cleanup completed: removed $TOTAL_REMOVED files, freed $TOTAL_SIZE_MB MB"
    
    # Show disk usage after cleanup
    echo ""
    echo "Current disk usage:"
    du -sh "$AGENT_SYSTEM_DIR"/* 2>/dev/null | while read -r line; do
        echo "  $line"
    done
else
    echo ""
    echo "=== Dry Run Complete ==="
    echo "No files were actually removed."
    echo "Run without 'true' or '1' as second argument to actually remove files."
fi