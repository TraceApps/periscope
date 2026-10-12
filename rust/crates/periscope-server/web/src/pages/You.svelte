<!-- You, the phone's fourth tab: your account and this browser's settings,
     and for admins the server's places, as the app's You tab has them. -->
<script>
  import Avatar from '../lib/Avatar.svelte';
  import Icon from '../lib/Icon.svelte';
  import { t } from '../lib/i18n.js';
  import { server } from '../lib/server.svelte.js';

  let { user, admin = [], onGo, onShortcuts, onSignOut } = $props();
</script>

<div class="head">
  <Avatar name={user.name} id={user.id} picture={user.picture} size={48} />
  <div>
    <h1>{user.name}</h1>
    <p class="muted">{user.role === 'admin'
      ? (server.name ? t('navYouAdminOn', { server: server.name }) : t('peopleRoleAdmin'))
      : (server.name ? t('navYouMemberOn', { server: server.name }) : t('peopleRoleMember'))}</p>
  </div>
</div>

<ul class="list">
  <li><a href="/account" onclick={(e) => { e.preventDefault(); onGo('/account'); }}><Icon name="user" /><span>{t('manageAccount')}</span><Icon name="caret-right" /></a></li>
  <li><a href="/settings" onclick={(e) => { e.preventDefault(); onGo('/settings'); }}><Icon name="gear" /><span>{t('navSettings')}</span><Icon name="caret-right" /></a></li>
</ul>

{#if admin.length}
  <h2>{t('navAdmin')}</h2>
  <ul class="list">
    {#each admin as p (p.path)}
      <li><a href={p.path} onclick={(e) => { e.preventDefault(); onGo(p.path); }}><Icon name={p.icon} /><span>{p.label}</span><Icon name="caret-right" /></a></li>
    {/each}
  </ul>
{/if}

<ul class="list">
  <li class="keys"><button type="button" onclick={onShortcuts}><Icon name="command" /><span>{t('shortcutsTitle')}</span></button></li>
  <li><button type="button" onclick={onSignOut}><Icon name="sign-out" /><span>{t('serverSignOut')}</span></button></li>
</ul>

<style>
  .head { display: flex; align-items: center; gap: 14px; margin-bottom: var(--s5); }
  h2 { font-size: var(--fs-meta); font-weight: 600; color: var(--text-3); margin: 20px var(--s1) var(--s2); }
  .list { list-style: none; margin: 0 0 var(--s3); padding: 0; border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--surface); overflow: hidden; max-width: 560px; }
  .list li + li { border-top: 1px solid var(--border); }
  .list a, .list button { width: 100%; display: flex; align-items: center; gap: 14px; min-height: 52px; padding: 0 var(--s4); border: 0;
    background: none; color: var(--text); font: inherit; font-weight: 500; text-decoration: none; text-align: left; cursor: pointer; }
  .list a:hover, .list button:hover { background: var(--raised); color: var(--text); }
  .list span { flex-grow: 1; }
  .list :global(svg) { color: var(--text-2); }
  /* Shortcuts are for a keyboard. */
  @media (pointer: coarse) { .keys { display: none; } }
</style>
