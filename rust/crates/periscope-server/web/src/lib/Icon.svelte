<!-- Line icons, drawn in the text's color, after the app's Material ones.
     All strokes (a favorite's star is filled as well, to tell it from the
     outline). -->
<script>
  let { name, size = 20 } = $props();
</script>

<svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"
  stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
  {#if name === 'devices'}
    <rect x="3" y="4" width="18" height="12" rx="2" /><path d="M8 20h8M12 16v4" />
  {:else if name === 'desktop'}
    <rect x="3" y="4" width="18" height="12" rx="2" /><path d="M10 16v4M14 16v4M7.5 20h9" />
  {:else if name === 'people'}
    <circle cx="9" cy="8" r="3.5" /><path d="M2.5 20a6.5 6.5 0 0 1 13 0" /><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18 14a6.5 6.5 0 0 1 3.5 6" />
  {:else if name === 'invite'}
    <circle cx="9" cy="8" r="3.5" /><path d="M2.5 20a6.5 6.5 0 0 1 11-4.7M19 14v6M16 17h6" />
  {:else if name === 'deploy' || name === 'upload'}
    <path d="M12 15V4M7 8.5l5-5 5 5" /><path d="M4 14v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4" />
  {:else if name === 'gamepad'}
    <path d="M7 7h10a4 4 0 0 1 4 4.5l-.6 4.2a2.5 2.5 0 0 1-4.3 1.3L14 15h-4l-2.1 2a2.5 2.5 0 0 1-4.3-1.3L3 11.5A4 4 0 0 1 7 7z" /><path d="M8 9.8v3.4M6.3 11.5h3.4" /><circle cx="15.5" cy="10.5" r=".5" /><circle cx="17.2" cy="12.4" r=".5" />
  {:else if name === 'download'}
    <path d="M12 4v11M7 10.5l5 5 5-5M5 20h14" />
  {:else if name === 'upload-file'}
    <path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8l-5-5z" /><path d="M14 3v5h5M12 17.5v-6M9.5 14l2.5-2.5 2.5 2.5" />
  {:else if name === 'sessions'}
    <path d="M12 3.5l8.5 4.75L12 13 3.5 8.25 12 3.5z" /><path d="M3.5 12.5L12 17.25l8.5-4.75" /><path d="M3.5 16.5L12 21.25l8.5-4.75" />
  {:else if name === 'activity'}
    <path d="M3.5 12a8.5 8.5 0 1 0 2.5-6" /><path d="M3.5 3.5V8H8" /><path d="M12 7.5V12l3 2" />
  {:else if name === 'chart'}
    <path d="M3 17l6-6 4 4 8-8" /><path d="M15 7h6v6" />
  {:else if name === 'settings'}
    <path d="M10.3 3.2a1.8 1.8 0 0 1 3.4 0l.3.9a1.8 1.8 0 0 0 2.5 1l.9-.4a1.8 1.8 0 0 1 2.4 2.4l-.4.9a1.8 1.8 0 0 0 1 2.5l.9.3a1.8 1.8 0 0 1 0 3.4l-.9.3a1.8 1.8 0 0 0-1 2.5l.4.9a1.8 1.8 0 0 1-2.4 2.4l-.9-.4a1.8 1.8 0 0 0-2.5 1l-.3.9a1.8 1.8 0 0 1-3.4 0l-.3-.9a1.8 1.8 0 0 0-2.5-1l-.9.4a1.8 1.8 0 0 1-2.4-2.4l.4-.9a1.8 1.8 0 0 0-1-2.5l-.9-.3a1.8 1.8 0 0 1 0-3.4l.9-.3a1.8 1.8 0 0 0 1-2.5l-.4-.9a1.8 1.8 0 0 1 2.4-2.4l.9.4a1.8 1.8 0 0 0 2.5-1l.3-.9z" />
    <circle cx="12" cy="12" r="3" />
  {:else if name === 'terminal'}
    <rect x="3" y="4" width="18" height="16" rx="2" /><path d="M7 9l3 3-3 3M12.5 15H17" />
  {:else if name === 'screen-share'}
    <rect x="3" y="4" width="18" height="12" rx="2" /><path d="M2 20h20" /><path d="M9 13v-.5A3.5 3.5 0 0 1 12.5 9H15M13 7l2 2-2 2" />
  {:else if name === 'folder-copy'}
    <path d="M7 6.5A1.5 1.5 0 0 1 8.5 5h3l1.5 2h6A1.5 1.5 0 0 1 20.5 8.5v7a1.5 1.5 0 0 1-1.5 1.5H8.5A1.5 1.5 0 0 1 7 15.5v-9z" />
    <path d="M3.5 9v9a2 2 0 0 0 2 2H17" />
  {:else if name === 'cast-connected'}
    <path d="M3 8V6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6" /><path d="M3 12a8 8 0 0 1 8 8M3 16a4 4 0 0 1 4 4M3 20h.01" />
  {:else if name === 'menu'}
    <path d="M4 6h16M4 12h16M4 18h16" />
  {:else if name === 'menu-open'}
    <path d="M4 6h11M4 12h8M4 18h11" /><path d="M20 8l-4 4 4 4" />
  {:else if name === 'back'}
    <path d="M19 12H5M11 6l-6 6 6 6" />
  {:else if name === 'edit'}
    <path d="M4 20h4L19 9l-4-4L4 16v4z" /><path d="M13.5 6.5l4 4" />
  {:else if name === 'plus'}
    <path d="M12 5v14M5 12h14" />
  {:else if name === 'search'}
    <circle cx="11" cy="11" r="7" /><path d="M20 20l-3.5-3.5" />
  {:else if name === 'logout'}
    <path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3" /><path d="M10 17l-5-5 5-5M5 12h11" />
  {:else if name === 'shield-off'}
    <path d="M12 3l7 3v5.5c0 4.2-2.9 8-7 9.5-4.1-1.5-7-5.3-7-9.5V6l7-3z" /><path d="M4 4l16 16" />
  {:else if name === 'close'}
    <path d="M6 6l12 12M18 6L6 18" />
  {:else if name === 'check'}
    <path d="M5 12.5l4.5 4.5L19 7.5" />
  {:else if name === 'link'}
    <path d="M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1" /><path d="M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1" />
  {:else if name === 'link-off'}
    <path d="M13.5 6.1l.5-.5a4.5 4.5 0 0 1 6.4 6.4l-1.6 1.6M10.5 17.9l-.5.5a4.5 4.5 0 0 1-6.4-6.4l1.6-1.6" /><path d="M9 15l1.5-1.5M15 9l-1.5 1.5" /><path d="M3 3l18 18" />
  {:else if name === 'eye' || name === 'eye-view'}
    <path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z" /><circle cx="12" cy="12" r="3" />
  {:else if name === 'eye-off'}
    <path d="M10.6 5.1A10 10 0 0 1 12 5c6.5 0 10 7 10 7a17 17 0 0 1-2.6 3.5M6.6 6.6C3.7 8.4 2 12 2 12s3.5 7 10 7c1.9 0 3.5-.6 4.9-1.4" />
    <path d="M9.9 9.9a3 3 0 0 0 4.2 4.2M3 3l18 18" />
  {:else if name === 'key'}
    <circle cx="8" cy="15" r="4" /><path d="M10.8 12.2L20 3M16 7l3 3M14 9l2 2" />
  {:else if name === 'share'}
    <circle cx="18" cy="5" r="2.5" /><circle cx="6" cy="12" r="2.5" /><circle cx="18" cy="19" r="2.5" /><path d="M8.3 13.2l7.4 4.6M15.7 6.2l-7.4 4.6" />
  {:else if name === 'user'}
    <circle cx="12" cy="8" r="4" /><path d="M4 21a8 8 0 0 1 16 0" />
  {:else if name === 'trash'}
    <path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3" />
  {:else if name === 'power'}
    <path d="M12 3v9M7.5 6.5a7 7 0 1 0 9 0" />
  {:else if name === 'bolt'}
    <path d="M13 2.5L4.5 13.5H11l-1 8 8.5-11H12l1-8z" />
  {:else if name === 'router'}
    <rect x="3" y="13" width="18" height="7" rx="2" /><path d="M7 16.5h.01M10.5 16.5h.01M16 13V9" /><path d="M13 7.2a4.2 4.2 0 0 1 6 0M10.6 4.8a7.6 7.6 0 0 1 10.8 0" />
  {:else if name === 'star'}
    <path d="M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9L12 3.5z" fill="currentColor" />
  {:else if name === 'star-outline'}
    <path d="M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8L12 16.9l-5.2 2.7 1-5.8-4.3-4.1 5.9-.9L12 3.5z" />
  {:else if name === 'tag'}
    <path d="M3 12.2V4.5A1.5 1.5 0 0 1 4.5 3h7.7a1.5 1.5 0 0 1 1.06.44l7.3 7.3a1.5 1.5 0 0 1 0 2.12l-7.7 7.7a1.5 1.5 0 0 1-2.12 0l-7.3-7.3A1.5 1.5 0 0 1 3 12.2z" />
    <circle cx="7.5" cy="7.5" r="1.3" />
  {:else if name === 'notes'}
    <rect x="4" y="3" width="16" height="18" rx="2" /><path d="M8 8h8M8 12h8M8 16h5" />
  {:else if name === 'copy'}
    <rect x="8.5" y="8.5" width="12" height="12.5" rx="2" /><path d="M15.5 8.5V5a2 2 0 0 0-2-2H5.5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h3" />
  {:else if name === 'refresh'}
    <path d="M20.5 12a8.5 8.5 0 1 1-2.5-6" /><path d="M20.5 3.5V8H16" />
  {:else if name === 'undo'}
    <path d="M9 14L4 9l5-5" /><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11" />
  {:else if name === 'warning'}
    <path d="M10.3 4.3a2 2 0 0 1 3.4 0l7.6 13.2a2 2 0 0 1-1.7 3H4.4a2 2 0 0 1-1.7-3l7.6-13.2z" /><path d="M12 9.5v4.5M12 17.2h.01" />
  {:else if name === 'error'}
    <circle cx="12" cy="12" r="9" /><path d="M12 7.5V13M12 16.5h.01" />
  {:else if name === 'success'}
    <circle cx="12" cy="12" r="9" /><path d="M8 12.3l2.8 2.8L16.2 9.6" />
  {:else if name === 'bell'}
    <path d="M6 9a6 6 0 0 1 12 0c0 6 2.5 8 2.5 8h-17S6 15 6 9z" /><path d="M10.3 20.5a2 2 0 0 0 3.4 0" />
  {:else if name === 'cloud-off'}
    <path d="M8.5 6.4A6 6 0 0 1 18 10a4 4 0 0 1 3 6.3M17 19H7a5 5 0 0 1-2.1-9.5" /><path d="M3 3l18 18" />
  {:else if name === 'folder'}
    <path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z" />
  {:else if name === 'folder-plus'}
    <path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z" /><path d="M12 10.5v5.5M9.25 13.25h5.5" />
  {:else if name === 'pip'}
    <rect x="3" y="5" width="18" height="14" rx="2" /><rect x="12" y="11.5" width="6.5" height="5" rx="1" />
  {:else if name === 'fullscreen'}
    <path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5" />
  {:else if name === 'fullscreen-exit'}
    <path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5" />
  {:else if name === 'keyboard'}
    <rect x="2.5" y="6" width="19" height="12" rx="2" /><path d="M6 10h.01M10 10h.01M14 10h.01M18 10h.01M6 14h.01M18 14h.01M9 14h6" />
  {:else if name === 'keyboard-hide'}
    <rect x="2.5" y="3" width="19" height="11" rx="2" /><path d="M6 7h.01M10 7h.01M14 7h.01M18 7h.01M8.5 10.5h7M9 18l3 3 3-3" />
  {:else if name === 'command'}
    <path d="M15 6v12a3 3 0 1 0 3-3H6a3 3 0 1 0 3 3V6a3 3 0 1 0-3 3h12a3 3 0 1 0-3-3" />
  {:else if name === 'fit-screen'}
    <rect x="3" y="5" width="18" height="14" rx="2" /><path d="M7 11.5V9h2.5M17 12.5V15h-2.5" />
  {:else if name === 'zoom-in-map'}
    <path d="M4 4l5 5M9 5.5V9H5.5M20 4l-5 5M15 5.5V9h3.5M4 20l5-5M5.5 15H9v3.5M20 20l-5-5M18.5 15H15v3.5" />
  {:else if name === 'more'}
    <circle cx="12" cy="5" r="1.3" /><circle cx="12" cy="12" r="1.3" /><circle cx="12" cy="19" r="1.3" />
  {:else if name === 'touch'}
    <path d="M9 11V5.5a1.5 1.5 0 0 1 3 0V11M12 10.5V9a1.5 1.5 0 0 1 3 0v2M15 11a1.5 1.5 0 0 1 3 0v4.5a6 6 0 0 1-6 6h-.5a6 6 0 0 1-5-2.7L4 15l1.3-1.2a1.4 1.4 0 0 1 2 .2L9 15.5" />
  {:else if name === 'mouse'}
    <rect x="6.5" y="3" width="11" height="18" rx="5.5" /><path d="M12 7v4" />
  {:else if name === 'camera'}
    <path d="M4 8h3l1.5-2.5h7L17 8h3a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9a1 1 0 0 1 1-1z" /><circle cx="12" cy="13" r="3.5" />
  {:else if name === 'info'}
    <circle cx="12" cy="12" r="9" /><path d="M12 11v6M12 7.5h.01" />
  {:else if name === 'volume'}
    <path d="M4 10v4h3.5L12 18V6L7.5 10H4z" /><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11" />
  {:else if name === 'volume-off'}
    <path d="M4 10v4h3.5L12 18V6L7.5 10H4z" /><path d="M16 9.5l5 5M21 9.5l-5 5" />
  {:else if name === 'mic'}
    <rect x="9" y="3" width="6" height="11" rx="3" /><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21M9 21h6" />
  {:else if name === 'mic-off'}
    <path d="M15 10V6a3 3 0 0 0-5.6-1.5M9 9v2a3 3 0 0 0 5 2.2" /><path d="M5.5 11a6.5 6.5 0 0 0 10.9 4.8M18.5 11a6.5 6.5 0 0 1-.5 2.5M12 17.5V21M9 21h6" />
    <path d="M3 3l18 18" />
  {:else if name === 'timer-off'}
    <path d="M10 2.5h4M12 8v3M7.2 7.4A8 8 0 0 0 18.6 18.6M9.4 5.4A8 8 0 0 1 20 14M3 3l18 18" />
  {:else if name === 'clipboard'}
    <rect x="5" y="4.5" width="14" height="16.5" rx="2" /><path d="M9 4.5V3.5h6v1M8.5 11h7M8.5 15h5" />
  {:else if name === 'sort'}
    <path d="M4 7h16M7 12h10M10 17h4" />
  {:else if name === 'chevron-down'}
    <path d="M6 9l6 6 6-6" />
  {:else if name === 'more-horiz'}
    <circle cx="5" cy="12" r="1.3" /><circle cx="12" cy="12" r="1.3" /><circle cx="19" cy="12" r="1.3" />
  {:else if name === 'keyboard-alt'}
    <rect x="2" y="4.5" width="20" height="15" rx="2" /><path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 16h8" />
  {:else if name === 'content-paste-go'}
    <path d="M9 4.5H6.5a2 2 0 0 0-2 2V19a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-5" /><path d="M9 3h4.5v3H9z" /><path d="M14.5 10H21M18.5 7.5L21 10l-2.5 2.5" />
  {:else if name === 'folder-open'}
    <path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z" /><path d="M3 10.5h18" />
  {:else if name === 'folder-shared'}
    <path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z" /><circle cx="15" cy="11.5" r="1.8" /><path d="M11.75 16.5a3.25 3.25 0 0 1 6.5 0" />
  {:else if name === 'article'}
    <rect x="4" y="4" width="16" height="16" rx="2" /><path d="M8 8.5h6M8 12h8M8 15.5h8" />
  {:else if name === 'videocam'}
    <rect x="3" y="6.5" width="13" height="11" rx="1.5" /><path d="M16 10.5l5-3.5v10l-5-3.5" />
  {:else if name === 'stop'}
    <rect x="6" y="6" width="12" height="12" rx="1" />
  {:else if name === 'insights'}
    <path d="M3.5 17.5l5-5 4 4 7.5-7.5" /><circle cx="3.5" cy="17.5" r="1.2" /><circle cx="8.5" cy="12.5" r="1.2" /><circle cx="12.5" cy="16.5" r="1.2" /><circle cx="20" cy="9" r="1.2" />
    <path d="M15.5 3l.7 1.6 1.6.7-1.6.7-.7 1.6-.7-1.6-1.6-.7 1.6-.7z" />
  {:else if name === 'center-focus'}
    <path d="M4 8.5V5a1 1 0 0 1 1-1h3.5M15.5 4H19a1 1 0 0 1 1 1v3.5M20 15.5V19a1 1 0 0 1-1 1h-3.5M8.5 20H5a1 1 0 0 1-1-1v-3.5" /><circle cx="12" cy="12" r="3.5" />
  {:else if name === 'bedtime'}
    <path d="M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z" />
  {:else if name === 'restart'}
    <path d="M5 13a7 7 0 1 0 2.3-5.2" /><path d="M7 3.5V8h4.5" />
  {:else if name === 'settings-power'}
    <path d="M12 2.5v7M8 5.5a6 6 0 1 0 8 0" /><path d="M8 21h.01M12 21h.01M16 21h.01" />
  {/if}
</svg>
