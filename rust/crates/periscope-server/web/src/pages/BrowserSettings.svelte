<!-- Settings: how Periscope looks and works in this browser, as the app's
     Settings are for that device, then About and Support as the app's
     Settings end with them. Your account is under Account; the server's
     settings (admins) under Server. As the app's: on a wide window the
     sections in a list with search on the left and the one chosen on the
     right; on a phone one list of them, the search over it. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import AppearanceCard from '../lib/AppearanceCard.svelte';
  import RemoteDesktopCard from '../lib/RemoteDesktopCard.svelte';
  import TerminalCard from '../lib/TerminalCard.svelte';
  import TrustedServersCard from '../lib/TrustedServersCard.svelte';
  import WakeSettingsCard from '../lib/WakeSettingsCard.svelte';
  import { narrow } from '../lib/narrow.svelte.js';
  import { matchSections, settingNames } from '../lib/settings-search.js';
  import { t } from '../lib/i18n.js';
  import Icon from '../lib/Icon.svelte';
  import LicensesDialog from '../lib/LicensesDialog.svelte';
  import Logo from '../lib/Logo.svelte';
  import { KOFI, NEW_ISSUE, REPO, REPO_PUBLIC, SPONSORS, TRACEAPPS, TRANSLATE } from '../lib/support.js';

  let { user } = $props();

  let licenses = $state(false);

  const touchScreen = typeof matchMedia === 'function' && matchMedia('(pointer: coarse)').matches;

  // The sections, in the app's order and with its icons and words
  // (settings_screen.dart _Section); a rule before Remote Desktop and before
  // the safe-keeping ones, as the app's groups.
  const sections = [
    { id: 'appearance', icon: 'palette', title: t('settingsAppearance'), words: t('settingsKeywordsAppearance') },
    { id: 'wake', icon: 'lightning', title: t('hostsPointWakeTitle'), words: t('settingsKeywordsWake') },
    { id: 'desktop', icon: 'screencast', title: t('settingsRemoteDesktop'), words: `${t('settingsKeywordsDesktop')} ${t('settingsKeywordsInput')}`, rule: true },
    { id: 'terminal', icon: 'terminal', title: t('settingsTerminal'), words: t('settingsKeywordsTerminal') },
    { id: 'trusted', icon: 'shield', title: t('settingsTrustedServers'), words: t('settingsKeywordsSecurity'), rule: true },
    { id: 'support', icon: 'hand-heart', title: t('settingsSupport'), words: t('settingsKeywordsSupport') },
    { id: 'about', icon: 'info', title: t('settingsAbout'), words: t('settingsKeywordsAbout') },
  ].map((s) => ({ ...s, words: [s.words, ...settingNames(s.id, touchScreen).map((k) => t(k))].join(' ') }));
  let query = $state('');
  let chosen = $state('appearance');
  const found = $derived(matchSections(sections, query));
  // The one shown beside the list: the chosen one, or the first a search
  // finds when the chosen one isn't among them.
  const open = $derived(found.some((s) => s.id === chosen) ? chosen : found[0]?.id);
  const shows = (id) => (narrow.on ? found.some((s) => s.id === id) : open === id);

  // The free ways to help, once the project's GitHub page is public.
  const others = [
    { href: REPO, icon: 'github-logo', title: t('supportStar'), body: t('supportStarSubtitle') },
    { href: NEW_ISSUE, icon: 'bug', title: t('supportReportBug'), body: t('supportReportBugSubtitle') },
    { href: TRANSLATE, icon: 'translate', title: t('supportTranslate'), body: t('supportTranslateSubtitle') },
  ];
</script>

<PageHead title={t('navSettings')} intro={t('settingsWebIntro')} />

<div class="settings" class:wide={!narrow.on}>
  <nav class="side" aria-label={t('navSettings')}>
    <label class="search">
      <Icon name="magnifying-glass" size={18} />
      <input type="search" bind:value={query} placeholder={t('settingsSearchHint')} aria-label={t('settingsSearchHint')}
        onkeydown={(e) => { if (e.key === 'Enter' && found[0]) chosen = found[0].id; }}>
      {#if query}<button type="button" class="clear" aria-label={t('commonClear')} onclick={() => (query = '')}><Icon name="x-circle" size={16} /></button>{/if}
    </label>
    {#if !narrow.on}
      <ul class="list">
        {#each found as sec (sec.id)}
          <li class:rule={sec.rule && !query}>
            <button type="button" class:on={open === sec.id} aria-current={open === sec.id ? 'page' : undefined} onclick={() => (chosen = sec.id)}>
              <Icon name={sec.icon} size={20} />{sec.title}
            </button>
          </li>
        {/each}
      </ul>
    {/if}
    {#if !found.length}<p class="none muted">{t('settingsSearchNone')}</p>{/if}
  </nav>

  <div class="pane">
    {#if shows('appearance')}<AppearanceCard />{/if}
    {#if shows('wake')}<WakeSettingsCard />{/if}
    {#if shows('desktop')}<RemoteDesktopCard />{/if}
    {#if shows('terminal')}<TerminalCard />{/if}
    {#if shows('trusted')}<TrustedServersCard />{/if}
    {#if shows('support')}
  <section class="card panel" aria-labelledby="support">
      <h2 id="support">{t('settingsSupport')}</h2>
      <div class="lead">
        <span class="heart"><Icon name="hand-heart" size={28} /></span>
        <div class="what">
          <p>{t('supportLead')}</p>
          <div class="buttons">
            <a class="button" href={KOFI} target="_blank" rel="noopener noreferrer"><Icon name="coffee" size={18} />Ko-fi<Icon name="arrow-square-out" size={14} /></a>
            <a class="button" href={SPONSORS} target="_blank" rel="noopener noreferrer"><Icon name="heart-fill" size={18} />{t('settingsSponsor')}<Icon name="arrow-square-out" size={14} /></a>
          </div>
        </div>
      </div>
      {#if REPO_PUBLIC}
        <div class="others">
          <h3>{t('supportOtherWays')}</h3>
          <ul>
            {#each others as o (o.href)}
              <li>
                <a href={o.href} target="_blank" rel="noopener noreferrer">
                  <Icon name={o.icon} />
                  <span class="what"><b>{o.title}</b><span class="hint">{o.body}</span></span>
                  <span class="out"><Icon name="arrow-square-out" size={18} /></span>
                </a>
              </li>
            {/each}
          </ul>
        </div>
      {/if}
    </section>

    {/if}
    {#if shows('about')}
  <section class="card panel" aria-labelledby="about">
      <h2 id="about">{t('settingsAbout')}</h2>
      <div class="who">
        <Logo size={64} />
        <div class="what">
          <span class="name">Periscope</span>
          <a class="maker tall-hit" href={TRACEAPPS} target="_blank" rel="noopener">{t('settingsFromTraceApps')}</a>
          {#if user?.server_version}<span class="version">{t('settingsVersion', { version: user.server_version })}</span>{/if}
          <span class="hint">{t('settingsAboutTagline')}</span>
        </div>
      </div>
      <div>
        <button class="button" type="button" onclick={() => (licenses = true)}><Icon name="file-text" size={18} />{t('settingsLicenses')}</button>
      </div>
    </section>
    {/if}
  </div>
</div>

{#if licenses}<LicensesDialog onClose={() => (licenses = false)} />{/if}

<style>
  .settings { display: flex; flex-direction: column; gap: var(--s4); }
  .settings.wide { display: grid; grid-template-columns: 260px minmax(0, 1fr); gap: var(--s6); align-items: start; }
  .pane { display: flex; flex-direction: column; gap: var(--s4); min-width: 0; max-width: 760px; }
  .side { display: flex; flex-direction: column; gap: var(--s3); }
  .wide .side { position: sticky; top: var(--s5); }
  .search { display: flex; align-items: center; gap: var(--s2); height: 44px; padding: 0 var(--s3); border: 1px solid var(--border); border-radius: var(--r-md);
    background: var(--field); color: var(--text-3); }
  .search:focus-within { border-color: var(--accent); }
  .search input { flex: 1; min-width: 0; height: 100%; border: 0; background: none; color: var(--text); font: inherit; font-size: var(--fs-body); outline: none; }
  .search input::-webkit-search-cancel-button { display: none; }
  .clear { display: inline-flex; padding: var(--s1); border: 0; background: none; color: var(--text-3); cursor: pointer; }
  .side .list { margin: 0; padding: 0; list-style: none; border: 0; }
  .side .list li + li { border-top: 0; }
  .side .list li.rule { margin-top: var(--s2); padding-top: var(--s2); border-top: 1px solid var(--border); }
  .side .list button { display: flex; align-items: center; gap: var(--s3); width: 100%; margin-bottom: 2px; padding: var(--s3); border: 0; border-radius: var(--r-md);
    background: none; color: var(--text); font: inherit; font-size: var(--fs-body); font-weight: 600; text-align: left; cursor: pointer; }
  .side .list button :global(svg) { color: var(--text-2); }
  .side .list button:hover { background: var(--high); }
  .side .list button.on { background: var(--accent-muted); color: var(--text); }
  .side .list button.on :global(svg) { color: var(--accent); }
  .side .list button:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .none { padding: var(--s3); }
  .card h2 { font-size: var(--fs-name); }
  .who, .lead { display: flex; align-items: flex-start; gap: var(--s4); }
  .who { align-items: center; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .name { font-size: var(--fs-title); font-weight: 700; }
  .version { font-size: var(--fs-meta); color: var(--text-2); }
  .hint { font-size: var(--fs-meta); color: var(--text-3); }
  .maker { align-self: flex-start; font-size: var(--fs-meta); color: var(--text-2); text-decoration: none; }
  .maker:hover { text-decoration: underline; }
  .heart { display: inline-flex; flex: none; color: var(--accent); }
  .lead p { font-size: var(--fs-body); }
  .buttons { display: flex; flex-wrap: wrap; gap: 10px; margin-top: var(--s3); }
  .buttons a { text-decoration: none; }
  h3 { margin-bottom: var(--s2); font-size: var(--fs-meta); font-weight: 600; color: var(--text-2); }
  ul { margin: 0; padding: 0; list-style: none; border: 1px solid var(--border); border-radius: var(--r-md); }
  li + li { border-top: 1px solid var(--border); }
  ul a { display: flex; align-items: center; gap: 14px; padding: var(--s3) 14px; color: var(--text); text-decoration: none; }
  ul a:hover { background: var(--high); }
  ul a:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--r-sm); }
  .out { display: inline-flex; color: var(--text-3); }
</style>
