<!-- A host's own sign-in questions (keyboard-interactive: a verification
     code, say), as the app's sign-in dialog: each prompt with its answer,
     shown as typed when the host says so or when it asks for a code. -->
<script>
  import PasswordInput from './PasswordInput.svelte';
  import { t } from './i18n.js';

  // Whether a prompt asks for a one-time code rather than a password (the
  // app's isCodePrompt): shown as typed, with the browser's code autofill.
  const isCodePrompt = (p) => /code|otp|token|verification|one-time|2fa|passcode|pin\b/i.test(p);

  // prompts: { name, instructions, prompts: [{ prompt, echo }] }.
  let { prompts, answers = $bindable([]), title = t('sshSignIn'), idPrefix = 'q', onAnswer, onCancel } = $props();

  $effect(() => { queueMicrotask(() => document.getElementById(`${idPrefix}-0`)?.focus()); });
</script>

<form class="card" onsubmit={(e) => { e.preventDefault(); onAnswer(); }}>
  <b>{prompts.name?.trim() || title}</b>
  {#if prompts.instructions?.trim()}<p class="muted instructions">{prompts.instructions.trim()}</p>{/if}
  {#each prompts.prompts as p, i (i)}
    {@const code = isCodePrompt(p.prompt)}
    {@const label = p.prompt.trim().replace(/:\s*$/, '') || t('sshPromptAnswer')}
    <div class="field">
      <label for={`${idPrefix}-${i}`}>{label}</label>
      {#if p.echo || code}
        <input id={`${idPrefix}-${i}`} bind:value={answers[i]} autocapitalize="off" spellcheck="false"
          autocomplete={code ? 'one-time-code' : 'off'} inputmode={code ? 'numeric' : undefined}>
      {:else}
        <PasswordInput id={`${idPrefix}-${i}`} bind:value={answers[i]} autocomplete="current-password" />
      {/if}
    </div>
  {/each}
  <div class="row"><button class="button text" type="button" onclick={onCancel}>{t('commonCancel')}</button><button class="button primary">{t('sshSignIn')}</button></div>
</form>

<style>
  .card { display: flex; flex-direction: column; gap: 14px; max-width: 520px; padding: var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: var(--fs-meta); font-weight: 600; }
  .row { display: flex; gap: var(--s2); flex-wrap: wrap; }
  .instructions { margin: 0; font-size: var(--fs-body); white-space: pre-line; }
</style>
