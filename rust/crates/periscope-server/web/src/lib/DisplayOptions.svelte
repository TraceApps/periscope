<!-- The picture and connection choices for a remote desktop, as the app's host
     settings have them: quality, text size, desktop size, keyboard layout and
     the desktop effects. Anything left on its first choice is left out, so
     the host's (or the server's) own choice applies. -->
<script>
  // [serverSize]: offer the server's own size (VNC), which is a choice for one
  // session: the host keeps a size, or the window's.
  let { value = $bindable({}), rdp = true, serverSize = false } = $props();

  const set = (key, v, empty) => {
    const next = { ...value };
    if (v === empty) delete next[key]; else next[key] = v;
    value = next;
  };
  const effects = [['wallpaper', 'Wallpaper'], ['animations', 'Animations'], ['visual_styles', 'Visual Styles'], ['font_smoothing', 'Font Smoothing']];
  const layouts = [[0, "The Computer's Own"], [0x0409, 'English (US)'], [0x0809, 'English (UK)'], [0x0407, 'German'], [0x0807, 'Swiss German'], [0x040c, 'French'],
    [0x040a, 'Spanish'], [0x0410, 'Italian'], [0x0816, 'Portuguese'], [0x041d, 'Swedish'], [0x0414, 'Norwegian'], [0x0406, 'Danish']];
  // The app's sizes, and one kept on the host that isn't among them.
  const PRESETS = ['1280x720', '1600x900', '1920x1080', '2560x1440', '3840x2160'];
  const sizes = $derived([
    ['', 'Follow the Window'],
    ...(serverSize && !rdp ? [['server', "Server's Own Size"]] : []),
    ...[...PRESETS, ...(value.size && value.size !== 'server' && !PRESETS.includes(value.size) ? [value.size] : [])].map((v) => [v, v.replace('x', ' × ')]),
  ]);
  const sizeHint = $derived(!value.size
    ? (rdp ? 'Sized to this window, and resized with it where the server allows. KDE hosts always use their own screen size.'
      : "Where the server allows it (a virtual desktop, such as TigerVNC's), the desktop is sized to this window and follows it. A real screen keeps its own size.")
    : value.size === 'server' ? 'The desktop stays the size the server has; the window scales it to fit.'
    : rdp ? 'Always this size; the window scales it to fit.'
    : 'Asked for this size where the server allows it (a virtual desktop); the window scales it to fit.');
  const tri = (k) => (value[k] === true ? 'on' : value[k] === false ? 'off' : '');
  const setTri = (k, v) => set(k, v === 'on' ? true : v === 'off' ? false : null, null);
</script>

<details class="opts">
  <summary>Display Options</summary>
  <div class="grid">
    <label class="f"><span>Quality</span>
      <select value={value.quality ?? 'balanced'} onchange={(e) => set('quality', e.currentTarget.value, 'balanced')}>
        <option value="auto">Automatic</option><option value="best">Best (Fast Network)</option><option value="balanced">Balanced</option><option value="bandwidth">Low Bandwidth</option>
      </select></label>
    <label class="f"><span>Desktop Size</span>
      <select value={value.size ?? ''} onchange={(e) => set('size', e.currentTarget.value, '')}>
        {#each sizes as [v, label] (v)}<option value={v}>{label}</option>{/each}
      </select><span class="sub">{sizeHint}</span></label>
    <label class="f"><span>Text Size on the Computer</span>
      <select value={value.scale ?? 0} onchange={(e) => set('scale', Number(e.currentTarget.value), 0)}>
        <option value={0}>The Computer's Own</option>{#each [100, 125, 150, 175, 200, 250, 300] as n (n)}<option value={n}>{n}%</option>{/each}
      </select></label>
    <label class="f"><span>Keyboard Layout</span>
      <select value={value.layout ?? 0} onchange={(e) => set('layout', Number(e.currentTarget.value), 0)}>
        {#each layouts as [v, label] (v)}<option value={v}>{label}</option>{/each}
      </select></label>
    {#if rdp}
      {#each effects as [k, label] (k)}
        <label class="f"><span>{label}</span>
          <select value={tri(k)} onchange={(e) => setTri(k, e.currentTarget.value)}>
            <option value="">Follow the Quality</option><option value="on">On</option><option value="off">Off</option>
          </select></label>
      {/each}
    {/if}
  </div>
  <span class="hint">{rdp ? "Windows computers honor the effects; KDE's remote desktop streams its screen as it is." : 'A virtual desktop takes the size chosen here; a real screen keeps its own.'}</span>
</details>

<details class="opts">
  <summary>Connection Options</summary>
  <div class="grid">
    {#if rdp}
      <label class="f"><span>Remote Desktop Gateway</span>
        <input value={value.gateway ?? ''} placeholder="gateway.example.com:443" autocapitalize="off" maxlength="255"
          oninput={(e) => set('gateway', e.currentTarget.value.trim(), '')}></label>
      <label class="f"><span>Gateway Username (If It Differs)</span>
        <input value={value.gateway_user ?? ''} autocapitalize="off" maxlength="255"
          oninput={(e) => set('gateway_user', e.currentTarget.value.trim(), '')}></label>
    {/if}
    {#if rdp}
      <label class="check"><input type="checkbox" checked={value.sound !== false} onchange={(e) => set('sound', e.currentTarget.checked, true)}> Play Sound</label>
      <label class="check"><input type="checkbox" checked={value.drive !== false} onchange={(e) => set('drive', e.currentTarget.checked, true)}> Shared Files</label>
      <label class="check"><input type="checkbox" checked={value.microphone === true} onchange={(e) => set('microphone', e.currentTarget.checked, false)}> Send Microphone <span class="sub">(when the computer asks for one)</span></label>
    {/if}
    <label class="check"><input type="checkbox" checked={value.view_only === true} onchange={(e) => set('view_only', e.currentTarget.checked, false)}> View Only <span class="sub">(your mouse, keyboard and clipboard are not sent)</span></label>
  </div>
  <span class="hint">Passwords, the gateway's included, are typed each time and never kept.</span>
</details>

<style>
  .opts { border: 1px solid var(--border); border-radius: var(--radius); padding: 10px 14px; }
  summary { cursor: pointer; font-size: 13px; font-weight: 600; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 12px 14px; margin-top: 12px; }
  .f { display: flex; flex-direction: column; gap: 6px; font-size: 13px; font-weight: 600; }
  .f select { height: 40px; padding: 0 10px; border-radius: var(--radius); border: 1px solid var(--border); background: var(--field); color: var(--text); font-size: 14px; font-weight: 400; }
  .f :is(input, select):focus { outline: 2px solid transparent; border-color: var(--accent); box-shadow: inset 0 0 0 0.5px var(--accent); }
  .f input { height: 40px; padding: 0 10px; border-radius: var(--radius); border: 1px solid var(--border); background: var(--field); color: var(--text); font-size: 14px; font-weight: 400; }
  .check { display: flex; gap: 8px; align-items: center; font-size: 14px; font-weight: 400; }
  .check .sub, .f .sub { color: var(--text-3); font-size: 12.5px; font-weight: 400; }
  .opts + .opts { margin-top: 10px; }
  .hint { display: block; margin-top: 10px; font-size: 12.5px; font-weight: 400; color: var(--text-3); }
</style>
