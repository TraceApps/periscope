<!-- A computer's response times, the last hour (one per server ping), as a
     line: the app draws the same (ResponseChart in about_facts_view.dart).
     A ping never answered is a mark in the danger color at the foot. -->
<script>
  let { samples } = $props();
  const width = 220, height = 36;

  const shape = $derived.by(() => {
    const got = samples.map(([, ms]) => ms).filter((ms) => ms != null);
    const top = Math.max(10, ...got) * 1.15;
    const step = samples.length > 1 ? width / (samples.length - 1) : 0;
    const y = (ms) => height - 2 - (ms / top) * (height - 4);
    let line = '';
    let pen = false;
    const lost = [];
    samples.forEach(([, ms], i) => {
      const x = (i * step).toFixed(1);
      if (ms == null) {
        lost.push(x);
        pen = false;
      } else {
        line += `${pen ? 'L' : 'M'}${x},${y(ms).toFixed(1)} `;
        pen = true;
      }
    });
    return { line, lost };
  });
</script>

<svg class="chart" viewBox="0 0 {width} {height}" width={width} height={height} aria-hidden="true" preserveAspectRatio="none">
  <path d={shape.line} />
  {#each shape.lost as x (x)}<rect x={x - 1} y={height - 6} width="2" height="6" />{/each}
</svg>

<style>
  .chart { display: block; max-width: 100%; overflow: visible; }
  path { fill: none; stroke: var(--online); stroke-width: 1.5; stroke-linejoin: round; stroke-linecap: round; vector-effect: non-scaling-stroke; }
  rect { fill: var(--danger); }
</style>
