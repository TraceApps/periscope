// Blocks side by side in balanced columns, as the app's BalancedColumns
// (lib/core/widgets/adaptive.dart): as many columns of at least [min] pixels
// as fit (up to [max]), each block, in order, at the foot of the shortest
// column, and a block marked data-full across every column below the rest.
// One column on a phone. So a wide window shows more at once, rather than
// one column lost to one side or rows stretched from edge to edge.

/** How many columns [width] fits, as the app's columnsFor. */
export function columnsFor(width, { min = 460, max = 4, gap = 24 } = {}) {
  return Math.min(max, Math.max(1, Math.floor((width + gap) / (min + gap))));
}

/** Where each block goes: [blocks] as { height, full }, laid in [width].
 *  Their { left, top, width }, and how tall it all is. */
export function place(blocks, width, { min = 460, max = 4, gap = 24, run = gap } = {}) {
  const count = columnsFor(width, { min, max, gap });
  const column = (width - (count - 1) * gap) / count;
  const tops = new Array(count).fill(0);
  const at = blocks.map((b) => {
    if (b.full) {
      const top = Math.max(...tops);
      tops.fill(top + b.height + run);
      return { left: 0, top, width };
    }
    let shortest = 0;
    for (let i = 1; i < count; i++) if (tops[i] < tops[shortest] - 0.5) shortest = i;
    const top = tops[shortest];
    tops[shortest] = top + b.height + run;
    return { left: shortest * (column + gap), top, width: column };
  });
  return { at, height: blocks.length ? Math.max(...tops) - run : 0, count };
}

/** The same on a page's blocks (a Svelte action): laid out again as the
 *  page or any block changes size. */
export function balanced(node, options = {}) {
  let opts = options;
  let frame = 0;
  const children = () => [...node.children];
  const reset = () => {
    node.style.position = node.style.height = '';
    for (const c of children()) c.style.position = c.style.left = c.style.top = c.style.width = '';
  };
  const layout = () => {
    const width = node.clientWidth;
    const blocks = children();
    if (columnsFor(width, opts) < 2) return reset();
    // Each at its column's width first, then measured.
    const count = columnsFor(width, opts);
    const gap = opts.gap ?? 24;
    const column = (width - (count - 1) * gap) / count;
    for (const c of blocks) {
      c.style.position = 'absolute';
      c.style.width = `${c.hasAttribute('data-full') ? width : column}px`;
    }
    const { at, height } = place(blocks.map((c) => ({ height: c.offsetHeight, full: c.hasAttribute('data-full') })), width, opts);
    node.style.position = 'relative';
    node.style.height = `${height}px`;
    blocks.forEach((c, i) => {
      c.style.left = `${at[i].left}px`;
      c.style.top = `${at[i].top}px`;
      c.style.width = `${at[i].width}px`;
    });
  };
  const soon = () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(layout);
  };
  const sizes = new ResizeObserver(soon);
  const watch = () => {
    sizes.disconnect();
    sizes.observe(node);
    for (const c of children()) sizes.observe(c);
    soon();
  };
  const added = new MutationObserver(watch);
  added.observe(node, { childList: true });
  watch();
  return {
    update(next) {
      opts = next ?? {};
      soon();
    },
    destroy() {
      cancelAnimationFrame(frame);
      sizes.disconnect();
      added.disconnect();
      reset();
    },
  };
}
