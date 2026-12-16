// Run Command's words: the web console's run-command.js against the cases
// the app's test reads too (design/run-command-cases.json,
// test/run_command_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as r from '../src/lib/run-command.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/run-command-cases.json', import.meta.url), 'utf8'));

test('each state: its label, tone and why', () => {
  for (const [state, exit, label, tone, why] of cases.states) {
    assert.deepEqual(r.runStateLabel(state, exit), label, state);
    assert.equal(r.runTone(state), tone, state);
    assert.equal(r.runWhy(state), why, state);
  }
});

test('whether it ran, so it may have printed something', () => {
  for (const [state, ran] of cases.ran) assert.equal(r.runRan(state), ran, state);
});

test('the summary, in its order', () => {
  for (const [states, want] of cases.summary) assert.deepEqual(r.runSummary(states), want, JSON.stringify(states));
  assert.equal(r.runGoing(['done', 'running']), true);
  assert.equal(r.runGoing(['done']), false);
});

test('a run is named by its first line', () => {
  for (const [command, want] of cases.first_line) assert.equal(r.runFirstLine(command), want, JSON.stringify(command));
});

test('the time limits', () => {
  assert.deepEqual(r.RUN_TIMEOUTS, cases.timeouts.map(([s]) => s));
  assert.equal(r.RUN_TIMEOUT_DEFAULT, 60);
  for (const [s, want] of cases.timeouts) assert.deepEqual(r.runTimeoutLabel(s), want, String(s));
});

test('offered, and asked first for more than one', () => {
  for (const [commands, want] of cases.may) assert.equal(r.runMay(commands), want, String(commands));
  for (const [n, want] of cases.confirm) assert.equal(r.runConfirm(n), want, String(n));
});
