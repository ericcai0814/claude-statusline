import { existsSync, renameSync, unlinkSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import chalk from 'chalk';
import { readSettings, writeSettings } from '../utils/settings.js';

export async function uninstallAction(): Promise<void> {
  const claudeDir = join(homedir(), '.claude');
  const targetPath = join(claudeDir, 'statusline.sh');
  const backupPath = targetPath + '.bak';

  // 1. Restore or remove statusline.sh
  if (existsSync(backupPath)) {
    renameSync(backupPath, targetPath);
    console.log(chalk.gray('Restored statusline.sh from backup.'));
  } else if (existsSync(targetPath)) {
    unlinkSync(targetPath);
    console.log(chalk.gray('Removed ~/.claude/statusline.sh'));
  }

  // 2. Remove statusLine key from settings.json
  const settings = readSettings();
  if ('statusLine' in settings) {
    const { statusLine: _, ...rest } = settings;
    writeSettings(rest);
    console.log(chalk.green('✓ Removed statusLine from ~/.claude/settings.json'));
  }

  console.log(chalk.green('✓ Uninstall complete.'));
  console.log(chalk.gray('Restart Claude Code to apply changes.'));
}
