// Session Reports worded as the app's help_report.dart words them
// (design/help-report-cases.json, test/help_report_test.dart).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { hasReport, howEnded, sourceNote, countsLine, clipboardLine, facts, stretch, item, helpersLine, reportText, reportCsv, reportJson, reportFileName } from '../src/lib/help-report.js';
import { isoLocal } from '../src/lib/activity-export.js';

const cases = JSON.parse(readFileSync(new URL('../../../../../design/help-report-cases.json', import.meta.url), 'utf8'));
const r = cases.report;
const iso = (s) => isoLocal(s, cases.offset);
const off = () => cases.offset;

test('how it ended', () => {
  for (const [over, want] of cases.how) assert.equal(howEnded({ ...r, ...over }), want, JSON.stringify(over));
});

test('what the report says when the computer\'s part isn\'t in it', () => {
  for (const [source, note, counts] of cases.sources) {
    assert.equal(sourceNote({ ...r, source }), note, source);
    assert.equal(countsLine({ ...r, source }), counts, source);
  }
});

test('View Report only where the server says there is one to open', () => {
  for (const [e, want] of cases.hasReport) assert.equal(hasReport(e), want, JSON.stringify(e));
});

test('the clipboard is counted, and said only when used', () => {
  for (const [clipboard, want] of cases.clipboard) assert.equal(clipboardLine({ ...r, clipboard }), want);
});

test('the summary, ended and still going', () => {
  assert.deepEqual(facts(r, iso), cases.facts);
  assert.deepEqual(facts({ ...r, ended: null, how: null, person: null, system: {} }, iso), cases.factsLive);
});

test('who was in it, and when', () => {
  assert.deepEqual(r.people.map((p) => stretch(p, iso)), cases.stretch);
  for (const [row, want] of cases.helpers) assert.equal(helpersLine(row), want);
});

test('every moment of the timeline, the server\'s and the computer\'s', () => {
  assert.deepEqual(r.timeline.map((e) => item(e, iso)), cases.items);
});

test('the exports', () => {
  assert.equal(reportText(r, off), cases.text);
  assert.equal(reportCsv(r, off), cases.csv);
  assert.deepEqual(JSON.parse(reportJson(r)), r);
  for (const [format, want] of cases.names) assert.equal(reportFileName(r, '2026-12-16', format), want);
});
