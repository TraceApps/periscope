// The install command for a computer, by its platform and who it's for, from
// an install link or deploy key's URL. The app builds the same
// (lib/features/server/manage/install_command.dart).
import { t } from './i18n.js';

/** "windows" or "linux", for the browser this page is open in (Windows otherwise). */
export function detectPlatform(ua = navigator.userAgent) {
  return /Linux|X11|CrOS/.test(ua) && !/Android/.test(ua) ? 'linux' : 'windows';
}

/** Who a platform's install is for unless chosen: Windows the whole computer
 *  (the service), Linux the person (its service doesn't do everything yet). */
export function defaultFor(platform) {
  return platform === 'windows' ? 'computer' : 'me';
}

/** The command to paste: PowerShell on Windows, a terminal on Linux. */
export function installCommand(url, platform, who) {
  if (platform === 'windows') return `irm ${url}/install${who === 'me' ? '-user' : ''}.ps1 | iex`;
  return `curl -fsSL ${url}/install${who === 'computer' ? '-service' : ''}.sh | sh`;
}

/** What each choice means, in a sentence. */
export function installMeaning(platform, who) {
  if (platform === 'windows') {
    return who === 'computer' ? t('installWindowsComputer') : t('installWindowsMe');
  }
  return who === 'computer' ? t('installLinuxComputer') : t('installLinuxMe');
}

/** Where the command goes. */
export function installWhere(platform) {
  return platform === 'windows' ? t('installWhereWindows') : t('installWhereLinux');
}
