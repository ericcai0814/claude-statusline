import { execFileSync } from 'node:child_process';

const locateCmd = process.platform === 'win32' ? 'where' : 'which';

export function checkDependencies(deps: readonly string[]): string[] {
  const missing: string[] = [];

  for (const dep of deps) {
    try {
      execFileSync(locateCmd, [dep], { stdio: 'ignore' });
    } catch {
      missing.push(dep);
    }
  }

  return missing;
}
