// node --test: Server > Overview's lines, from /api/health.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { bytes, healthLines, healthWhen } from '../src/lib/health.js';

// Noon on October 10, 2026, here (the app's test uses the same moment).
const noon = new Date(2026, 9, 10, 12);
const now = Math.floor(noon / 1000);

function health(over = {}) {
  return {
    version: '1.0.0', people: 2, computers: 3, online: 2, in_use: 1,
    address: { url: 'https://periscope.example.com', state: 'ok' },
    relay: { on: true, last: now - 3 * 3600, state: 'ok' },
    email: { on: false, state: 'info' },
    alerts: { on: false, watched: 0, state: 'info' },
    backups: { schedule: 'daily', last: now - 86400 - 60, overdue: false, error: null, state: 'ok' },
    agents: { computers: 3, behind: 0, state: 'ok' },
    two_step: { passwords: true, without: [], state: 'ok' },
    passwords: { strong: true, state: 'ok' },
    builds: { missing: ['aarch64'], state: 'info' },
    disk: { free: 40 * 2 ** 30, total: 200 * 2 ** 30, state: 'ok' },
    ...over,
  };
}

const byKey = (lines) => Object.fromEntries(lines.map((l) => [l.key, l]));

test('every check gets a line that says where to fix it', () => {
  const l = byKey(healthLines(health(), noon));
  assert.deepEqual(Object.keys(l).sort(), ['address', 'agents', 'alerts', 'backups', 'builds', 'disk', 'email', 'passwords', 'relay', 'two_step']);
  assert.equal(l.relay.detail, 'On. Last carried a connection 3 h ago.');
  assert.equal(l.backups.detail, 'Daily. Last made yesterday.');
  assert.equal(l.address.detail, 'https://periscope.example.com');
  assert.equal(l.builds.detail, "None for Linux aarch64. Those computers can't be added or updated.");
  assert.equal(l.disk.detail, '40.0 GB free of 200 GB.');
  assert.equal(l.backups.to, '#backups');
  assert.equal(l.agents.to, '/deploy');
  assert.equal(l.two_step.to, '/people');
});

test('what needs you comes first, in words', () => {
  const lines = healthLines(health({
    two_step: { passwords: true, without: ['Sam Rivera', 'Alex Chen'], state: 'attention' },
    agents: { computers: 3, behind: 1, state: 'attention' },
    alerts: { on: false, watched: 2, state: 'attention' },
  }), noon);
  assert.deepEqual(lines.slice(0, 3).map((l) => l.key), ['agents', 'two_step', 'alerts']);
  const l = byKey(lines);
  assert.equal(l.two_step.detail, 'Sam Rivera and Alex Chen sign in without it.');
  assert.equal(l.agents.detail, "1 computer has an out-of-date agent.");
  assert.equal(l.alerts.detail, '2 computers are watched, but alerts go nowhere.');
});

test('agents that can\'t be checked are said so, not called up to date', () => {
  const l = byKey(healthLines(health({ agents: { computers: 3, behind: 0, unchecked: 2, state: 'info' } }), noon));
  assert.equal(l.agents.detail, "2 computers' agents can't be checked: no download for their system here, or they haven't said which build they run.");
});

test("times read as the app's: by the calendar, then the date", () => {
  const at = (d) => Math.floor(d / 1000);
  assert.equal(healthWhen(now - 30, noon), 'just now');
  assert.equal(healthWhen(now - 50, noon), '1 min ago');
  assert.equal(healthWhen(now - 3 * 3600, noon), '3 h ago');
  // 25 hours before half past midnight is two calendar days back.
  const early = new Date(2026, 9, 10, 0, 30);
  assert.equal(healthWhen(at(early) - 25 * 3600, early), '2 days ago');
  assert.equal(healthWhen(at(new Date(2026, 9, 9, 8)), noon), 'yesterday');
  assert.equal(healthWhen(at(new Date(2026, 8, 28, 12)), noon), 'Sep 28');
  assert.equal(healthWhen(at(new Date(2025, 8, 28, 12)), noon), 'Sep 28, 2025');
});

test('backups say why they need you', () => {
  const b = (over) => byKey(healthLines(health({ backups: { schedule: 'weekly', last: null, overdue: false, error: null, state: 'ok', ...over } }), noon)).backups.detail;
  assert.equal(b({}), 'Weekly. None made yet.');
  assert.equal(b({ schedule: 'off' }), "No schedule. Nothing's backed up unless you make one.");
  assert.equal(b({ overdue: true }), "Weekly, but the last one due wasn't made.");
  assert.equal(b({ error: 'disk full' }), 'The last backup failed: disk full');
});

test('a server that can say nothing about its disk leaves the line out', () => {
  assert.ok(!healthLines(health({ disk: null })).some((l) => l.key === 'disk'));
});

test('sizes as the app writes them', () => {
  assert.equal(bytes(512), '512 B');
  assert.equal(bytes(1536), '1.5 KB');
  assert.equal(bytes(150 * 2 ** 20), '150 MB');
});
