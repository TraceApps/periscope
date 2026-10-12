// node --test: the web console's time words.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { span, clock, dayHeading, ago, until } from '../src/lib/time.js';

process.env.TZ = 'UTC';

test('a run within one minute shows one time', () => {
  const at = Date.UTC(2026, 9, 9, 20, 22, 5) / 1000;
  assert.equal(span(at, at + 40), clock(at));
  assert.ok(!span(at, at + 40).includes(' to '));
});

test('a longer run shows where it started and ended', () => {
  const at = Date.UTC(2026, 9, 9, 20, 14) / 1000;
  assert.equal(span(at, at + 8 * 60), `${clock(at)} to ${clock(at + 8 * 60)}`);
});

test("a log's day headings: Today, Yesterday, then the date", () => {
  const words = { today: 'Today', yesterday: 'Yesterday' };
  const now = Date.UTC(2026, 9, 10, 12, 0);
  assert.equal(dayHeading(Date.UTC(2026, 9, 10, 0, 5) / 1000, words, now), 'Today');
  assert.equal(dayHeading(Date.UTC(2026, 9, 9, 23, 59) / 1000, words, now), 'Yesterday');
  assert.match(dayHeading(Date.UTC(2026, 9, 7, 9, 0) / 1000, words, now), /Wednesday, October 7/);
});

// The same rules as the app's timeAgo and untilText (test/format_test.dart).
test('how long ago, as the app says it', () => {
  const now = Date.UTC(2026, 9, 10, 12, 0);
  const s = now / 1000;
  assert.equal(ago(s - 30, false, now), 'Just now');
  assert.equal(ago(s - 50, false, now), '1 min ago');
  assert.equal(ago(s - 51 * 60, false, now), '51 min ago');
  assert.equal(ago(s - 3 * 3600, false, now), '3 h ago');
  assert.equal(ago(Date.UTC(2026, 9, 9, 6, 0) / 1000, false, now), 'Yesterday');
  assert.equal(ago(Date.UTC(2026, 9, 6, 6, 0) / 1000, false, now), '4 days ago');
  assert.match(ago(Date.UTC(2026, 8, 20, 6, 0) / 1000, false, now), /Sep 20/);
  assert.equal(ago(s - 600, true, now), 'Now');
});

test('until when, as the app says it', () => {
  const now = Date.UTC(2026, 9, 10, 12, 0);
  assert.match(until(Date.UTC(2026, 9, 10, 19, 44) / 1000, now), /^until 7:44\sPM$/);
  assert.match(until(Date.UTC(2026, 9, 11, 19, 44) / 1000, now), /^until tomorrow at 7:44\sPM$/);
  assert.match(until(Date.UTC(2026, 9, 13, 19, 44) / 1000, now), /^until Tuesday at 7:44\sPM$/);
  assert.match(until(Date.UTC(2026, 9, 20, 19, 44) / 1000, now), /^until Oct 20 at 7:44\sPM$/);
});
