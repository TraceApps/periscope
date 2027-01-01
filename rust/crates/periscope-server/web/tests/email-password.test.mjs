// Account's email: changing it takes the account's password, asked for once
// Save is pressed (card or phone editor), and sent with the address; an
// account with no password sends the address alone, and the server wants a
// fresh sign-in. The app's Account does the same
// (test/manage_screens_test.dart).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const card = readFileSync(new URL('../src/lib/SignInMethods.svelte', import.meta.url), 'utf8');
const save = card.slice(card.indexOf('async function saveEmail(e)'), card.indexOf('// Removing one asks first'));

test('Save asks for the password before anything is sent', () => {
  const ask = save.indexOf("if (info.has_password !== false && !askingPassword) {");
  const send = save.indexOf("await api('PUT', '/me/email'");
  assert.ok(ask > 0 && send > ask);
  assert.match(save.slice(ask, send), /askingPassword = true;\n\s+return;/);
});

test('the password goes with the address, and only when there is one', () => {
  assert.match(save, /api\('PUT', '\/me\/email', askingPassword \? \{ email, password: emailPassword \} : \{ email \}\)/);
  assert.equal(card.match(/'\/me\/email'/g)?.length, 1);
});

test('the dialog says why, in the app\'s words, and Cancel forgets what was typed', () => {
  assert.match(card, /\{#if askingPassword\}\s+<Modal title=\{t\('accountEmailTitle'\)\} onClose=\{endAsking\}>/);
  assert.match(card, /<p class="muted">\{t\('accountEmailPasswordAsk'\)\}<\/p>/);
  assert.match(card, /<PasswordInput id="email-password-field" bind:value=\{emailPassword\} autocomplete="current-password" required \/>/);
  const end = card.slice(card.indexOf('function endAsking()'), card.indexOf('async function saveEmail(e)'));
  assert.match(end, /askingPassword = false;\s+emailPassword = '';\s+passwordError = '';/);
});

test('a wrong password is said in the dialog, and Save waits for one', () => {
  assert.match(save, /if \(askingPassword\) passwordError = err\.message;\s+else error = err\.message;/);
  assert.match(card, /<button class="button primary" form="email-password" disabled=\{busy \|\| !emailPassword\}>\{t\('manageSave'\)\}<\/button>/);
});
