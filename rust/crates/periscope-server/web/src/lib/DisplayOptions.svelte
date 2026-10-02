<!-- The picture and connection choices for a remote desktop, as the app's host
     settings have them: quality, text size, desktop size, keyboard layout and
     the desktop effects. Anything left on its first choice is left out, so
     the host's (or the server's) own choice applies. -->
<script>
  let { value = $bindable({}), rdp = true } = $props();

  const set = (key, v, empty) => {
    const next = { ...value };
    if (v === empty) delete next[key]; else next[key] = v;
    value = next;
  };
  const effects = [['wallpaper', 'Wallpaper'], ['animations', 'Animations'], ['visual_styles', 'Visual Styles'], ['font_smoothing', 'Font Smoothing']];
  const layouts = [[0, "The computer's own"], [0x0409, 'English (US)'], [0x0809, 'English (UK)'], [0x0407, 'German'], [0x0807, 'Swiss German'], [0x040c, 'French'],
    [0x040a, 'Spanish'], [0x0410, 'Italian'], [0x0816, 'Portuguese'], [0x041d, 'Swedish'], [0x0414, 'Norwegian'], [0x0406, 'Danish']];
  const sizes = [['', 'Follow the window'], ['1280x720', '1280 × 720'], ['1600x900', '1600 × 900'], ['1920x1080', '1920 × 1080'], ['2560x1440', '2560 × 1440']];
  const tri = (k) => (value[k] === true ? 'on' : value[k] === false ? 'off' : '');
  const setTri = (k, v) => set(k, v === 'on' ? true : v === 'off' ? false : null, null);
</script>

<details class="opts">
  <summary>Display Options</summary>
  <div class="grid">
    <label class="f"><span>Quality</span>
      <select value={value.quality ?? 'balanced'} onchange={(e) => set('quality', e.currentTarget.value, 'balanced')}>
        <option value="auto">Automatic</option><option value="best">Best (fast network)</option><option value="balanced">Balanced</option><option value="bandwidth">Save bandwidth</option>
      </select></label>
    <label class="f"><span>Desktop Size</span>
      <select value={value.size ?? ''} onchange={(e) => set('size', e.currentTarget.value, '')}>
        {#each sizes as [v, label] (v)}<option value={v}>{label}</option>{/each}
      </select></label>
    <label class="f"><span>Text Size on the Computer</span>
      <select value={value.scale ?? 0} onchange={(e) => set('scale', Number(e.currentTarget.value), 0)}>
        <option value={0}>The computer's own</option>{#each [100, 125, 150, 175, 200, 250, 300] as n (n)}<option value={n}>{n}%</option>{/each}
      </select></label>
    <label class="f"><span>Keyboard Layout</span>
      <select value={value.layout ?? 0} onchange={(e) => set('layout', Number(e.currentTarget.value), 0)}>
        {#each layouts as [v, label] (v)}<option value={v}>{label}</option>{/each}
      </select></label>
    {#if rdp}
      {#each effects as [k, label] (k)}
        <label class="f"><span>{label}</span>
          <select value={tri(k)} onchange={(e) => setTri(k, e.currentTarget.value)}>
            <option value="">Follow the quality</option><option value="on">On</option><option value="off">Off</option>
          </select></label>
      {/each}
    {/if}
  </div>
  <span class="hint">Windows computers honor the effects; KDE's remote desktop streams its screen as it is. A desktop size chosen here stays when you resize the window.</span>
</details>

<style>
  .opts { border: 1px solid var(--border); border-radius: var(--radius); padding: 10px 14px; }
  summary { cursor: pointer; font-size: 13px; font-weight: 600; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 12px 14px; margin-top: 12px; }
  .f { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .f select { height: 40px; padding: 0 10px; border-radius: var(--radius); border: 1px solid var(--border-strong); background: var(--surface); color: var(--text); font-size: 14px; font-weight: 400; }
  .hint { display: block; margin-top: 10px; font-size: 12.5px; font-weight: 400; color: var(--text-3); }
</style>
