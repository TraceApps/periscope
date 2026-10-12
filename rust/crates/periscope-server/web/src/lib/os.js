// Which logo and brand color a system gets, by its os-release ID: the
// same as the app's (lib/features/hosts/ui/os_badge.dart), from Simple Icons.
const LOGOS = {
  'arch': ['archlinux', '#1793d1'],
  'archarm': ['archlinux', '#1793d1'],
  'ubuntu': ['ubuntu', '#e95420'],
  'kubuntu': ['kubuntu', '#0079c1'],
  'debian': ['debian', '#a81d33'],
  'fedora': ['fedora', '#51a2da'],
  'linuxmint': ['linuxmint', '#86be43'],
  'pop': ['popos', '#48b9c7'],
  'opensuse': ['opensuse', '#73ba25'],
  'opensuse-leap': ['opensuse', '#73ba25'],
  'opensuse-tumbleweed': ['opensuse', '#73ba25'],
  'opensuse-microos': ['opensuse', '#73ba25'],
  'manjaro': ['manjaro', '#35bfa4'],
  'manjaro-arm': ['manjaro', '#35bfa4'],
  'endeavouros': ['endeavouros', '#7f7fff'],
  'raspbian': ['raspberrypi', '#a22846'],
  'kali': ['kalilinux', '#557c94'],
  'gentoo': ['gentoo', '#54487a'],
  'nixos': ['nixos', '#5277c3'],
  'alpine': ['alpinelinux', '#0d597f'],
  'rhel': ['redhat', '#ee0000'],
  'centos': ['centos', '#262577'],
  'rocky': ['rockylinux', '#10b981'],
  'almalinux': ['almalinux', '#1a1a1a'],
  'elementary': ['elementary', '#64baff'],
  'zorin': ['zorin', '#15a6f0'],
  'deepin': ['deepin', '#007cff'],
  'void': ['voidlinux', '#478061'],
  'garuda': ['garudalinux', '#8839ef'],
  'cachyos': ['cachyos', '#00aa88'],
  'steamos': ['steam', '#1a1a1a'],
  'slackware': ['slackware', '#1a1a1a'],
  'unraid': ['unraid', '#f15a2c'],
  'unraid-os': ['unraid', '#f15a2c'],
  'truenas': ['truenas', '#0095d5'],
  'openwrt': ['openwrt', '#00b5e2'],
  'freebsd': ['freebsd', '#ab2b28'],
  'openbsd': ['openbsd', '#b8961f'],
  'macos': ['apple', '#1a1a1a'],
  'linux': ['linux', '#1a1a1a'],
  'turrisos': ['openwrt', '#00b5e2'],
  'asus': ['asus', '#1a1a1a'],
  'ubiquiti': ['ubiquiti', '#0559c9'],
  'mikrotik': ['mikrotik', '#293239'],
  'pfsense': ['pfsense', '#212121'],
  'opnsense': ['opnsense', '#e44a20'],
  'synology': ['synology', '#4a4a4a'],
  'qnap': ['qnap', '#0c2e82'],
  'tplink': ['tplink', '#2ba3b3'],
  'netgear': ['netgear', '#2c262d'],
  'linksys': ['linksys', '#1a1a1a'],
  'avm': ['avm', '#e2001a'],
  'gldotinet': ['gldotinet', '#636363'],
  'firewalla': ['firewalla', '#c8332d'],
  'cisco': ['cisco', '#1ba0d7'],
  'fortinet': ['fortinet', '#ee3124'],
  'huawei': ['huawei', '#e60012'],
  'xiaomi': ['xiaomi', '#ff6900'],
};

/** What a badge shows for [id] ("arch", "ubuntu", "windows", ...), as the
 *  app's OsBadge: a Simple Icons file in its brand color, Material's window
 *  for Windows (Simple Icons has no Microsoft logos), a router for DD-WRT,
 *  and for anything else Linux's penguin if the kernel says Linux, or a
 *  plain computer. { file, glyph, color } with one of file or glyph. */
export function osLogo(id, kernel) {
  // A phone being helped (Get Help).
  if (id === 'android') return { glyph: 'android', color: '#3ddc84' };
  if (id === 'windows') return { glyph: 'window', color: '#0078d4' };
  if (id === 'ddwrt') return { glyph: 'router', color: '#1a1a1a' };
  const known = LOGOS[id];
  if (known) return { file: known[0], color: known[1] };
  if ((kernel ?? '').startsWith('Linux')) return { file: 'linux', color: '#1a1a1a' };
  return { glyph: 'computer', color: 'rgb(0 0 0 / 0.87)' };
}

/** A system's name with its version, once: "Ubuntu 24.04.3 LTS" (whose
 *  name already says 24.04), "Arch Linux", "Debian GNU/Linux 12". */
export function systemName(about) {
  const name = about?.name?.trim() ?? '';
  const version = about?.version?.trim() ?? '';
  if (!version || name.includes(version)) return name;
  return [name, version].filter(Boolean).join(' ');
}
