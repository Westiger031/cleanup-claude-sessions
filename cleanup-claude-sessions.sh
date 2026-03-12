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

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
    DRY_RUN=true
    echo -e "${YELLOW}[DRY RUN] Preview only — no processes will be killed${NC}"
    echo
fi

echo "========================================="
echo " Claude Code Session Cleanup"
echo "========================================="
echo

# Resolve claude binary path
CLAUDE_PATH=$(which "$CLAUDE_BIN" 2>/dev/null || echo "$CLAUDE_BIN")

# Stats before cleanup
BEFORE_COUNT=$(ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | wc -l | tr -d ' ')
BEFORE_RAM=$(ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | awk '{sum += $6} END {printf "%.0f", sum/1024}')

echo -e "Before: ${RED}${BEFORE_COUNT} processes${NC}, using ${RED}${BEFORE_RAM} MB${NC} RAM"
echo

# Collect PIDs — only kill orphans (TTY = ??), preserve active sessions
PIDS_TO_KILL=()
PIDS_TO_SKIP=()

while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    pid=$(echo "$line" | awk '{print $1}')
    tty_val=$(echo "$line" | awk '{print $2}')

    # Skip self
    [[ "$pid" == "$$" ]] && continue

    # Has TTY = active session, keep it
    if [[ "$tty_val" != "??" ]]; then
        PIDS_TO_SKIP+=("$pid ($tty_val)")
        continue
    fi

    # TTY ?? = orphan, mark for cleanup
    PIDS_TO_KILL+=("$pid")
done < <(ps -eo pid,tty,command | grep -E "claude|claude-mem" | grep -v grep | grep -v "cleanup-claude" | awk '{print $1, $2}')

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
AFTER_COUNT=$(ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | wc -l | tr -d ' ')
AFTER_RAM=$(ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | awk '{sum += $6} END {printf "%.0f", sum/1024}')
FREED=$((BEFORE_RAM - AFTER_RAM))

echo
echo "========================================="
echo -e " Cleanup complete!"
echo -e " Before: ${RED}${BEFORE_COUNT} processes, ${BEFORE_RAM} MB${NC}"
echo -e " After:  ${GREEN}${AFTER_COUNT} processes, ${AFTER_RAM} MB${NC}"
echo -e " Freed:  ${GREEN}${FREED} MB${NC} RAM"
echo "========================================="
