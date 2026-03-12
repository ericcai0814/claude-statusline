import { copyFileSync, existsSync, renameSync, mkdirSync, chmodSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import chalk from 'chalk';
import { checkDependencies } from '../utils/deps.js';
import { readSettings, writeSettings } from '../utils/settings.js';

const REQUIRED_DEPS = ['jq', 'curl', 'git'] as const;

export async function installAction(): Promise<void> {
  // 1. Check dependencies
  const missing = checkDependencies(REQUIRED_DEPS);
  if (missing.length > 0) {
    console.error(chalk.red(`Missing dependencies: ${missing.join(', ')}`));
    console.error(chalk.gray('Install them before running this tool.'));
    process.exitCode = 1;
    return;
  }

  const claudeDir = join(homedir(), '.claude');
  const targetPath = join(claudeDir, 'statusline.sh');

  // 2. Ensure ~/.claude exists
  mkdirSync(claudeDir, { recursive: true });

  // 3. Backup existing statusline.sh
  if (existsSync(targetPath)) {
    const backupPath = targetPath + '.bak';
    renameSync(targetPath, backupPath);
    console.log(chalk.gray(`Backed up existing statusline.sh → statusline.sh.bak`));
  }

  // 4. Copy script from package
  // After tsdown bundles to dist/index.mjs, import.meta.url points there
  const srcScript = fileURLToPath(
    new URL('../scripts/statusline.sh', import.meta.url),
  );
  copyFileSync(srcScript, targetPath);
  chmodSync(targetPath, 0o755);

  // 5. Update settings.json
  const settings = readSettings();
  const updatedSettings = {
    ...settings,
    statusLine: {
      type: 'command',
      command: 'bash "$HOME/.claude/statusline.sh"',
    },
  };
  writeSettings(updatedSettings);

  console.log(chalk.green('✓ Installed statusline.sh → ~/.claude/statusline.sh'));
  console.log(chalk.green('✓ Updated ~/.claude/settings.json'));
  console.log(chalk.gray('Restart Claude Code to see the statusline.'));
}
