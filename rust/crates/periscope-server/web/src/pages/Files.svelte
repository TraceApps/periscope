<!-- Files: every machine whose files can be opened here, as the app's Files
     page lists them. A computer with the agent opens its files straight
     away (where it lets you in without asking); a saved host opens them over
     SSH, signing in the way its terminal does. A machine with an SSH host and
     a desktop host is listed once, under its SSH host. -->
<script>
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { server } from '../lib/server.svelte.js';
  import Icon from '../lib/Icon.svelte';
  import OsBadge from '../lib/OsBadge.svelte';
  import StatusDot from '../lib/StatusDot.svelte';
  import Empty from '../lib/Empty.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import { systemName } from '../lib/os.js';
  import { KIND_ICONS } from '../lib/kinds.js';

  let { onOpenComputer, onOpenHost } = $props();

  let devices = $state(null);
  let hosts = $state([]);
  let reach = $state({});
  let loadError = $state('');

  async function load() {
    loadError = '';
    try {
      const [d, h] = await Promise.all([api('GET', '/devices'), api('GET', '/hosts').catch(() => ({ hosts: [] }))]);
      devices = d.devices;
      hosts = h.enabled === false ? [] : h.hosts ?? [];
      if (hosts.length) reach = { ...(await api('GET', '/hosts-reachable').catch(() => ({}))) };
    } catch (e) {
      loadError = e.message;
    }
  }
  $effect(() => { load(); });

  // Computers whose agent sends files.
  const computers = $derived((devices ?? []).filter((d) => d.about?.files && !d.temporary)
    .sort((a, b) => Number(b.online) - Number(a.online) || a.name.localeCompare(b.name)));
  // Saved hosts reached over SSH, one per machine: its SSH host first.
  const machines = $derived.by(() => {
    const seen = new Set();
    const order = [...hosts.filter((h) => h.protocol === 'ssh' || h.protocol === 'sftp'),
      ...hosts.filter((h) => h.protocol === 'rdp' || h.protocol === 'vnc')];
    return order.filter((h) => {
      const key = h.address.trim().toLowerCase();
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    // Favorites first, then by name, as the app's list.
    }).sort((a, b) => Number(!!b.options?.favorite) - Number(!!a.options?.favorite) || a.label.localeCompare(b.label));
  });

  // Why a computer's files can't be opened from here, if they can't.
  const why = (d) => (!d.online ? t('statusOffline') : d.access !== 'unattended' ? t('filesAsksFirst') : '');
  // null: checked, but the minute's recheck can't tell without a knock it
  // shouldn't have (reach.rs); undefined: not checked yet.
  const hostStatus = (h) => (reach[h.id] === undefined ? 'unknown' : reach[h.id] === null ? 'untold' : reach[h.id] ? 'online' : h.options?.mac ? 'asleep' : 'offline');
</script>

<div class="head">
  <h1>{t('navFiles')}</h1>
  <p class="muted">{t('filesIntro')}</p>
</div>

{#if loadError}
  <LoadError error={loadError} onRetry={load} />
{:else if !devices}
  <Spinner />
{:else if !computers.length && !machines.length}
  <Empty icon="folder-open" title={t('filesEmptyTitle')}>
    {t('filesEmptyBody')}
  </Empty>
{:else}
  <!-- As the app's Files: the server's computers, then the saved hosts. -->
  {#if computers.length}
    <h2 class="group">{t('filesHomeServer', { server: server.name ?? 'Periscope' })}</h2>
    <ul class="list" aria-label={t('filesHomeServer', { server: server.name ?? 'Periscope' })}>
    {#each computers as d (d.id)}
      {@const blocked = why(d)}
      <li>
        <button type="button" class="row" disabled={!!blocked} onclick={() => onOpenComputer(d.id)}>
          <OsBadge id={d.about?.id} kernel={d.about?.kernel} name={systemName(d.about)} size={36} />
          <span class="text">
            <span class="name">{d.name}</span>
            <span class="sub"><StatusDot status={d.viewer ? 'in-use' : d.online ? 'online' : 'offline'} size={8} announce={false} />
              {blocked || systemName(d.about) || t('sessionInfoComputer')}</span>
          </span>
          {#if !blocked}<Icon name="caret-right" />{/if}
        </button>
      </li>
    {/each}
    </ul>
  {/if}
  {#if machines.length}
    <h2 class="group">{t('filesHomeMachines')}</h2>
    <ul class="list" aria-label={t('filesHomeMachines')}>
    {#each machines as h (h.id)}
      <li>
        <button type="button" class="row" onclick={() => onOpenHost(h)}>
          <!-- Its own kind's icon, and for a desktop host the way its files
               go (over SSH to the same address), as the app's. -->
          <span class="tile"><Icon name={KIND_ICONS[h.protocol] ?? 'terminal-window'} size={18} /></span>
          <span class="text">
            <span class="name">{h.label}</span>
            <span class="sub"><StatusDot status={hostStatus(h)} size={8} announce={false} />{#if h.protocol === 'ssh' || h.protocol === 'sftp'}{h.username ? `${h.username}@` : ''}{h.address}{:else}{t('filesHomeOverSsh', { address: h.address })}{/if}</span>
          </span>
          <Icon name="caret-right" />
        </button>
      </li>
    {/each}
    </ul>
    <!-- How a saved host's files are reached, as the app's footer says. -->
    <p class="foot">{t('filesHomeFooter')}</p>
  {/if}
{/if}

<style>
  .foot { max-width: 760px; margin: 0; font-size: var(--fs-meta); color: var(--text-3); }
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: var(--s5); }
  .group { margin: 0 0 var(--s2); font-size: var(--fs-meta); font-weight: 600; color: var(--text-3); }
  .list { list-style: none; margin: 0 0 28px; padding: 0; max-width: 760px; border-top: 1px solid var(--border); }
  .row { width: 100%; display: flex; align-items: center; gap: 14px; min-height: 64px; padding: 10px var(--s2); border: 0;
    border-bottom: 1px solid var(--border); background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .row:hover:not(:disabled) { background: var(--raised); }
  .row:disabled { cursor: default; }
  .row:disabled .name { color: var(--text-2); }
  .row > :global(svg) { color: var(--text-3); }
  .text { display: flex; flex-direction: column; gap: 2px; min-width: 0; flex-grow: 1; }
  .name { font-weight: 600; font-size: var(--fs-name); }
  .sub { display: flex; align-items: center; gap: 7px; font-size: var(--fs-meta); color: var(--text-2); font-variant-numeric: tabular-nums;
    overflow-wrap: anywhere; }
  .tile { width: 36px; height: 36px; border-radius: 50%; background: var(--raised); display: grid; place-items: center;
    color: var(--text-2); flex: none; }
</style>
