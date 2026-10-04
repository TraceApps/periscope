// The install command for a computer, by its platform and who it's for, from
// an install link or deploy key's URL. The app builds the same
// (lib/features/server/manage/install_command.dart).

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
    return who === 'computer'
      ? 'From startup, at the sign-in and lock screens and admin prompts. Windows asks for an administrator’s approval once; without it, it installs for you only.'
      : 'Only while you’re signed in, with no sign-in screen, lock screen or admin prompts. No administrator needed; upgrade it later from its page.';
  }
  return who === 'computer'
    ? 'From startup, at the sign-in screen and for every account. Asks for your password (sudo). Not yet: the clipboard, and Wayland is read from the graphics card.'
    : 'Starts with your desktop and shares it (your desktop asks once). No sign-in or lock screen; upgrade later at the computer.';
}

/** Where the command goes. */
export function installWhere(platform) {
  return platform === 'windows' ? 'Paste it into Windows PowerShell.' : 'Paste it into a terminal.';
}
