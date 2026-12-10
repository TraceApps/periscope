// The icon for each kind of computer, the app's (kindIcon in host_card.dart):
// the Computers page's cards and the Files page draw from this one table.
export const KIND_ICONS = { agent: 'periscope-mark', ssh: 'terminal-window', sftp: 'folders', rdp: 'desktop-tower', vnc: 'monitor-play' };

// Whether a saved host is reached over SSH on its own port (SSH and SFTP,
// the app's Protocol.overSsh); a desktop's files go over SSH on port 22.
export const overSsh = (h) => h?.protocol === 'ssh' || h?.protocol === 'sftp';
