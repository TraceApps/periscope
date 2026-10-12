// node --test: a system's name says its version once.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { osLogo, systemName } from '../src/lib/os.js';

test('a name that already has its version keeps it once', () => {
  assert.equal(systemName({ name: 'Ubuntu 24.04.3 LTS', version: '24.04' }), 'Ubuntu 24.04.3 LTS');
});

test('a name without its version gets it', () => {
  assert.equal(systemName({ name: 'Debian GNU/Linux', version: '12' }), 'Debian GNU/Linux 12');
  assert.equal(systemName({ name: 'Arch Linux' }), 'Arch Linux');
  assert.equal(systemName(undefined), '');
});

// The same drawn glyphs as the app's badge (test/os_badge_test.dart).
test('a phone, Windows and a router are drawn, as the app draws them', () => {
  assert.deepEqual(osLogo('android'), { glyph: 'android', color: '#3ddc84' });
  assert.deepEqual(osLogo('windows'), { glyph: 'window', color: '#0078d4' });
  assert.deepEqual(osLogo('ddwrt'), { glyph: 'router', color: '#1a1a1a' });
});
