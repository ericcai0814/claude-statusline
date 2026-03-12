import { readFileSync } from 'node:fs';
import { Command } from 'commander';
import { installAction } from './core/installer.js';
import { uninstallAction } from './core/uninstaller.js';

const { version } = JSON.parse(
  readFileSync(new URL('../package.json', import.meta.url), 'utf-8'),
) as { version: string };

const program = new Command();

program
  .name('claude-statusline')
  .description('Install a rich statusline for Claude Code')
  .version(version);

program
  .command('install', { isDefault: true })
  .description('Install the statusline script and configure Claude Code')
  .action(installAction);

program
  .command('uninstall')
  .description('Remove the statusline script and restore settings')
  .action(uninstallAction);

program.parse();
