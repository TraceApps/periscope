import { test } from 'node:test';
import assert from 'node:assert/strict';
import { setupCodeFrom, sixDigits } from '../src/lib/codes.js';

test('a setup link carries its code after #', () => {
  assert.equal(setupCodeFrom('#K7Q2M-X9PDA-3RT8C'), 'K7Q2M-X9PDA-3RT8C');
  assert.equal(setupCodeFrom('#k7q2m-x9pda-3rt8c'), 'K7Q2M-X9PDA-3RT8C');
  for (const not of ['', '#', '#K7Q2M', '#K7Q2M-X9PD', '#K7Q2M-X9PDA-3RT8C&x=1', '#section', undefined]) {
    assert.equal(setupCodeFrom(not), '', String(not));
  }
});

test('the two-step code counts once all six digits are in', () => {
  assert.equal(sixDigits('123456'), '123456');
  assert.equal(sixDigits('123 456'), '123456');
  assert.equal(sixDigits(' 12 34 56 '), '123456');
  for (const not of ['12345', '1234567', '12345a', 'ABCDE-FGHIJ', '', null]) {
    assert.equal(sixDigits(not), '', String(not));
  }
});
