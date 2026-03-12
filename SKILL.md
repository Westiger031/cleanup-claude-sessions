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
ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | wc -l | xargs -I{} echo "Processes: {}"
ps aux | grep -E "[c]laude" | grep -v "cleanup-claude" | awk '{sum += $6} END {printf "RAM: %.0f MB\n", sum/1024}'
```

### Step 2: Identify active vs orphan processes

**Rule: Only kill orphans (TTY = `??`). Never kill active terminal sessions.**

```bash
echo "=== Active sessions (keep) ==="
ps -eo pid,tty,rss,comm | grep claude | grep -v grep | grep -v "??" | awk '{printf "PID %s | TTY %s | %dMB\n", $1, $2, $3/1024}'
echo ""
echo "=== Orphan processes (will clean) ==="
ps -eo pid,tty,rss,comm | grep claude | grep -v grep | grep "??" | awk '{printf "PID %s | %dMB\n", $1, $3/1024}'
```

### Step 3: Kill orphan processes

```bash
ps -eo pid,tty,comm | grep claude | grep -v grep | grep "??" | awk '{print $1}' | xargs kill -TERM 2>/dev/null
sleep 3
ps -eo pid,tty,comm | grep claude | grep -v grep | grep "??" | awk '{print $1}' | xargs kill -9 2>/dev/null
```

### Step 4: Show results

Display before/after comparison of process count and RAM usage.

## allowed-tools

- Bash(ps *)
- Bash(kill *)
- Bash(sleep *)
- Bash(echo *)
- Bash(bash *)
