<!-- Which screen: first-run setup, signing in, or the app itself. -->
<script>
  import { api } from './lib/api.js';
  import Setup from './pages/Setup.svelte';
  import Login from './pages/Login.svelte';
  import Shell from './pages/Shell.svelte';
  import Join from './pages/Join.svelte';

  // An install link's page needs no sign-in.
  const joining = location.pathname.match(/^\/join\/([^/]+)\/?$/)?.[1];

  let state = $state('loading');
  let user = $state(null);

  async function load() {
    try {
      const { needed } = await api('GET', '/setup');
      if (needed) {
        state = 'setup';
        return;
      }
      user = await api('GET', '/me');
      state = 'in';
    } catch (e) {
      state = e.status === 401 ? 'login' : 'down';
    }
  }

  if (!joining) load();
</script>

{#if joining}
  <Join token={decodeURIComponent(joining)} />
{:else if state === 'setup'}
  <Setup onDone={load} />
{:else if state === 'login'}
  <Login onDone={load} />
{:else if state === 'in'}
  <Shell {user} onSignedOut={() => { user = null; state = 'login'; }} />
{:else if state === 'down'}
  <p class="muted" style="padding: 40px; text-align: center">The server isn't answering. Try again in a moment.</p>
{/if}
