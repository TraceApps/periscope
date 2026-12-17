<!-- One recording, as the app's recordings_screen.dart shows it: Download
     and (an admin) Delete at the top, the player (Play tells the server,
     which says in Activity who watched it; played with this browser's
     sign-in, no link), then what it is. H.265 plays only where the browser
     says it can; elsewhere it's Download. Gone (deleted, or past how long
     they're kept): said so, with nothing to try again. -->
<script>
  import PageHead from '../lib/PageHead.svelte';
  import Icon from '../lib/Icon.svelte';
  import Spinner from '../lib/Spinner.svelte';
  import LoadError from '../lib/LoadError.svelte';
  import Empty from '../lib/Empty.svelte';
  import Modal from '../lib/Modal.svelte';
  import { api } from '../lib/api.js';
  import { t } from '../lib/i18n.js';
  import { toast } from '../lib/toast.svelte.js';
  import { duration } from '../lib/events.js';
  import { bytes } from '../lib/health.js';
  import { reportWhen } from '../lib/help-report.js';
  import { notes, recordingPeople, anyUnconfirmed, factKeys, codecLabel, playable, playsH265, recordingFileName } from '../lib/recordings.js';

  let { id, onBack, backLabel } = $props();

  let r = $state(null);
  let mayDelete = $state(false);
  let loadError = $state('');
  let notFound = $state(false);
  let busy = $state(false);
  let url = $state('');
  let playing = $state(false);
  let playError = $state('');
  let asking = $state(false);
  let deleting = $state(false);

  async function load() {
    busy = true;
    try {
      const found = await api('GET', `/recordings/${id}`);
      mayDelete = !!found.may_delete;
      r = found;
      loadError = '';
    } catch (e) {
      if (e.status === 404) {
        notFound = true;
        r = null;
      } else loadError = e.message;
    }
    busy = false;
  }
  $effect(() => { load(); });

  // Still on its way: looked at again now and then while it's in view.
  $effect(() => {
    if (r?.state !== 'arriving') return;
    const every = setInterval(() => { if (document.visibilityState === 'visible' && !busy) load(); }, 10_000);
    return () => clearInterval(every);
  });

  const h265 = playsH265();
  const kept = $derived(r?.state === 'kept');
  const canPlay = $derived(kept && playable(r.codec, h265));
  const percent = $derived(r?.size ? Math.min(99, Math.floor(((r.received ?? 0) / r.size) * 100)) : 0);

  async function play() {
    playing = true;
    playError = '';
    try {
      url = (await api('POST', `/recordings/${id}/play?link=0`)).url;
    } catch (e) {
      playError = t('recordingPlayFailed', { why: e.message });
    }
    playing = false;
  }

  async function remove(close) {
    deleting = true;
    try {
      await api('DELETE', `/recordings/${id}`);
      close(true);
      toast(t('recordingDeleted'));
      onBack();
    } catch (e) {
      toast(e.message, { error: true });
    }
    deleting = false;
  }

  // Only the facts it has (recordings.js factKeys, as the app's).
  const fact = (key) => {
    switch (key) {
      case 'recordingPeople': return [t('recordingPeople'), recordingPeople(r)];
      case 'recordingStarted': return [t('recordingStarted'), reportWhen(r.started)];
      case 'recordingLength': return [t('recordingLength'), duration(r.seconds ?? 0)];
      case 'recordingSize': return [t('recordingSize'), bytes(r.size ?? 0)];
      case 'recordingPicture': return [t('recordingPicture'), t('recordingPictureValue', { codec: codecLabel(r.codec), width: r.width, height: r.height })];
      default: return [t('recordingSound'), r.sound ? t('recordingSoundYes') : t('recordingSoundNo')];
    }
  };
  const facts = $derived(r ? factKeys(r).map(fact) : []);
  const unconfirmed = $derived(!!r && anyUnconfirmed(r.people, Array.isArray(r.vouched) ? r.vouched : null));
</script>

{#if !r}
  <PageHead back={backLabel} backHref="/recordings" {onBack} title={t('recordingTitle')} />
  {#if notFound}
    <Empty icon="video-camera-slash" title={t('recordingGoneTitle')}>{t('recordingGoneBody')}</Empty>
  {:else if loadError}<LoadError error={loadError} onRetry={load} {busy} />{:else}<Spinner />{/if}
{:else}
  <PageHead back={backLabel} backHref="/recordings" {onBack} title={r.computer} intro={r.part > 1 ? `${t('recordingTitle')}, ${reportWhen(r.started)}, ${t('recordingPart', { n: r.part })}` : `${t('recordingTitle')}, ${reportWhen(r.started)}`}>
    {#snippet actions()}
      {#if kept}
        <a class="button small label-wide" href="/api/recordings/{id}/video?download=1" download={recordingFileName(r.computer, r.started)} aria-label={t('recordingDownload')} title={t('recordingDownload')}><Icon name="download-simple" size={18} /><span class="label">{t('recordingDownload')}</span></a>
      {/if}
      {#if mayDelete && r.state !== 'arriving'}
        <button class="button small danger label-wide" type="button" aria-label={t('recordingDelete')} title={t('recordingDelete')} onclick={() => (asking = true)}><Icon name="trash" size={18} /><span class="label">{t('recordingDelete')}</span></button>
      {/if}
    {/snippet}
  </PageHead>

  {#if loadError}<LoadError error={loadError} onRetry={load} {busy} />{/if}

  {#if r.state === 'arriving'}
    <p class="note" role="status"><Icon name="info" size={18} /><span>{t('recordingArriving', { percent })}</span></p>
  {/if}
  {#each notes(r) as n (n)}
    <p class="note warn" role="note"><Icon name="warning" size={18} /><span>{n}</span></p>
  {/each}

  {#if kept && !canPlay}
    <p class="note" role="note"><Icon name="info" size={18} /><span>{t('recordingH265Browser')}</span></p>
  {:else if canPlay}
    <div class="player">
      {#if url}
        <!-- svelte-ignore a11y_media_has_caption -->
        <video controls autoplay preload="metadata" src={url}></video>
      {:else}
        <button class="start" type="button" disabled={playing} onclick={play} aria-label={t('recordingPlay')}>
          <span class="disc">{#if playing}<span class="spinner" aria-hidden="true"></span>{:else}<Icon name="play" size={28} />{/if}</span>
          <span>{t('recordingPlay')}</span>
        </button>
      {/if}
    </div>
    {#if playError}<p class="error" role="alert">{playError}</p>{/if}
  {/if}

  <dl class="facts">
    {#each facts as [label, value] (label)}<dt>{label}</dt><dd>{value}{#if label === t('recordingPeople') && unconfirmed}<span class="hint">{t('recordingPeopleUnconfirmedHint')}</span>{/if}</dd>{/each}
  </dl>
{/if}

{#if asking && r}
  <Modal title={t('recordingDeleteTitle')} onClose={() => (asking = false)}>
    {#snippet children()}
      <p>{t('recordingDeleteBody', { pc: r.computer, when: reportWhen(r.started) })}</p>
    {/snippet}
    {#snippet footer(close)}
      <button class="button text" type="button" onclick={close}>{t('commonCancel')}</button>
      <button class="button danger" type="button" disabled={deleting} onclick={() => remove(close)}>{t('recordingDelete')}</button>
    {/snippet}
  </Modal>
{/if}

<style>
  .note { display: flex; align-items: flex-start; gap: var(--s3); margin: 0 0 var(--s4); padding: var(--s3) var(--s4); border: 1px solid var(--border);
    border-radius: var(--r-md); background: var(--accent-muted); color: var(--text); font-size: var(--fs-body); }
  .note :global(svg) { flex: none; margin-top: 2px; color: var(--accent); }
  .note.warn { background: var(--danger-muted); }
  .note.warn :global(svg) { color: var(--danger); }
  .player { position: relative; margin-bottom: var(--s4); border-radius: var(--r-md); overflow: hidden; background: #000; aspect-ratio: 16 / 9; }
  video { display: block; width: 100%; height: 100%; background: #000; }
  .start { display: flex; flex-direction: column; align-items: center; justify-content: center; gap: var(--s2); width: 100%; height: 100%;
    border: 0; background: transparent; color: #fff; font: inherit; font-weight: 600; cursor: pointer; }
  .start:focus-visible { outline: 2px solid var(--accent); outline-offset: -4px; }
  .disc { display: inline-flex; align-items: center; justify-content: center; width: 64px; height: 64px; border-radius: 50%;
    background: var(--accent); color: var(--on-accent, #fff); transition: transform var(--quick) var(--ease); }
  .start:hover .disc { transform: scale(1.06); }
  .error { margin: 0 0 var(--s4); color: var(--danger); }
  .facts { display: grid; grid-template-columns: 180px 1fr; margin: 0 0 var(--s5); border: 1px solid var(--border); border-radius: var(--r-md); background: var(--surface); overflow: hidden; }
  .facts dt, .facts dd { margin: 0; padding: var(--s3) var(--s4); border-bottom: 1px solid var(--border); font-size: var(--fs-body); }
  .facts dt { color: var(--text-2); }
  .facts dd { overflow-wrap: anywhere; }
  .facts .hint { display: block; margin-top: 2px; color: var(--text-2); font-size: var(--fs-meta); }
  .facts dt:last-of-type, .facts dd:last-of-type { border-bottom: 0; }
  @media (max-width: 560px) {
    .facts { grid-template-columns: 1fr; }
    .facts dt { padding-bottom: 0; border-bottom: 0; }
  }
</style>
