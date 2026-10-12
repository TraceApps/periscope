<!-- Settings > About > Open Source Licenses: what everything this server
     ships is licensed under (its crates, the agent's, this page's packages,
     icons and fonts), as the app's Licenses page lists its own. Loaded when
     opened, searchable by name. -->
<script>
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import LoadError from './LoadError.svelte';
  import Modal from './Modal.svelte';
  import Spinner from './Spinner.svelte';

  let { onClose } = $props();

  let entries = $state(null);
  let error = $state('');
  let query = $state('');

  async function load() {
    error = '';
    try {
      entries = (await api('GET', '/licenses')).entries;
    } catch (e) {
      error = e.message;
    }
  }
  load();

  // Each entry's names without their versions ("axum 0.8.4" is axum; the
  // fonts and Simple Icons have none), as the app shows them.
  const unversioned = (p) => p.replace(/ \d[\w.+-]*$/, '');
  const named = $derived(
    (entries ?? []).map((e) => ({ ...e, names: [...new Set(e.packages.map(unversioned))] })),
  );
  const shown = $derived.by(() => {
    const q = query.trim().toLowerCase();
    return q ? named.filter((e) => e.names.some((n) => n.toLowerCase().includes(q))) : named;
  });
  const count = $derived(named.reduce((n, e) => n + e.names.length, 0));
</script>

<Modal title={t('settingsLicenses')} wide {onClose}>
  {#snippet children()}
    {#if error}
      <LoadError {error} onRetry={load} />
    {:else if !entries}
      <Spinner />
    {:else}
      <p class="muted">{t('settingsLicensesIntro', { count })}</p>
      <label class="search">
        <Icon name="magnifying-glass" size={18} />
        <input type="search" bind:value={query} placeholder={t('settingsLicensesSearch')} aria-label={t('settingsLicensesSearch')} autocomplete="off">
      </label>
      {#if shown.length === 0}
        <p class="muted">{t('settingsLicensesNone', { query: query.trim() })}</p>
      {:else}
        <ul>
          {#each shown as e (e.text)}
            <li>
              <details>
                <summary>
                  <span class="names">{e.names.join(', ')}</span>
                  {#if e.license}<span class="license">{e.license}</span>{/if}
                </summary>
                <pre>{e.text}</pre>
              </details>
            </li>
          {/each}
        </ul>
      {/if}
    {/if}
  {/snippet}
</Modal>

<style>
  .search { display: flex; align-items: center; gap: var(--s2); height: 40px; padding: 0 var(--s3); border: 1px solid var(--border-strong); border-radius: var(--r-md);
    background: var(--surface); color: var(--text-3); }
  .search:focus-within { border-color: var(--accent); }
  .search input { flex: 1; min-width: 0; height: 100%; border: 0; outline: 0; background: transparent; color: var(--text); font: inherit; font-size: var(--fs-body); }
  ul { display: flex; flex-direction: column; margin: 0 0 var(--s5); padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  li + li { border-top: 1px solid var(--border); }
  summary { display: flex; align-items: center; gap: var(--s3); padding: 10px 14px; cursor: pointer; font-size: var(--fs-body); }
  summary:hover { background: var(--high); }
  summary:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .names { flex: 1; min-width: 0; text-align: left; overflow-wrap: anywhere; }
  .license { flex: none; max-width: 40%; color: var(--text-3); font-size: var(--fs-meta); text-align: right; overflow-wrap: anywhere; }
  pre { margin: 0; padding: var(--s3) 14px var(--s4); max-height: 320px; overflow: auto; border-top: 1px solid var(--border); background: var(--surface);
    font-family: var(--mono); font-size: var(--fs-caption); line-height: 1.5; white-space: pre-wrap; overflow-wrap: anywhere; color: var(--text-2); }
</style>
