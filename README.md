# @ericcai/claude-statusline

A rich statusline for Claude Code — context gauge, cost tracking, rate limits, and more.

## Features

- Context window gauge with color-coded percentage
- Session cost and duration tracking
- Lines added/removed counter
- Rate limit usage bars (current / weekly / extra)
- Effort level indicator
- Workspace path display

## Prerequisites

- [jq](https://jqlang.github.io/jq/) — JSON processor
- [curl](https://curl.se/) — HTTP client
- [git](https://git-scm.com/) — version control

## Install

```bash
npx @ericcai/claude-statusline
```

Or install globally:

```bash
npm i -g @ericcai/claude-statusline
claude-statusline
```

Restart Claude Code after installation.

## Uninstall

```bash
npx @ericcai/claude-statusline uninstall
```

## What it does

1. Copies `statusline.sh` to `~/.claude/statusline.sh`
2. Sets `statusLine` in `~/.claude/settings.json` to run the script
3. Backs up any existing `statusline.sh` before overwriting

## License

MIT
