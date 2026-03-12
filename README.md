# cleanup-claude-sessions

A shell script + [Claude Code custom skill](https://docs.anthropic.com/en/docs/claude-code/skills) that kills orphaned Claude Code processes to free RAM.

## The problem

Claude Code spawns subagent processes (`Agent` tool calls, MCP servers, etc.) that sometimes outlive their parent session. These orphaned processes sit in the background, each holding 30-50 MB of RAM. After a full day of work, you can easily find 50-80 ghost processes eating 2+ GB of memory.

## How it works

1. Lists all `claude` and `claude-mem` processes (`claude-mem` is a plugin-specific process; it may not be present on your system)
2. Checks each process's TTY to tell active sessions from orphans:
   - **Has TTY** (e.g. `ttys001`) → active terminal session → **keep**
   - **No TTY** (`??` on macOS, `?` on Linux) → no terminal attached, orphaned → **kill**
3. Finds child processes (node workers, etc.) of orphans via `ps -eo pid,ppid`
4. Sends `SIGTERM`, waits 3 seconds, then `SIGKILL` for stragglers
5. Reports how much RAM was freed

### Why `ps` instead of `pgrep`?

`pgrep` wasn't added to Claude Code's bash auto-approval allowlist until v2.1.72. Using `ps -eo pid,ppid` with `awk` gives the same result and works on any version.

## Install

```bash
# Clone
git clone https://github.com/Westiger031/cleanup-claude-sessions.git
cd cleanup-claude-sessions

# Copy the script somewhere in your PATH (create ~/scripts/ if needed)
mkdir -p ~/scripts
cp cleanup-claude-sessions.sh ~/scripts/
chmod +x ~/scripts/cleanup-claude-sessions.sh
```

### As a Claude Code skill (optional)

Copy `SKILL.md` into your Claude Code skills directory so you can trigger cleanup by chatting with Claude:

```bash
mkdir -p ~/.claude/skills/cleanup-claude-sessions
cp SKILL.md ~/.claude/skills/cleanup-claude-sessions/SKILL.md
```

Then say "cleanup sessions", "free RAM", or "kill old sessions" to trigger it.

## Usage

```bash
# Show help
./cleanup-claude-sessions.sh --help

# Preview — see what would be killed, without killing anything
./cleanup-claude-sessions.sh --dry-run

# Execute cleanup
./cleanup-claude-sessions.sh
```

### Example output

```
=========================================
 Claude Code Session Cleanup
=========================================

Before: 84 processes, using 2109 MB RAM

Found 76 orphaned processes to clean up
Preserving active sessions: 48320 (ttys002)

Sending SIGTERM...

=========================================
 Cleanup complete!
 Before: 84 processes, 1922 MB
 After:  8 processes, 419 MB
 Freed:  1503 MB RAM
=========================================
```

## How it identifies orphans

| TTY value | Meaning | Action |
|-----------|---------|--------|
| `ttys000`, `ttys001`, ... | Attached to a terminal | **Keep** |
| `??` (macOS) or `?` (Linux) | No terminal attached | **Kill** |

Claude Code runs in a terminal. If a process has no TTY, its parent session was closed but the process wasn't cleaned up.

## Compatibility

- macOS (tested)
- Linux (tested — handles `?` vs `??` TTY difference)
- Requires: `bash`, `ps`, `awk`, `kill`

## License

MIT
