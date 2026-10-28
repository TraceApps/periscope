// A snippet named like something the component imports or declares hides it:
// a call meant for the helper calls the snippet instead (the Computers page's
// agentBadge snippet did that to the agentBadge helper, 2026-10-28, and broke
// the page). Every component is read for such a clash.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';

function components(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? components(path) : name.endsWith('.svelte') ? [path] : [];
  });
}

/** The names a component's script imports or declares at its top. */
function declared(source) {
  const names = new Set();
  for (const m of source.matchAll(/import\s+(?:(\w+)\s*,?\s*)?(?:\{([^}]*)\})?(?:\*\s+as\s+(\w+))?\s*from/g)) {
    if (m[1]) names.add(m[1]);
    if (m[3]) names.add(m[3]);
    for (const part of (m[2] || '').split(',')) {
      const name = part.trim().split(/\s+as\s+/).pop();
      if (name) names.add(name);
    }
  }
  for (const m of source.matchAll(/^\s*(?:function|const|let)\s+(\w+)/gm)) names.add(m[1]);
  return names;
}

test('no snippet takes the name of an import or a declaration', () => {
  const clashes = [];
  for (const file of components('src')) {
    const source = readFileSync(file, 'utf8');
    const names = declared(source);
    for (const m of source.matchAll(/\{#snippet\s+(\w+)/g)) {
      if (names.has(m[1])) clashes.push(`${file}: ${m[1]}`);
    }
  }
  assert.deepEqual(clashes, []);
});
