// Account > Synced Connections: deleting says what it means for the apps,
// as the app does after Delete from the Server (backup_settings.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('a delete that worked says so', () => {
  const src = readFileSync(new URL('../src/lib/SyncCard.svelte', import.meta.url), 'utf8');
  const remove = src.slice(src.indexOf('async function remove()'), src.indexOf('</script>'));
  assert.match(remove, /await api\('DELETE', '\/me\/sync'\);[\s\S]*toast\(t\('syncDeleted'\)\)[\s\S]*catch/);
});
