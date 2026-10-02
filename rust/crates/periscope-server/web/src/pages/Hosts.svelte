<!-- Saved hosts: machines to open a terminal to from the browser. The server
     makes the SSH connection; the password or key is typed each time and never
     kept. -->
<script>
  import { api } from '../lib/api.js';
  import Modal from '../lib/Modal.svelte';

  let { user, onOpen } = $props();
  let hosts = $state(null);
  let enabled = $state(true);
  let error = $state('');
  let editing = $state(null);
  let busy = $state(false);

  async function load() {
    try {
      const r = await api('GET', '/hosts');
      hosts = r.hosts;
      enabled = r.enabled;
      error = '';
    } catch (e) {
      error = e.message;
    }
  }
  $effect(() => { load(); });

  const blank = () => ({ id: null, label: '', address: '', port: 22, username: '' });

  async function save(close) {
    busy = true;
    error = '';
    try {
      const body = { label: editing.label, address: editing.address, port: Number(editing.port) || 22, username: editing.username };
      if (editing.id) await api('PUT', `/hosts/${editing.id}`, body);
      else await api('POST', '/hosts', body);
      close();
      await load();
    } catch (e) {
      error = e.message;
    }
    busy = false;
  }

  async function remove(h) {
    try {
      await api('DELETE', `/hosts/${h.id}`);
      await load();
    } catch (e) {
      error = e.message;
    }
  }
</script>

<header class="head">
  <div>
    <h1>Hosts</h1>
    <p class="muted">Open a terminal to a machine from here. Passwords and keys are typed each time and never kept.</p>
  </div>
  {#if enabled}<button class="button primary" type="button" onclick={() => (editing = blank())}>Add Host</button>{/if}
</header>

{#if error}<p class="error" role="alert">{error}</p>{/if}
{#if !enabled}
  <p class="notice">The web terminal is off.{user.role === 'admin' ? ' Turn it on in Settings, under Security.' : ' An admin can turn it on.'}</p>
{:else if hosts && !hosts.length}
  <p class="muted">No hosts yet. Add the machines you sign in to over SSH.</p>
{:else if hosts}
  <ul class="list">
    {#each hosts as h (h.id)}
      <li>
        <span class="stack">
          <b>{h.label}</b>
          <span class="muted small">{h.username ? `${h.username}@` : ''}{h.address}{h.port !== 22 ? `:${h.port}` : ''}</span>
        </span>
        <span class="acts">
          <button class="button primary small" type="button" onclick={() => onOpen(h.id)}>Open Terminal</button>
          <button class="button small" type="button" onclick={() => (editing = { ...h })}>Edit</button>
          <button class="button small" type="button" onclick={() => remove(h)}>Remove</button>
        </span>
      </li>
    {/each}
  </ul>
{/if}

{#if editing}
  <Modal title={editing.id ? 'Edit Host' : 'Add Host'} onClose={() => (editing = null)}>
    {#snippet children(close)}
      <form class="form" onsubmit={(e) => { e.preventDefault(); save(close); }}>
        <div class="field"><label for="h-label">Name</label><input id="h-label" bind:value={editing.label} maxlength="60" required></div>
        <div class="field"><label for="h-address">Address</label><input id="h-address" bind:value={editing.address} placeholder="server.example.com or 192.168.1.20" autocapitalize="off" required></div>
        <div class="two">
          <div class="field"><label for="h-port">Port</label><input id="h-port" type="number" min="1" max="65535" bind:value={editing.port}></div>
          <div class="field"><label for="h-user">User (Optional)</label><input id="h-user" bind:value={editing.username} autocapitalize="off" maxlength="64"></div>
        </div>
        <div class="end">
          <button class="button" type="button" onclick={close}>Cancel</button>
          <button class="button primary" disabled={busy}>Save</button>
        </div>
      </form>
    {/snippet}
  </Modal>
{/if}

<style>
  .head { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; flex-wrap: wrap; margin-bottom: 20px; }
  h1 { margin: 0 0 4px; }
  .head p { margin: 0; }
  .notice { padding: 14px 16px; border: 1px solid var(--border); border-radius: var(--radius); background: var(--surface); }
  .list { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: 14px; background: var(--surface); }
  .list li { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 18px; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .list li:last-child { border-bottom: 0; }
  .stack { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .acts { display: flex; gap: 8px; flex-wrap: wrap; }
  .form { display: flex; flex-direction: column; gap: 14px; }
  .field { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .field input { height: 44px; padding: 0 12px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 15px; font-weight: 400; }
  .two { display: grid; grid-template-columns: 110px 1fr; gap: 12px; }
  .end { display: flex; justify-content: flex-end; gap: 8px; }
  .small { font-size: 13px; }
  .button.small { height: 34px; padding: 0 14px; font-size: 14px; white-space: nowrap; }
</style>
