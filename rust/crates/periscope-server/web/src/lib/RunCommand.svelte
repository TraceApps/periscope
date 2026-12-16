<!-- Run Command, as the app's (run_command_sheet.dart): a command for one
     computer or several (devices: their id and name), run as the agent's
     account or the person signed in, within a time limit; asked first when
     it goes to more than one. Then each computer's result as it comes (the
     server's word, every second while any runs): a summary, Stop, and each
     one's output to read and copy; Run Again with the same command. run: a
     run to show straight away (Recent Commands on a computer's page). -->
<script>
  import { untrack } from 'svelte';
  import { api } from './api.js';
  import { t } from './i18n.js';
  import Icon from './Icon.svelte';
  import Modal from './Modal.svelte';
  import Segmented from './Segmented.svelte';
  import Spinner from './Spinner.svelte';
  import CopyButton from './CopyButton.svelte';
  import LoadError from './LoadError.svelte';
  import { RUN_TIMEOUTS, RUN_TIMEOUT_DEFAULT, runStateLabel, runTone, runWhy, runRan, runSummary, runGoing, runFirstLine, runTimeoutLabel, runConfirm } from './run-command.js';

  let { devices = [], run = null, onClose } = $props();

  // The words run-command.js names, each by its key (written out, so the
  // shared table's check finds every one).
  const WORDS = {
    runStateRunning: () => t('runStateRunning'),
    runStateDone: () => t('runStateDone'),
    runStateFailedPlain: () => t('runStateFailedPlain'),
    runStateTimedOut: () => t('runStateTimedOut'),
    runStateStopped: () => t('runStateStopped'),
    runStateOffline: () => t('runStateOffline'),
    runStateNotAllowed: () => t('runStateNotAllowed'),
    runStateNoUser: () => t('runStateNoUser'),
    runStateUpdate: () => t('runStateUpdate'),
    runStateLost: () => t('runStateLost'),
    runStateError: () => t('runStateError'),
    runWhyOffline: () => t('runWhyOffline'),
    runWhyNotAllowed: () => t('runWhyNotAllowed'),
    runWhyNoUser: () => t('runWhyNoUser'),
    runWhyUpdate: () => t('runWhyUpdate'),
    runWhyLost: () => t('runWhyLost'),
    runWhyTimedOut: () => t('runWhyTimedOut'),
    runWhyStopped: () => t('runWhyStopped'),
    runSummaryRunning: (count) => t('runSummaryRunning', { count }),
    runSummaryDone: (count) => t('runSummaryDone', { count }),
    runSummaryFailed: (count) => t('runSummaryFailed', { count }),
    runSummaryTimedOut: (count) => t('runSummaryTimedOut', { count }),
    runSummaryStopped: (count) => t('runSummaryStopped', { count }),
    runSummaryLost: (count) => t('runSummaryLost', { count }),
    runSummaryError: (count) => t('runSummaryError', { count }),
    runSummaryOffline: (count) => t('runSummaryOffline', { count }),
    runSummaryNotAllowed: (count) => t('runSummaryNotAllowed', { count }),
    runSummaryNoUser: (count) => t('runSummaryNoUser', { count }),
    runSummaryUpdate: (count) => t('runSummaryUpdate', { count }),
    runCommandSeconds: (count) => t('runCommandSeconds', { count }),
    runCommandMinutes: (count) => t('runCommandMinutes', { count }),
    runStateFailed: (code) => t('runStateFailed', { code }),
  };
  const say = (key, n = null) => WORDS[key](n);

  // compose, confirm or results.
  // (What it was opened with; Run Again changes it.)
  const first = untrack(() => run);
  let stage = $state(first ? 'results' : 'compose');
  let command = $state('');
  let runAs = $state('agent');
  let timeout = $state(RUN_TIMEOUT_DEFAULT);
  let error = $state('');
  let busy = $state(false);
  let runId = $state(first);
  let result = $state(null);
  let loadError = $state('');
  let open = $state({});
  let stopping = $state(false);
  // The run isn't there any more (404: forgotten): no more asking.
  let gone = $state(false);
  // Each ask numbered: an answer to anything but the newest is dropped
  // (one asked before Stop mustn't show Running again after it).
  let asked = 0;
  let asking = false;

  const targets = $derived(devices);
  const title = $derived(
    stage === 'confirm'
      ? t('runCommandConfirmTitle', { count: targets.length })
      : stage === 'results'
        ? t('runCommandResultsTitle')
        : targets.length === 1
          ? t('runCommandTitleOne', { host: targets[0].name })
          : t('runCommandTitleMany', { count: targets.length }),
  );
  const states = $derived((result?.results ?? []).map((r) => r.state));
  const going = $derived(runGoing(states));
  const summary = $derived(runSummary(states).map(([key, count]) => say(key, count)).join(', '));
  const label = (r) => {
    const [key, code] = runStateLabel(r.state, r.exit);
    return say(key, code);
  };

  function ask() {
    error = '';
    if (!command.trim()) return;
    if (runConfirm(targets.length)) stage = 'confirm';
    else go();
  }

  async function go() {
    busy = true;
    error = '';
    try {
      const r = await api('POST', '/commands', { devices: targets.map((d) => d.id), command, run_as: runAs, timeout });
      runId = r.id;
      result = null;
      gone = false;
      open = targets.length === 1 ? { [targets[0].id]: true } : {};
      stage = 'results';
      await load();
    } catch (e) {
      error = e.message;
      stage = 'compose';
    }
    busy = false;
  }

  async function load() {
    if (runId == null) return;
    const ask = ++asked;
    asking = true;
    try {
      const r = await api('GET', `/commands/${runId}`);
      if (ask !== asked) return;
      result = r;
      gone = false;
      loadError = '';
      // Shown again (Recent Commands): one computer's output open at once.
      if (run != null && Object.keys(open).length === 0 && result.results.length === 1) open = { [result.results[0].device]: true };
    } catch (e) {
      if (ask !== asked) return;
      gone = e.status === 404;
      loadError = e.message;
    } finally {
      if (ask === asked) asking = false;
    }
  }

  // The server's word each second while anything runs (as a computer's
  // page is kept current), not while the tab is hidden, nor once the run
  // isn't there any more.
  $effect(() => {
    if (stage !== 'results' || runId == null || gone) return;
    if (!result) untrack(load);
    if (result && !going) return;
    const every = setInterval(() => {
      if (!document.hidden && !asking) load();
    }, 1000);
    return () => clearInterval(every);
  });

  async function stop() {
    stopping = true;
    try {
      await api('POST', `/commands/${runId}/stop`);
      await load();
    } catch (e) {
      loadError = e.message;
    }
    stopping = false;
  }

  // Run Again: the same command, as the same account, on the same computers.
  function again() {
    command = result.command;
    runAs = result.run_as;
    timeout = result.timeout;
    devices = result.results.map((r) => ({ id: r.device, name: r.name }));
    run = null;
    stage = 'compose';
  }

  const toggle = (id) => (open = { ...open, [id]: !open[id] });
  const timeoutOptions = RUN_TIMEOUTS.map((s) => {
    const [key, count] = runTimeoutLabel(s);
    return { value: s, label: say(key, count) };
  });
</script>

<Modal {title} {onClose} wide={stage === 'results'}>
  {#snippet children()}
    {#if stage === 'compose'}
      <form class="compose" onsubmit={(e) => { e.preventDefault(); ask(); }}>
        <label class="field">
          <span>{t('runCommandField')}</span>
          <!-- svelte-ignore a11y_autofocus -->
          <textarea class="mono" rows="5" maxlength="16384" spellcheck="false" autocapitalize="off" autocomplete="off" bind:value={command} autofocus
            onkeydown={(e) => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); if (!busy) ask(); } }}></textarea>
          <span class="hint">{t('runCommandFieldHint')} {t('runCommandShellHint')}</span>
        </label>
        <div class="field">
          <span id="run-as">{t('runCommandAs')}</span>
          <Segmented label={t('runCommandAs')} value={runAs} onchange={(v) => (runAs = v)} fill
            options={[{ value: 'agent', label: t('runCommandAsAgent') }, { value: 'user', label: t('runCommandAsUser') }]} />
          <span class="hint">{runAs === 'agent' ? t('runCommandAsAgentHint') : t('runCommandAsUserHint')}</span>
        </div>
        <div class="field">
          <span>{t('runCommandTimeout')}</span>
          <Segmented label={t('runCommandTimeout')} value={timeout} onchange={(v) => (timeout = v)} fill options={timeoutOptions} />
        </div>
        {#if error}<p class="error" role="alert">{error}</p>{/if}
      </form>
    {:else if stage === 'confirm'}
      <p>{t('runCommandConfirmBody')}</p>
      <pre class="mono preview">{runFirstLine(command)}</pre>
    {:else}
      {#if loadError && !result}
        <LoadError error={loadError} onRetry={load} />
      {:else if !result}
        <Spinner />
      {:else}
        <div class="head">
          <div class="what">
            <code class="mono line" title={result.command}>{runFirstLine(result.command)}</code>
            <span class="summary" aria-live="polite">{summary}</span>
          </div>
          {#if going}
            <button class="button small danger-text" type="button" disabled={stopping} onclick={stop}><Icon name="stop-circle" size={18} />{t('runStop')}</button>
          {/if}
        </div>
        {#if loadError}<LoadError error={loadError} onRetry={load} />{/if}
        <ul class="results">
          {#each result.results as r (r.device)}
            {@const tone = runTone(r.state)}
            {@const why = runWhy(r.state)}
            {@const ran = runRan(r.state)}
            <li class="result {tone}">
              <button class="row" type="button" aria-expanded={ran ? !!open[r.device] : undefined} disabled={!ran} onclick={() => toggle(r.device)}>
                <span class="mark" aria-hidden="true">
                  {#if tone === 'busy'}<span class="spinner small"></span>
                  {:else}<Icon name={tone === 'ok' ? 'check-circle' : tone === 'bad' ? 'warning-circle' : 'prohibit'} size={18} />{/if}
                </span>
                <span class="name">{r.name}</span>
                {#if r.account}<span class="as muted">{t('runCommandAsAccount', { account: r.account })}</span>{/if}
                <span class="state">{label(r)}</span>
                {#if ran}<span class="caret" class:up={open[r.device]}><Icon name="caret-down" size={16} /></span>{/if}
              </button>
              {#if why}<p class="why muted">{say(why)}</p>{/if}
              {#if ran && open[r.device]}
                <div class="out">
                  {#if r.output}
                    <!-- Scrolls: reachable from the keyboard. -->
                    <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
                    <pre class="mono" tabindex="0">{r.output}</pre>
                  {:else}
                    <p class="muted small">{tone === 'busy' ? t('runOutputWaiting') : t('runOutputNone')}</p>
                  {/if}
                  <div class="out-foot">
                    {#if r.cut}<span class="muted small">{t('runOutputCut')}</span>{/if}
                    {#if r.output}<CopyButton value={r.output} />{/if}
                  </div>
                </div>
              {/if}
            </li>
          {/each}
        </ul>
      {/if}
    {/if}
  {/snippet}
  {#snippet footer(close)}
    {#if stage === 'compose'}
      <button class="button text" type="button" onclick={() => close(true)}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy || !command.trim()} onclick={ask}><Icon name="code-block" size={18} />{t('runCommandRun')}</button>
    {:else if stage === 'confirm'}
      <button class="button text" type="button" onclick={() => (stage = 'compose')}>{t('commonCancel')}</button>
      <button class="button primary" type="button" disabled={busy} onclick={go}>{t('runCommandRun')}</button>
    {:else}
      <button class="button text" type="button" onclick={() => close(true)}>{t('commonClose')}</button>
      <button class="button primary" type="button" disabled={!result || going} onclick={again}><Icon name="arrow-counter-clockwise" size={18} />{t('runAgain')}</button>
    {/if}
  {/snippet}
</Modal>

<style>
  .compose { display: grid; gap: var(--s4); }
  .compose textarea.mono, .mono { font: var(--t-code); }
  .compose textarea.mono { min-height: 120px; }
  .preview { margin: var(--s3) 0 0; padding: var(--s3); border-radius: var(--r-sm); background: var(--field); border: 1px solid var(--border); white-space: pre-wrap; overflow-wrap: anywhere; }
  .head { display: flex; align-items: center; gap: var(--s3); margin-bottom: var(--s3); }
  .what { display: grid; gap: 2px; min-width: 0; flex: 1; }
  .line { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; color: var(--text); }
  .summary { color: var(--text-2); font-size: var(--fs-meta); }
  .results { list-style: none; margin: 0; padding: 0; border: 1px solid var(--border); border-radius: var(--r-md); overflow: hidden; }
  .result + .result { border-top: 1px solid var(--border); }
  .row { display: flex; align-items: center; gap: var(--s3); width: 100%; min-height: 48px; padding: var(--s2) var(--s4); background: none; border: 0; color: inherit; font: inherit; text-align: left; cursor: pointer; }
  .row:disabled { cursor: default; opacity: 1; }
  .row:hover:not(:disabled) { background: var(--raised); }
  .mark { display: inline-flex; width: 18px; justify-content: center; flex: none; }
  .ok .mark { color: var(--online); }
  .bad .mark, .bad .state { color: var(--danger); }
  .off .mark { color: var(--text-3); }
  .busy .state { color: var(--accent); }
  .name { font-weight: 600; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; }
  .as { font-size: var(--fs-meta); white-space: nowrap; }
  .state { margin-left: auto; font-size: var(--fs-meta); white-space: nowrap; color: var(--text-2); }
  .caret { display: inline-flex; color: var(--text-3); transition: transform var(--dur-quick, 120ms) ease; }
  .caret.up { transform: rotate(180deg); }
  .why { margin: -4px var(--s4) var(--s2) calc(var(--s4) + 18px + var(--s3)); font-size: var(--fs-meta); }
  .out { padding: 0 var(--s4) var(--s3); }
  .out pre { margin: 0; max-height: 320px; overflow: auto; padding: var(--s3); border-radius: var(--r-sm); background: var(--field); border: 1px solid var(--border); white-space: pre-wrap; overflow-wrap: anywhere; }
  .out-foot { display: flex; align-items: center; justify-content: flex-end; gap: var(--s3); min-height: 36px; }
  .out-foot .small { margin-right: auto; }
  @media (prefers-reduced-motion: reduce) { .caret { transition: none; } }
  @media (max-width: 560px) { .as { display: none; } }
</style>
