#!/bin/bash
# cleanup-claude-sessions.sh
# Kill orphaned Claude Code session processes to free RAM.
# Preserves active terminal sessions — only cleans up backgrounded/detached processes.

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

CLAUDE_BIN="${CLAUDE_BIN:-claude}"

usage() {
    echo "Usage: $(basename "$0") [--dry-run | --help]"
    echo
    echo "Kill orphaned Claude Code session processes to free RAM."
    echo "Only kills processes with no attached terminal (TTY = '??' or '?')."
    echo "Active terminal sessions are preserved."
    echo
    echo "Options:"
    echo "  --dry-run  Preview what would be killed without actually killing"
    echo "  --help     Show this help message"
    exit 0
}

DRY_RUN=false
case "${1:-}" in
    --dry-run)
        DRY_RUN=true
        echo -e "${YELLOW}[DRY RUN] Preview only — no processes will be killed${NC}"
        echo
        ;;
    --help|-h)
        usage
        ;;
    "")
        ;;
    *)
        echo "Unknown option: $1"
        usage
        ;;
esac

echo "========================================="
echo " Claude Code Session Cleanup"
echo "========================================="
echo

# Match Claude Code processes by process name (comm field), not full command line.
# This avoids false positives from unrelated processes that have "claude" in their
# arguments (e.g., chroma-mcp with --data-dir ~/.claude-mem/...).
# claude-mem is a plugin-specific daemon (optional, from the claude-mem plugin).
CLAUDE_COMM_GREP='[c]laude$|[c]laude-mem'

# Stats before cleanup (uses comm field to avoid false positives)
BEFORE_COUNT=$(ps -eo comm | grep -cE "$CLAUDE_COMM_GREP" || echo 0)
BEFORE_RAM=$(ps -eo rss,comm | awk '/claude$|claude-mem/ {sum += $1} END {printf "%.0f", sum/1024}')

echo -e "Before: ${RED}${BEFORE_COUNT} processes${NC}, using ${RED}${BEFORE_RAM} MB${NC} RAM"
echo

# Collect PIDs — only kill orphans (no TTY), preserve active sessions.
# On macOS, no-TTY shows as "??". On Linux, it shows as "?".
PIDS_TO_KILL=()
PIDS_TO_SKIP=()

while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    pid=$(echo "$line" | awk '{print $1}')
    tty_val=$(echo "$line" | awk '{print $2}')

    # Skip self
    [[ "$pid" == "$$" ]] && continue

    # Has TTY = active session, keep it.
    # No-TTY is "??" on macOS, "?" on Linux.
    if [[ "$tty_val" != "??" && "$tty_val" != "?" ]]; then
        PIDS_TO_SKIP+=("$pid ($tty_val)")
        continue
    fi

    # No TTY = orphan, mark for cleanup
    PIDS_TO_KILL+=("$pid")
done < <(ps -eo pid,tty,comm | grep -E "$CLAUDE_COMM_GREP" | awk '{print $1, $2}')

# Find child processes (node workers, etc.)
# Uses ps instead of pgrep for broader compatibility
CHILD_PIDS=()
if [[ ${#PIDS_TO_KILL[@]} -gt 0 ]]; then
    for pid in "${PIDS_TO_KILL[@]}"; do
        while IFS= read -r child_pid; do
            [[ -n "$child_pid" ]] && CHILD_PIDS+=("$child_pid")
        done < <(ps -eo pid,ppid | awk -v ppid="$pid" '$2 == ppid {print $1}' 2>/dev/null || true)
    done
fi

# Merge
ALL_PIDS=()
[[ ${#PIDS_TO_KILL[@]} -gt 0 ]] && ALL_PIDS+=("${PIDS_TO_KILL[@]}")
[[ ${#CHILD_PIDS[@]} -gt 0 ]] && ALL_PIDS+=("${CHILD_PIDS[@]}")

if [[ ${#ALL_PIDS[@]} -eq 0 ]]; then
    echo -e "${GREEN}No orphaned processes found. All clean!${NC}"
    exit 0
fi

echo "Found ${#ALL_PIDS[@]} orphaned processes to clean up"
if [[ ${#PIDS_TO_SKIP[@]} -gt 0 ]]; then
    echo -e "${GREEN}Preserving active sessions: ${PIDS_TO_SKIP[*]}${NC}"
fi
echo

if $DRY_RUN; then
    echo "Processes that would be cleaned:"
    printf "  %-8s %-10s %-12s %s\n" "PID" "RSS (MB)" "ELAPSED" "COMMAND"
    echo "  ----------------------------------------------------------"
    for pid in "${ALL_PIDS[@]}"; do
        ps -p "$pid" -o pid,rss,etime,command 2>/dev/null | tail -1 | awk '{printf "  %-8s %-10.0f %-12s ", $1, $2/1024, $3; for(i=4;i<=NF;i++) printf "%s ", $i; printf "\n"}' || true
    done
    echo
    echo -e "${YELLOW}Run without --dry-run to execute cleanup${NC}"
    exit 0
fi

# Graceful shutdown: SIGTERM first
echo "Sending SIGTERM..."
for pid in "${ALL_PIDS[@]}"; do
    kill -TERM "$pid" 2>/dev/null || true
done

# Wait for graceful exit
sleep 3

# Force kill stragglers
REMAINING=0
for pid in "${ALL_PIDS[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then
        kill -9 "$pid" 2>/dev/null || true
        REMAINING=$((REMAINING + 1))
    fi
done

[[ $REMAINING -gt 0 ]] && echo "Force-killed $REMAINING stubborn processes"

# Stats after cleanup
sleep 1
AFTER_COUNT=$(ps -eo comm | grep -cE "$CLAUDE_COMM_GREP" || echo 0)
AFTER_RAM=$(ps -eo rss,comm | awk '/claude$|claude-mem/ {sum += $1} END {printf "%.0f", sum/1024}')
FREED=$((BEFORE_RAM - AFTER_RAM))
[[ $FREED -lt 0 ]] && FREED=0

echo
echo "========================================="
echo -e " Cleanup complete!"
echo -e " Before: ${RED}${BEFORE_COUNT} processes, ${BEFORE_RAM} MB${NC}"
echo -e " After:  ${GREEN}${AFTER_COUNT} processes, ${AFTER_RAM} MB${NC}"
echo -e " Freed:  ${GREEN}${FREED} MB${NC} RAM"
echo "========================================="
