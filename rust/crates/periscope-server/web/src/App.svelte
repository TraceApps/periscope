<!-- Which screen: first-run setup, signing in, or the app itself. -->
<script>
  import { api, session } from './lib/api.js';
  import { t } from './lib/i18n.js';
  import { server } from './lib/server.svelte.js';
  import Setup from './pages/Setup.svelte';
  import Login from './pages/Login.svelte';
  import Shell from './pages/Shell.svelte';
  import Join from './pages/Join.svelte';
  import Invite from './pages/Invite.svelte';
  import Help from './pages/Help.svelte';
  import Toast from './lib/Toast.svelte';
  import { toast } from './lib/toast.svelte.js';
  import { clearPreviews } from './lib/term-preview-store.js';
  import Spinner from './lib/Spinner.svelte';

  // An install link's page needs no sign-in.
  const joining = location.pathname.match(/^\/join\/([^/]+)\/?$/)?.[1];
  // So does an invite, or a password reset.
  const invited = location.pathname.match(/^\/(?:invite|reset)\/([^/]+)\/?$/)?.[1];
  // And a help link, for someone being helped.
  // At /help alone, they type the code they were given instead.
  const helpPage = location.pathname.match(/^\/help(?:\/([^/]+))?\/?$/);
  const helped = helpPage ? (helpPage[1] ?? '') : null;

  let state = $state('loading');
  let user = $state(null);

  async function load() {
    try {
      const { needed, name, strong_passwords } = await api('GET', '/setup');
      server.name = name;
      server.strongPasswords = strong_passwords;
      if (needed) {
        state = 'setup';
        return;
      }
      user = await api('GET', '/me');
      server.userId = user.id;
      session.leaving = false;
      state = 'in';
    } catch (e) {
      state = e.status === 401 ? 'login' : 'down';
    }
  }

  // A session that ends while the console is open: back to signing in,
  // saying why (the app's banner says the same).
  $effect(() => {
    const out = () => {
      if (state !== 'in') return;
      clearPreviews();
      server.userId = null;
      user = null;
      state = 'login';
      toast(t('serverBannerSignedOut', { server: server.name ?? 'Periscope' }), { ms: 7000 });
    };
    addEventListener('periscope-signed-out', out);
    return () => removeEventListener('periscope-signed-out', out);
  });

  if (!joining && !invited && helped === null) load();
  // Link pages show the server's name too.
  else
    api('GET', '/setup')
      .then((r) => {
        server.name = r.name;
        server.strongPasswords = r.strong_passwords;
      })
      .catch(() => {});
</script>

{#if joining}
  <Join token={decodeURIComponent(joining)} />
{:else if invited}
  <Invite token={decodeURIComponent(invited)} />
{:else if helped !== null}
  <Help token={helped ? decodeURIComponent(helped) : null} />
{:else if state === 'setup'}
  <Setup onDone={load} />
{:else if state === 'login'}
  <Login onDone={load} />
{:else if state === 'in'}
  <Shell {user} onSignedOut={() => { user = null; state = 'login'; }} onRenamed={(name) => (user = { ...user, name })}
    onChanged={(patch) => (user = { ...user, ...patch })} />
{:else if state === 'down'}
  <div class="down">
    <p class="muted">{t('navServerDown')}</p>
    <button class="button" type="button" onclick={() => { state = 'loading'; load(); }}>{t('commonTryAgain')}</button>
  </div>
{:else if state === 'loading'}
  <Spinner center />
{/if}

<Toast />

<style>
  .down { display: flex; flex-direction: column; align-items: center; gap: var(--s4); padding: 40px var(--s4); text-align: center; }
</style>
