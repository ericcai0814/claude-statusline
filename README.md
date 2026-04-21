# @ericcai/claude-statusline

A rich statusline for Claude Code — context gauge, cost tracking, rate limits, and more.

![Preview](docs/preview.png)

## Features

- Context window gauge with color-coded percentage
- Session cost and duration tracking
- Lines added/removed counter
- Rate limit usage bars (current / weekly / extra)
- Effort level indicator
- Workspace path display

## 顯示的即時資訊

statusline 會即時顯示下列資訊，分為兩個區塊：**主狀態列**（來自 Claude Code stdin JSON）與 **用量面板**（來自 OAuth API，60 秒快取）。

### 主狀態列（第 1 行）

| 欄位 | 範例 | 說明 |
|------|------|------|
| 模型名稱 | `Opus 4.7 (1M context)` | 目前使用的 Claude 模型（cyan） |
| Workspace | `obsidian-data` | 目前工作目錄；若為 project 子資料夾則顯示 `project/sub/path`（yellow） |
| 超過 200K 警告 | `[>200K]` | 僅在 `exceeds_200k_tokens=true` 時顯示（red） |
| Context gauge | `██████████` | 10 格長條，顯示剩餘 context 比例（>50% 綠、20–50% 黃、≤20% 紅） |
| 剩餘百分比 | `86%` | context window 剩餘百分比 |
| 成本 | `$0.00` | 本 session 的累計成本（magenta） |
| 持續時間 | `5m 23s` | session 總時長，自動切換 `Xs` / `Xm Ys` |
| 行數變動 | `+42 -7` | 本 session 新增／刪除行數（僅在非零時顯示） |
| Output style | `explanatory` | 非 `default` 時才顯示（dim gray） |
| Effort level | `● high` | 讀取 `~/.claude/settings.json` 的 `effortLevel`；`high` 紫、`medium`/`low` 灰 |

### 用量面板（第 2 行起）

透過 `https://api.anthropic.com/api/oauth/usage` 取得，快取於 `/tmp/claude/statusline-usage-cache.json`（60 秒 TTL）。

| 欄位 | 範例 | 說明 |
|------|------|------|
| `current` | `●●●●○○○○○○ 45% ⟳ 4:59pm` | 5 小時額度使用率 + 重置時間 |
| `weekly` | `●●●●○○○○○○ 40% ⟳ apr 24, 7:59am` | 7 天額度使用率 + 重置日期時間 |
| `extra` | `○○○○○○○○○○ $0.00/$20.00` | 額外付費額度的已用金額／月上限（僅在 `extra_usage.is_enabled=true` 時顯示） |
| `resets` | `resets may 1` | `extra` 額度的下個月重置日（隨 `extra` 同時顯示） |

長條顏色依使用率遞增：**綠 (<50%) → 橘 (50–69%) → 黃 (70–89%) → 紅 (≥90%)**。

若 OAuth token 無法取得或 API 呼叫失敗，用量面板會靜默省略，不影響主狀態列顯示。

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
