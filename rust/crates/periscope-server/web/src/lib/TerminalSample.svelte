<!-- A few lines in a terminal's colors, to choose them by, as the app's
     TerminalSample (terminal_themes.dart): the same lines. -->
<script>
  let { theme, size = 12, selected = false } = $props();
</script>

<pre class="sample" class:selected style:--cursor={theme.cursor} style:background={theme.background} style:color={theme.foreground} style:font-size="{size}px"
  aria-hidden="true"><span style:color={theme.green}>sam@server</span>:<span style:color={theme.blue}>~</span>$ ls
<span style:color={theme.blue}>docker  </span>notes.md  <span style:color={theme.green}>run.sh</span>
<span style:color={theme.red}>error </span><span style:color={theme.yellow}>warn </span><span style:color={theme.cyan}>info </span><span style:color={theme.brightGreen}>ok</span></pre>

<style>
  .sample { margin: 0; padding: 10px 12px; border-radius: var(--r-md); border: 2px solid transparent; font-family: 'JetBrains Mono', ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    line-height: 1.35; white-space: pre; overflow: hidden; }
  /* Chosen: in the scheme's cursor color, as the app's sample. */
  .sample.selected { border-color: var(--cursor, var(--accent)); }
</style>
