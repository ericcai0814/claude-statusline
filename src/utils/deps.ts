import { execFileSync } from 'node:child_process';

export function checkDependencies(deps: readonly string[]): string[] {
  const missing: string[] = [];

  for (const dep of deps) {
    try {
      execFileSync('which', [dep], { stdio: 'ignore' });
    } catch {
      missing.push(dep);
    }
  }

  return missing;
}
