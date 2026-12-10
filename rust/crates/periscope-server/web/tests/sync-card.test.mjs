// Account > Synced Connections: deleting says what it means for the apps,
// as the app does after Delete from the Server (backup_settings.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('a delete that worked says so', () => {
  const src = readFileSync(new URL('../src/lib/SyncCard.svelte', import.meta.url), 'utf8');
  const remove = src.slice(src.indexOf('async function remove('), src.indexOf('</script>'));
  assert.match(remove, /await api\('DELETE', '\/me\/sync'\);[\s\S]*toast\(t\('syncDeleted'\)\)[\s\S]*catch/);
});

test('deleting asks in a dialog first, as the app does, not inline', () => {
  const src = readFileSync(new URL('../src/lib/SyncCard.svelte', import.meta.url), 'utf8');
  assert.match(src, /<Modal title=\{t\('syncDelete'\)\}[\s\S]*t\('syncDeleteSure'\)[\s\S]*button danger[\s\S]*remove\(close\)/);
  assert.doesNotMatch(src, /class="warn"/);
});
