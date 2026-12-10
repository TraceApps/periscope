<!-- How strong a password is, as it's typed: a bar, a word, and what would
     make it better. [strong] is whether the server asks for Strong; then a
     weaker one says so, and [ok] tells the form it can't go yet. -->
<script>
  import { estimate, STRONG } from './password-strength.js';
  import { t } from './i18n.js';

  // The app's words for each score (its meter says the same).
  const LABELS = [t('strengthVeryWeak'), t('strengthWeak'), t('strengthFair'), t('strengthStrong'), t('strengthVeryStrong')];

  let { password, mine = [], strong = false, ok = $bindable(true) } = $props();
  let result = $state(null);

  $effect(() => {
    const pw = password;
    const inputs = [...mine];
    if (!pw) {
      result = null;
      return;
    }
    // A moment after typing stops, and only the latest answer counts.
    const wait = setTimeout(async () => {
      const r = await estimate(pw, inputs);
      if (pw === password) result = r;
    }, 120);
    return () => clearTimeout(wait);
  });

  const score = $derived(result?.score ?? 0);
  // Weak and very weak in danger, fair in brass (needs a look), good and strong in green.
  const colors = ['var(--danger)', 'var(--danger)', 'var(--accent)', 'var(--online)', 'var(--online)'];
  $effect(() => {
    ok = !strong || !password || (result !== null && score >= STRONG);
  });
</script>

{#if password}
  <div class="meter" aria-live="polite">
    <div class="bars" aria-hidden="true">
      {#each [1, 2, 3, 4] as i (i)}
        <span style="background: {result && score >= i ? colors[score] : 'var(--border-strong)'}"></span>
      {/each}
    </div>
    <div class="line">
      {#if result}
        <span class="label" style="color: {colors[score]}">{LABELS[score]}</span>
        {#if strong && score < STRONG}<span class="need">{t('strengthRequired')}</span>{/if}
      {:else}
        <span class="label muted">{t('strengthChecking')}</span>
      {/if}
    </div>
    {#if result && (result.warning || result.suggestions.length) && score < 4}
      <ul class="tips">
        {#if result.warning}<li>{result.warning}</li>{/if}
        {#each result.suggestions as s (s)}<li>{s}</li>{/each}
      </ul>
    {/if}
  </div>
{/if}

<style>
  .meter { display: flex; flex-direction: column; gap: 6px; }
  .bars { display: grid; grid-template-columns: repeat(4, 1fr); gap: var(--s1); }
  .bars span { height: 5px; border-radius: 3px; transition: background var(--quick) var(--ease); }
  .line { display: flex; align-items: baseline; gap: var(--s2); flex-wrap: wrap; font-size: var(--fs-meta); }
  .label { font-weight: 600; }
  .need { color: var(--danger); }
  .tips { margin: 0; padding-left: 18px; font-size: var(--fs-meta); color: var(--text-2); display: flex; flex-direction: column; gap: 2px; }
  @media (prefers-reduced-motion: reduce) { .bars span { transition: none; } }
</style>
