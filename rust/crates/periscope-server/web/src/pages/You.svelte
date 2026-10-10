<!-- You, the phone's fourth tab: your account and this browser's settings,
     and for admins the server's places, as the app's You tab has them. -->
<script>
  import Icon from '../lib/Icon.svelte';
  import { server } from '../lib/server.svelte.js';

  let { user, admin = [], onGo, onShortcuts, onSignOut } = $props();
</script>

<div class="head">
  <div class="avatar" aria-hidden="true">{user.name.slice(0, 1).toUpperCase()}</div>
  <div>
    <h1>{user.name}</h1>
    <p class="muted">{user.role === 'admin' ? 'Admin' : 'Member'}{server.name ? ` on ${server.name}` : ''}</p>
  </div>
</div>

<ul class="list">
  <li><a href="/account" onclick={(e) => { e.preventDefault(); onGo('/account'); }}><Icon name="user" /><span>Account</span><Icon name="chevron-right" /></a></li>
  <li><a href="/settings" onclick={(e) => { e.preventDefault(); onGo('/settings'); }}><Icon name="settings" /><span>Settings</span><Icon name="chevron-right" /></a></li>
</ul>

{#if admin.length}
  <h2>Admin</h2>
  <ul class="list">
    {#each admin as p (p.path)}
      <li><a href={p.path} onclick={(e) => { e.preventDefault(); onGo(p.path); }}><Icon name={p.icon} /><span>{p.label}</span><Icon name="chevron-right" /></a></li>
    {/each}
  </ul>
{/if}

<ul class="list">
  <li class="keys"><button type="button" onclick={onShortcuts}><Icon name="keyboard" /><span>Keyboard Shortcuts</span></button></li>
  <li><button type="button" onclick={onSignOut}><Icon name="logout" /><span>Sign Out</span></button></li>
</ul>

<style>
  .head { display: flex; align-items: center; gap: 14px; margin-bottom: 24px; }
  .avatar { width: 48px; height: 48px; border-radius: 50%; background: var(--high); display: grid; place-items: center;
    font-weight: 700; font-size: 20px; color: var(--accent); flex: none; }
  h2 { font-size: 13px; font-weight: 600; color: var(--text-3); margin: 20px 4px 8px; }
  .list { list-style: none; margin: 0 0 12px; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); overflow: hidden; max-width: 560px; }
  .list li + li { border-top: 1px solid var(--border); }
  .list a, .list button { width: 100%; display: flex; align-items: center; gap: 14px; min-height: 52px; padding: 0 16px; border: 0;
    background: none; color: var(--text); font: inherit; font-weight: 500; text-decoration: none; text-align: left; cursor: pointer; }
  .list a:hover, .list button:hover { background: var(--raised); color: var(--text); }
  .list span { flex-grow: 1; }
  .list :global(svg) { color: var(--text-2); }
  /* Shortcuts are for a keyboard. */
  @media (pointer: coarse) { .keys { display: none; } }
</style>
