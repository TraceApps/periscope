<!-- The periscope reaching for a computer while a session connects: its sonar
     pings out over water drifting left. Matches the browser viewer's #stateMark
     and the app's connecting PeriscopeMark, so connecting reads the same
     everywhere. Static everywhere else the mark appears; only this one moves. -->
<svg class="mark" viewBox="0 0 100 100" aria-hidden="true">
  <defs>
    <clipPath id="cmFrame"><rect x="0" y="0" width="100" height="100" /></clipPath>
    <linearGradient id="cmWater" gradientUnits="userSpaceOnUse" x1="0" y1="71" x2="0" y2="118">
      <stop offset="0" stop-color="var(--accent)" stop-opacity="0.18" />
      <stop offset="1" stop-color="var(--accent)" stop-opacity="0" />
    </linearGradient>
  </defs>
  <g clip-path="url(#cmFrame)">
    <g class="layer back"><path class="wline" stroke-width="3.8" opacity="0.4" d="M-108,83 Q-99,76 -90,83 Q-81,90 -72,83 Q-63,76 -54,83 Q-45,90 -36,83 Q-27,76 -18,83 Q-9,90 0,83 Q9,76 18,83 Q27,90 36,83 Q45,76 54,83 Q63,90 72,83 Q81,76 90,83 Q99,90 108,83 Q117,76 126,83 Q135,90 144,83 Q153,76 162,83 Q171,90 180,83" /></g>
    <g class="layer front">
      <path fill="url(#cmWater)" d="M-84,80 Q-77,71 -70,80 Q-63,89 -56,80 Q-49,71 -42,80 Q-35,89 -28,80 Q-21,71 -14,80 Q-7,89 0,80 Q7,71 14,80 Q21,89 28,80 Q35,71 42,80 Q49,89 56,80 Q63,71 70,80 Q77,89 84,80 Q91,71 98,80 Q105,89 112,80 Q119,71 126,80 Q133,89 140,80 Q147,71 154,80 Q161,89 168,80 L168,118 L-84,118 Z" />
      <path class="wline" stroke-width="5" opacity="0.9" d="M-84,80 Q-77,71 -70,80 Q-63,89 -56,80 Q-49,71 -42,80 Q-35,89 -28,80 Q-21,71 -14,80 Q-7,89 0,80 Q7,71 14,80 Q21,89 28,80 Q35,71 42,80 Q49,89 56,80 Q63,71 70,80 Q77,89 84,80 Q91,71 98,80 Q105,89 112,80 Q119,71 126,80 Q133,89 140,80 Q147,71 154,80 Q161,89 168,80" />
    </g>
  </g>
  <path class="pbody" d="M33,75 L33,43 Q33,31 45,31 L51,31" />
  <path class="peye" fill-rule="evenodd" d="M50,21 L58,21 A6,6 0 0 1 64,27 L64,35 A6,6 0 0 1 58,41 L50,41 A6,6 0 0 1 44,35 L44,27 A6,6 0 0 1 50,21 Z M57,26.4 A4.6,4.6 0 1 0 57,35.6 A4.6,4.6 0 1 0 57,26.4 Z" />
  <path class="ping" d="M68.9,21.87 A15,15 0 0 1 68.9,40.13" />
  <path class="ping p2" d="M68.9,21.87 A15,15 0 0 1 68.9,40.13" />
  <path class="ping p3" d="M68.9,21.87 A15,15 0 0 1 68.9,40.13" />
</svg>

<style>
  .mark { width: 112px; height: 112px; overflow: visible; }
  .pbody { fill: none; stroke: var(--accent); stroke-width: 9; stroke-linecap: round; stroke-linejoin: round; }
  .peye { fill: var(--accent); stroke: none; }
  .wline { fill: none; stroke: var(--accent); stroke-linecap: round; stroke-linejoin: round; }
  .layer { animation: cmDrift 8s linear infinite; will-change: transform; }
  .layer.back { --p: 36px; animation-duration: 11s; }
  .layer.front { --p: 28px; }
  @keyframes cmDrift { to { transform: translateX(calc(var(--p) * -1)); } }
  /* Scaled about the lens's center (57, 31), as the app's arcs grow round
     it; a stroke of 5 of the mark's 100 units whatever the ring's size, as
     the app paints it (5.6px at 112). */
  .ping { fill: none; stroke: var(--accent); stroke-width: 5.6; stroke-linecap: round; vector-effect: non-scaling-stroke;
    transform-box: view-box; transform-origin: 57px 31px; animation: cmPing 3s linear infinite; }
  .ping.p2 { animation-delay: -1s; }
  .ping.p3 { animation-delay: -2s; }
  @keyframes cmPing { 0% { transform: scale(0.5); opacity: 0; } 10% { opacity: 0.95; } 70% { opacity: 0.5; } 100% { transform: scale(3); opacity: 0; } }
  /* Less motion (the browser's or Settings' Reduce Motion): the water holds
     still and the pings go at half speed, still a third of the way apart. */
  @media (prefers-reduced-motion: reduce) {
    .layer { animation: none; }
    .ping { animation-duration: 6s; }
    .ping.p2 { animation-delay: -2s; }
    .ping.p3 { animation-delay: -4s; }
  }
  :global(:root[data-calm]) .ping { animation: cmPing 6s linear infinite !important; }
  :global(:root[data-calm]) .ping.p2 { animation-delay: -2s !important; }
  :global(:root[data-calm]) .ping.p3 { animation-delay: -4s !important; }
</style>
