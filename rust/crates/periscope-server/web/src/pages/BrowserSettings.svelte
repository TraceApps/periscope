<!-- Settings: how Periscope looks and works in this browser, as the app's
     Settings are for that device, then About and Support as the app's
     Settings end with them. Your account is under Account; the server's
     settings (admins) under Server. -->
<script>
  import AppearanceCard from '../lib/AppearanceCard.svelte';
  import RemoteDesktopCard from '../lib/RemoteDesktopCard.svelte';
  import TerminalCard from '../lib/TerminalCard.svelte';
  import TrustedServersCard from '../lib/TrustedServersCard.svelte';
  import { balanced } from '../lib/balanced.js';
  import { t } from '../lib/i18n.js';
  import Icon from '../lib/Icon.svelte';
  import LicensesDialog from '../lib/LicensesDialog.svelte';
  import Logo from '../lib/Logo.svelte';
  import { KOFI, NEW_ISSUE, REPO, REPO_PUBLIC, SPONSORS, TRACEAPPS, TRANSLATE } from '../lib/support.js';

  let { user } = $props();

  let licenses = $state(false);

  // The free ways to help, once the project's GitHub page is public.
  const others = [
    { href: REPO, icon: 'github-logo', title: t('supportStar'), body: t('supportStarSubtitle') },
    { href: NEW_ISSUE, icon: 'bug', title: t('supportReportBug'), body: t('supportReportBugSubtitle') },
    { href: TRANSLATE, icon: 'translate', title: t('supportTranslate'), body: t('supportTranslateSubtitle') },
  ];
</script>

<div class="head">
  <h1>{t('navSettings')}</h1>
  <p class="muted">{t('settingsWebIntro')}</p>
</div>
<!-- Side by side on a wide window, as the app's Settings (BalancedColumns). -->
<div class="cards" use:balanced={{ gap: 20 }}>
  <AppearanceCard />
  <RemoteDesktopCard />
  <TerminalCard />
  <TrustedServersCard />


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
</div>

{#if licenses}<LicensesDialog onClose={() => (licenses = false)} />{/if}

<style>
  .head { display: flex; flex-direction: column; gap: 6px; margin-bottom: var(--s5); }
  .cards { display: grid; grid-template-columns: minmax(0, 1fr); gap: 20px; align-items: start; }
  .card h2 { font-size: var(--fs-name); }
  .who, .lead { display: flex; align-items: flex-start; gap: var(--s4); }
  .who { align-items: center; }
  .what { display: flex; flex-direction: column; gap: 2px; flex: 1 1 0; min-width: 0; }
  .name { font-size: var(--fs-title); font-weight: 700; }
  .version { font-family: var(--mono); font-size: var(--fs-meta); color: var(--text-2); }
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
