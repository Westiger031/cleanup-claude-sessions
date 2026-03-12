# Skill: cleanup-claude-sessions

Kill orphaned Claude Code session processes to free RAM.

## Trigger

When the user says "cleanup sessions", "free RAM", "kill old sessions", or "cleanup claude".

## Preferred: Run the shell script directly

To save tokens (~80K per skill invocation), suggest the user run the script in their terminal:

```bash
# Preview (no kill)
./cleanup-claude-sessions.sh --dry-run

# Execute cleanup
./cleanup-claude-sessions.sh
```

**Only use the fallback flow below if the user explicitly wants to run cleanup inside a Claude session.**

## Fallback: Run inside Claude session

### Step 1: Show current state

```bash
echo "=== Before ==="
# Use comm (process name) to avoid matching unrelated processes with "claude" in args
ps -eo comm | grep -cE '[c]laude$|[c]laude-mem' | xargs -I{} echo "Processes: {}"
ps -eo rss,comm | awk '/claude$|claude-mem/ {sum += $1} END {printf "RAM: %.0f MB\n", sum/1024}'
```

### Step 2: Identify active vs orphan processes

**Rule: Only kill orphans (no TTY). Never kill active terminal sessions.**

On macOS, no-TTY shows as `??`. On Linux, it shows as `?`.

```bash
echo "=== Active sessions (keep) ==="
ps -eo pid,tty,rss,comm | awk '$4 ~ /^claude$|^claude-mem$/ && $2 != "??" && $2 != "?" {printf "PID %s | TTY %s | %dMB\n", $1, $2, $3/1024}'
echo ""
echo "=== Orphan processes (will clean) ==="
ps -eo pid,tty,rss,comm | awk '$4 ~ /^claude$|^claude-mem$/ && ($2 == "??" || $2 == "?") {printf "PID %s | %dMB\n", $1, $3/1024}'
```

### Step 3: Kill orphan processes

Note: `grep .` before `xargs` prevents xargs from running on empty input (macOS xargs lacks `-r`).
Also: `claude-mem` is a plugin-specific process (from claude-mem plugin); it's optional and may not be present.

```bash
# grep . prevents xargs from running on empty input (macOS xargs lacks -r)
ps -eo pid,tty,comm | awk '$3 ~ /^claude$|^claude-mem$/ && ($2 == "??" || $2 == "?") {print $1}' | grep . | xargs kill -TERM 2>/dev/null
sleep 3
ps -eo pid,tty,comm | awk '$3 ~ /^claude$|^claude-mem$/ && ($2 == "??" || $2 == "?") {print $1}' | grep . | xargs kill -9 2>/dev/null
```

### Step 4: Show results

Display before/after comparison of process count and RAM usage.

## allowed-tools

- Bash(ps *)
- Bash(kill *)
- Bash(sleep *)
- Bash(echo *)
- Bash(bash *)
