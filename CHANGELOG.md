# Changelog

## [Unreleased]

### Fixed

- **A computer's notes that didn't save stay in their dialog,** in the app and the web console on a phone: the dialog closed whatever happened, losing the notes typed. It now stays open with why, and closes once they're saved.
- **Account keeps the name or email you're typing,** in the app on a wide window: anything that reloaded the page (another save, Try Again) put the saved value back over it.
- **A page opened beside the sidebar stays open when the window narrows,** in the app: folding a foldable or making a window narrower than the sidebar's width closed it. It now stays as it was, over everything as on a phone, and the tabs come back once it's closed.
- **Computers and a computer's page wait under a dialog again** on a wide window, in the app: with pages beside the sidebar, their checks went on behind an open dialog.
- **Add This Computer belongs to the account it was made for,** in the app: after signing out, or into another account or server, Computers no longer keeps showing the old install command and asking after its link every 2 s. It also stops asking while the app is in the background or another place is showing (in the web console, while the tab is hidden), and starts again on coming back.
- **"Continue here?" in an app session can be dismissed:** the notice offering a computer handed over through Periscope Help stays up to an hour, and now has an X, as the browser viewer's card does.
- **A tablet keyboard cover's touchpad clicks where its pointer is,** in the app: a touchpad (such as Samsung's Book Cover Keyboard) or mouse that Android reports as a finger used to click where the trackpad cursor was, so a click only worked after dragging a finger to the spot first, and its right button did nothing. It now points, clicks (left, right and middle) and scrolls as a mouse. In the browser viewer and the web desktop page, the computer's pointer now follows such a touchpad between clicks, where Chrome on Android says it's touch.

### Changed

- **Every page looks and works the same way,** in the app and the web console: one header (title, a line about the page, its main buttons on the right, icons on a phone), loading, error with Try Again and empty states on every list, the label above every field, an X on dialogs, choices of a few as pills that scroll sideways when they don't fit, and messages bottom left with an X (errors marked and kept longer). On a wide window the app's sidebar starts open and pages opened from it keep it, with the way back above the title; Add is a dialog on a desktop; the You tab shows your picture; the web console drops the phone's top bar and opens the host editor full screen on a phone.
- **Files look and work the same everywhere,** in the app, the web console and the browser viewer: columns for Name, Size and Modified that sort (Sort on a phone, kept for next time), the size and age under each name on a phone, a path whose steps open (Windows drives too), an icon for each kind of file and for linked folders, menus with icons and Delete set apart, a bar while a folder loads, Try Again when one won't open, a dashed outline to drop on, and Transfers docked at the bottom. A failed rename, delete or new folder says why. On a web phone the browser fills the page. Shared Files in a session asks before Delete, shows files on their way as the file browser's Transfers, and the web console's gets Save a Copy and Refresh. The Files tab is one readable list in the app as on the web.
- **Account, Settings and sign-in look and work the same in the app and the web console:** Account reads in one order (who you are, with Admin or Member beside your name; Sign-In; Signed-In Devices, the five most recent with Show All; Your Data, with synced connections and Wake Routers, which now live there on both sides). On a phone name, email and password are rows that open their form; wider, the forms sit in their cards with Save. The app's "Show Your Hosts in the Web Console?" is a card at the top of Account instead of a dialog, and the web console asks before Delete from the Server. The web console's Settings get the app's section list with search on a wide window, a Wake section with Confirm Before Waking, and the theme as three pictures; Pure Black is only offered while the theme is dark, in the app too. Sign-in has the full-width Sign In, a ruled "or" and the error above it in the app, a spinner and Sign In off until both fields are filled on the web, and the app names the server once it answers. Help Someone's code box, Or Send a Link and waiting line look the same on both.
- **The admin pages look and work the same in the app and the web console:** People is a table on a wide window (Person, Role, Computers, Last Active) with the role beside each name on a phone, and an invite's role is picked from two cards that say what each can do; a person's page has their picture and role by the name, a facts card, their computers with Online, Asleep or Offline, and on a wide window two columns. Sessions shows each computer's system, labeled Disconnect and End Session buttons, and keeps the list when a refresh fails. Activity is one column with Load More under it, and the search and filters share one row on a wide window. Deploy shows builds as tiles, each computer as "Version unknown, offline" rather than a row of question marks, and a key's group can be 40 characters on both. **Server** is a row of tabs on a wide window in the app too, opening on Overview at full width, and a list of pages on a phone in the web console too (its tabs no longer run off the screen); settings are edited in their cards with Save on a wide window and open from a row on a phone, the password policy is two cards, single sign-on with no provider says what it's for with Add Provider, and the alerts' Format is a dropdown.
- **Computers and a computer's page look and work the same in the app and the web console:** one sort rule (favorites, then the sort, then the name), a filter row that fits on one line on a desktop (Recheck at its end, Clear Filters whenever a filter is on, tags as chips when there are eight or fewer) and menus for Status, Tags, and Sort and View on a phone. **Wake** at the top has its label and shows only when something can be woken; Wake-on-LAN is a dialog on a wide window. A computer's box to select it shows only while selecting. A computer's page has the way back above its name and two columns on a wide window, Wake Through as a boxed choice with what Automatic means under it (the web's no longer runs off a phone), Detailed Logging as three choices, tags typed in place, and Share Link as a row that opens **Make and Copy**. The web console's host editor gains **SFTP**, the four protocol tiles show a check on the chosen one, and Delete says what goes with a host on each side. Sharing lists each person as the box, their picture, their name, then what they may do, with check chips for the rights. The app's first page for an admin on a server with no computers is **Add This Computer**, as the web console's.
- **A mouse points as a mouse whatever Touch Mode is set,** in the app, the browser viewer and the web desktop page: the drawn trackpad cursor hides once a mouse moves, and comes back where the mouse left the pointer when a finger is used.
- **Zoomed in, the picture stays still while the mouse moves over it,** one to one, so zooming in makes the mouse more precise (it used to slide the whole picture with every move, several pixels a pixel at 4x). It scrolls only when the pointer pushes against an edge, faster the closer to the edge, as Microsoft's Remote Desktop does, with one monitor shown too (as far as its edges; a laptop trackpad's pinch on a monitor shown now stays zoomed in the app), the top edge too while the toolbar opens under the pointer, and on past the desktop over the Special Keys bar (and the app's tab strip or sidebar) until you click there or leave the window. A pen or stylus points directly but isn't the mouse: it leaves the trackpad cursor shown and doesn't scroll at the edges. In the app, the browser viewer and the web desktop page.
- **A remote session looks and works the same in the app, the browser viewer and the web console:** it's always dark, the toolbar is a compact frosted bar in one order (the signal, Touch Mode on touch screens, Fit, Full Screen, Special Keys, Picture-in-Picture, Chat, Microphone, More) with bigger buttons on touch screens, and it opens from a small gray tab. **More** opens under its button, lined up on the right, with 44-pixel rows, and rises from the bottom as a sheet on a phone, above the Special Keys row. Short notes show as a pill below the toolbar. A computer reconnecting by itself shows the browsers' "Connection lost. Reconnecting" card in the app too. **Ctrl+Alt+End** sends Ctrl+Alt+Del in the browser viewer and on the web desktop page, as in the app. The drawn pointer is one arrow everywhere. The browser viewer gains **Power** in More, and its ended page's reason opens under **Details**.

### Security

- **Updated serde_json to 1.0.157 and p521 to 0.14.1,** which fix four advisories: a deeply nested message could overflow the stack while being read (RUSTSEC-2026-0650), two JSON reading flaws (RUSTSEC-2026-0649 and 0659), and a possible private key leak in P-521 signing (RUSTSEC-2026-0662). serde moves to 1.0.230, replacing a yanked release.

## [1.0.0-dev16] - 2026-12-03

### Security

- **The server's SSH connections use russh 0.65,** which fixes two advisories (RUSTSEC-2026-0153 and 0154) where a hostile SSH server could make the server run out of memory through web terminals, web Files, Wake Through or Detect Router. Backups keep the same format.
- **A provider sign-in only counts in the browser or app that started it:** a start link sent to someone else can't sign them in for the sender, and Sign In Again asks the provider for a real sign-in. The app no longer takes a session from a `periscope://` link, so apps from before this release must update to sign in with a provider.
- **Adding a sign-in provider to an account asks first,** and only the account's own sign-in can answer ("Add the Example ID account alice@example.com to the Periscope account Bob (bob)?"), in the app and the web console.
- **Single sign-on only links an email address a provider has proven,** not one a member typed under Account. Changing your email address is recorded in Activity.
- **Mailed reset links always point at this server:** they use `PERISCOPE_PUBLIC_URL`, or the address an admin set email up from. On a server with neither, Forgot Password sends no email until an admin opens Server once.
- **A reset link no longer skips two-step verification,** and none are made, mailed or accepted while password sign-in is off.
- **Taking access away takes it away now:** unsharing a computer, lowering someone's access, demoting an admin or removing a person disconnects their open sessions. A removed person's deploy keys, invites and reset links stop working, and Remove says beforehand how many computers, keys and links are affected.
- **Behind a reverse proxy, sign-in limits and Activity use the address the proxy saw,** not whatever the caller put in `X-Forwarded-For`. Set `PERISCOPE_TRUSTED_PROXIES` to the number of proxies when there's more than one, or `0` when there's none.
- **Sign-in limits can't be used to lock someone out:** wrong passwords only hold back the address they came from, so the account's owner can still sign in. A wrong current password under Account counts as a wrong sign-in.
- **App Lock stays locked when the system keychain can't be read,** and now also locks a computer's window left open with no input for Lock After. The wait after five wrong PINs can't be skipped by setting the clock forward.
- **A saved email password only goes to the mail server it was saved for:** changing the server, port, username or TLS asks for the password again.
- **Locked backups need a passphrase of at least 12 characters,** with a strength meter and Generate a Strong One, in the app and the web console.
- **A computer's notes and its sharing list are only shown to those who manage it,** not to everyone it's shared with.
- **Someone who may only watch can't add a virtual display,** and a share link's guest can't send chat to the computer (Chat isn't shown to them). Share links can't be made for help sessions.
- **A share link with no opens left stays in the list while its time lasts,** marked while its guest is connected, so it can still be turned off.
- **A broken request can no longer stop or stall an agent's own web page,** and offers to it are limited to 256 KB.
- **A webhook that can't be reached no longer shows its secret address** in the server log or in Send Test.
- **Activity records more:** people a sign-in provider added, admins made by a provider's claim, and every backup downloaded from Server > Backups.
- **The server's email uses lettre 0.11.25,** which fixes six advisories (RUSTSEC-2026-0560 to 0565) that a man in the middle or a hostile mail server could use when email isn't set to Secure. STARTTLS and TLS from the start both still work.
- **Security updates in the app, agent and server:** url 2.5.9 (RUSTSEC-2026-0592), rustls 0.23.48, libz-sys, zstd, cookie and curve25519-dalek with their advisories fixed, plus about 170 smaller updates. The web console's build tools have no open advisories.

### Added

- **Signed-In Devices in Account:** everywhere your account is signed in, when it was last used and from where, with End and End All Others, in the app and the web console. Ending a device also ends what it has open. Sign-ins made before this update show as "Unknown device".
- **Power goes through Periscope Agent:** Sleep, Restart and Shut Down no longer need a saved SSH login for a computer with the agent, and each is recorded in Activity. Sessions close only once the computer has accepted. Older agents ask to be updated. A computer's Restart and Reconnect is now Power.
- **Lock on Disconnect:** a computer with Periscope Agent locks its session when the last person controlling it disconnects, at once on Disconnect or about 50 seconds after a dropped connection. Turn it on per computer on its page, or per session from the session's menu. Never after someone only watching or in a help session; each lock is recorded in Activity. On Linux it needs a screen locker.
- **`periscope-server reset-password <username>`** prints a one-time reset link on the server's own machine for an admin who can't sign in, recorded in Activity. `--two-step-off` clears a lost two-step setup and `--passwords-on` turns password sign-in back on.
- **The server's Docker image checks its own health** with `periscope-server health`, so `docker ps` shows it healthy once the server answers. The server now refuses a command it doesn't know instead of starting anyway.
- **Alerts for failing backups and a filling disk,** once when the problem starts and again when it clears.
- **Change Sync Passphrase:** re-encrypts what the server keeps and tells your other devices where and when it changed. Sync to the Server no longer changes the passphrase behind their backs.
- **Open a session's toolbar from the keyboard with Ctrl+Alt+Home,** in the app, the browser viewer and the web desktop page, then move with the arrow keys and close with Esc.
- **Share Clipboard in the web console's Settings > Remote Desktop,** as in the app.
- **Help Someone shows until when its code works,** says when it has run out with Get a New Code, and has Cancel Code, in the app and the web console.
- **Accounts made by a sign-in provider can Set a Password** under Account, so the provider can be removed and two-step verification turned on.
- **Pasting `jay@desk.example.com:2222` or `ssh://desk.example.com` into a host's Address** fills in Username, Address, Port and kind.
- **The app's host editor has Forget Saved Password,** and the web console's has Delete Host.
- **New docs pages:** Start Here (from nothing to a first session in five steps), Accessibility, nginx and Caddy reverse proxy examples, and "What the Server Can and Can't See" with how to report a vulnerability.
- **Restore a new server from a backup in the app:** Set Up This Server offers Restore from a Backup Instead, asking for the setup code and a locked backup's passphrase, as the web's setup page does.

### Changed

- **Connecting to a computer someone else is using asks first** (Desk Is In Use, Connect Anyway), and the person taken over gets Connect Here instead of fighting back. A second tab of the same browser asks Use This Tab, and the web console opens one tab per computer.
- **The app's terminal leaves Ctrl+A and Ctrl+V to the shell,** so tmux and screen prefixes work. Copy, paste and select all are Ctrl+Shift+C, V and A (Command on Apple keyboards), plus Ctrl+Insert and Shift+Insert. The web terminal takes the same keys, and on Windows Ctrl+C always goes to the shell.
- **Tags are kept one way everywhere:** lower case, digits, dashes and dots, up to 40 characters and 20 per host or computer. Existing tags are cleaned up once, and Add Tag and Remove Tag say what they changed.
- **Saved hosts' status in the app stays current,** checked each minute while the list shows and when you return to it, gently enough not to trip fail2ban. Check Hosts on Launch is now Check Hosts Automatically.
- **Screenshots in the app are saved where Settings says,** like recordings and files.
- **The web desktop page's toolbar opens when the mouse reaches its tab** and folds away by itself, as in the browser viewer and the app.
- **The Windows app no longer offers Shared Files over Remote Desktop,** which never worked there; Settings > Remote Desktop says why.
- **A share link's description says what it gives:** the screen and its sound, to one viewer at a time.
- **Hosts shared with you have Files and Power in the app,** as the server and the web console already allowed, and the web console offers Files on remote desktop hosts too.
- **The app's Power panel stays open while it asks,** and a refusal is shown there with what the computer said, plus Close and Try Again, as on the web.
- **The app's Add Provider explains itself as the web's does:** the redirect address to copy, a Provider list with example addresses, and what each switch does. Provider rows say Off and how each links people.
- **The app's Account shows your email and sign-in providers in one group,** and Signed-In Devices marks This Device with a chip, with End All Others under the list, as on the web.
- **The web console's touch settings follow the app's order,** with Special Keys last.

### Fixed

- **Saving into a chosen folder never replaces a file there:** a file or folder of the same name is saved as "name (2)", and Cancel removes only the part-saved copy, in the app and the browser viewer. Before, it could overwrite your file and then delete it on Cancel.
- **The app holds a computer back when saving can't keep up,** so a big download from Periscope Agent no longer piles up in memory on a slow disk, as in the browser viewer.
- **The browser viewer saves a recording when the session ends** or on Disconnect, instead of counting on over the ended page with no way to stop it.
- **Sync no longer loses or brings back hosts:** a device with Include Passwords and Keys off no longer strips SSH keys from your other devices, restoring the server from an older backup no longer deletes hosts added since, and a host deleted on purpose stays deleted, even offline or across a restore.
- **Delete from the Server sticks:** other devices stop syncing and say why instead of putting everything back.
- **Update the Periscope apps before restoring a server.** Apps from before this release are asked to update before syncing with a restored server, instead of undoing the restore.
- **Two tabs, or a tab and the app, no longer take a session from each other every few seconds,** which also broke their file transfers. A reconnect after a network change still goes through without a word.
- **The Linux service can update itself again:** every update failed with "Read-only file system". A build that fails is now rolled back. A service installed by 1.0.0-dev15 or earlier still can't update itself; run the install command on it once, and Deploy says so.
- **A failed Windows app update leaves the version you had, running,** instead of a half-copied folder. Update downloads that go quiet stop after a minute with Try Again, and failures are said in words.
- **Agent updates can't leave a computer without its agent:** a Windows update that can't finish keeps the running build, and a download or join with no answer gives up after a minute.
- **An agent running as a service restarts itself after an internal failure** instead of staying offline or black.
- **Uninstalling the agent's service says so when it can't be removed,** with the command to run (`sudo periscope-agent uninstall-service`, or as an administrator on Windows), instead of reporting success while it keeps running.
- **Restores sign everyone out,** as promised, so a Sign Out Everywhere or reset made since the backup isn't undone. The restore dialog lists what else comes back, the restore is recorded in Activity, and it checks for disk space first.
- **A restore exits with code 75,** so a systemd unit with `Restart=on-failure` brings the server back.
- **Back Up Now and a restore's safety copy no longer push scheduled backups out:** each keeps its own last 5, labeled in the list.
- **A backup from a newer Periscope says to update** instead of "wrong password", and a server started on a newer server's data stops and says what to do.
- **`docker stop` stops the server at once** instead of waiting ten seconds and killing it.
- **Uncommented lines in `.env.example` work:** the backup schedule and alert format carried their options on the same line, so backups stayed off and ntfy alerts were raw JSON. The docs' settings table now lists every variable.
- **Alerts survive restarts and don't flood:** an alert decided just before a restart is still sent, "offline" isn't re-sent after every update, and computers that go down together are one message. Send Test says when email fails.
- **Sleep on a Windows machine over SSH sleeps,** instead of hibernating or turning off the wake events Wake relies on.
- **A computer briefly on Wi-Fi alone can still be woken from the server:** it remembers every network card a computer reported and wakes the wired one first.
- **Remote Desktop failures and endings say what happened and what to do:** wrong or expired password, NLA required, account not allowed, gateway refusals, someone else connecting, idle or time limits, and more. None are retried by themselves.
- **"Desk couldn't share its screen" says why and stops,** instead of retrying for a minute and a half. A screen share that dies is taken again or ends with a reason, rather than a black picture, and a slow screen capture no longer freezes everyone else connected.
- **Stop sharing at the computer stops it:** pressing Stop on the GNOME or KDE indicator ends the session instead of the agent taking the screen back.
- **A fast line with an uneven round trip no longer gets a red, grainy picture,** as through an HTTPS tunnel, and recovers in seconds. Real congestion is still backed off from, sooner than before.
- **A browser connected through the server over HTTPS gets a picture its link can carry,** instead of falling seconds behind. Needs both the agent and the server updated.
- **A late report no longer makes a session reconnect** while the picture is still coming.
- **An H.264 picture decoded on the graphics card no longer freezes for good;** it falls back to the processor.
- **A session that hits an internal error ends with Reconnect,** not a frozen picture.
- **A session on Windows isn't ended by one unreachable address** while connecting.
- **"Not let in" stops there,** with Try Again and Back to Computers, instead of asking the person at the computer again 20 seconds later. Waiting for the Computer has Cancel.
- **The question at a computer says "watch" for someone who can only watch,** and names files and the clipboard only where they're given.
- **A guest whose share link was turned off or ran out sees "This Link No Longer Works"** at once.
- **Get Help on Android asks for notifications,** so the sharing notice with Stop shows, and keeps the session running in the background. The helper's chat arrives as a notification you can answer.
- **After help on a phone, control turns itself off,** and the ended page lists what's still allowed with Turn Off. Stop, or swiping Periscope from Recents, ends the session for the helper at once.
- **A helper's reconnect to a phone isn't asked about again,** and their other tab or device waits instead of ending the session.
- **End Session works on a help session,** and connection notices can't be turned off on a computer being helped.
- **Session Info says honestly how a session is protected,** including when the server carries it over HTTPS and can see it.
- **Recording in the browser viewer survives reconnects** as one file, is written to disk as it goes, and is offered again if the tab closed.
- **Big downloads in the browser viewer are written to disk as they arrive,** so multi-gigabyte files no longer crash the tab. An upload waiting for room fails when the connection goes instead of hanging.
- **A phone's keyboard no longer hides part of the screen in the browser viewer,** and Special Keys keep clear of Android's gesture bar.
- **Typing on phones and tablets in the browser viewer:** Ctrl or Alt from Special Keys makes a real shortcut, predictive and swipe typing don't repeat words, Option on Apple keyboards types its characters, and hardware keyboard shortcuts work.
- **The browser viewer's menus and cards keep their keys,** instead of sending Enter, arrows and Esc to the computer.
- **Reconnect in the browser viewer works after a Disconnect mid-reconnect,** a captured mouse is let go when a session drops, and Performance no longer shows negative numbers after a reconnect.
- **The web desktop page reconnects when the server loses the computer,** three times, as the app does, keeps your sign-in for Reconnect, and saves a recording under way.
- **The web desktop page is sharp on high-density screens,** using the screen's own pixels instead of half.
- **The web desktop page's clipboard keeps in step:** text copied on the computer reaches yours, and Ctrl+V (Cmd+V on a Mac) pastes what you copied here.
- **Keys no longer stay held on the computer** after Alt+Tab away from the web desktop page, typing goes back to the computer after a toolbar button, and Ctrl+Alt+Del is pressed one key at a time.
- **A slow browser no longer makes the server queue pictures without limit;** it sends only what the page can keep up with.
- **A browser that vanishes frees its remote desktop** after 30 seconds instead of holding one of the ten.
- **The web desktop page scrolls at a sane speed** with touchpads and smooth wheels.
- **Copying to an x11vnc or KRFB computer no longer ends the session.**
- **Notices say when the microphone is blocked,** when full screen sends your shortcuts to the computer, and when there's too much text to send to its clipboard.
- **A recording in the app is never deleted:** one that ends by itself goes to the Files Folder with a notice.
- **Screenshots of Quick Connect hosts and hosts with a slash in their name save,** including on Windows.
- **An emoji typed on a phone in the app reaches the computer whole.**
- **Sending a file never replaces one of the same name without asking:** Skip, Keep Both or Replace, in every file browser, the app's Shared Files and the web console's Send Files.
- **Cancel stops a whole folder copy** in the app's file browser, which now counts the files and names any that failed.
- **The app's file browser reconnects after the SSH connection drops,** and the web console's says why it couldn't connect, with Cancel, Try Again and Wake and Connect.
- **Renaming onto a name that's taken is refused in words** instead of replacing the other file.
- **Web terminals and file sessions are limited to twenty open per person,** with a message saying so.
- **A terminal that ended keeps its output on screen** under a bar with Reconnect, and Reconnect carries on in the same terminal.
- **The app's terminal reconnects without asking for an unsaved password again,** and closes the old SSH connection.
- **Accented letters, box drawing and emoji no longer turn into question marks** in the app's terminal.
- **A web terminal left idle behind a proxy is no longer cut off** and replaced with a fresh shell.
- **The web terminal's key row sends Ctrl or Alt with arrows and Home, End, Page Up and Page Down,** and Alt no longer mangles a paste.
- **A refused SSH sign-in in the web console says what the host takes,** and hosts that want a key and then a password sign in.
- **Importing `~/.ssh/config` handles other encodings, duplicate hosts and Connect Through** as the preview promised.
- **Port forwards refuse a wrong target in the form,** and editing one no longer stops it for good.
- **Deleting a snippet can be undone.**
- **With no system keychain on Linux, saving a host asks Save Without the Password?** instead of hanging, and other places say what wasn't kept.
- **Signing in over plain http:// across the internet says it isn't encrypted,** and an untrusted HTTPS certificate is explained in a sentence.
- **Forgot Password? is always on the sign-in page;** without email it says to ask an admin.
- **The app opens password reset links,** and says when other devices were signed out after a password change.
- **The web console's status dots no longer knock on every saved desktop each minute,** which filled KDE's tray with screen-sharing sessions. Each address is checked at most once a minute, lists over 200 hosts are checked in full, and the Docker image now includes `ping`.
- **The host editor asks Discard Changes? before throwing edits away,** in the app and the web console.
- **Deleting a host asks the same question everywhere,** names what connects or wakes through it, and stops its port forwards.
- **Wake shows Waking on the cards after a bulk Wake,** says how it ended with Wake Again, and a failed wake has Try Again.
- **An asleep computer shared with you says who can wake it.**
- **A computer whose wake got no answer** is worded for a computer and offers Check From the Network.
- **The app's Computers page shows a spinner while the list loads,** and Try Again when it fails, instead of "Nothing Here Yet".
- **Saved hosts no longer vanish from the web console** after one failed request.
- **An admin whose only matches are other people's computers sees them in the app.**
- **Deploy says "Every computer is up to date" only when it is.**
- **Duplicate in the app matches the web console's,** with a notice and Edit.
- **Settings search finds every row,** including Delete from the Server, Change Sync Passphrase, Import from Remmina and Lock Now.
- **The Copies Elsewhere fetch command works in a crontab.**
- **Everything on the web console is at least 44 px to tap on a phone,** as in the app, and Wake on an asleep card is easy to tap.
- **The web console's file rows stay on one line on a phone,** paths start at `/`, and each saved host shows its own kind.
- **The app's accent swatches work from the keyboard,** a card's status line grows with larger text, and menus wrap a long label.
- **Recheck All Hosts is on phones in the web console,** under More.
- **The app's Shared Files shows each file going in:** progress, Cancel, Waiting rows and how many were skipped, as the web console's Send Files. Do the Same for the Rest shows only when a later file would also clash.
- **The viewer's Files panel says more:** queued uploads show Waiting, finished ones say what was sent, and dropped folders are said to be left out.
- **The viewer's Connect To card has Cancel,** and its waiting and choice texts use the app's words. While the mouse is captured, More offers Release Mouse.
- **The app's session toolbar folds away 3 seconds after the keyboard leaves it,** as in the viewer and the web console.
- **Wake and Connect after a dropped session on the web:** the desktop page and the terminal offer it whenever the computer stopped answering, as the app does, and no longer after a refused connection.
- **Cancel in the app's host editor asks before dropping your changes,** the button reads Delete Host everywhere, and Delete's question mentions the other side only when your hosts are kept in step with it.
- **Alerts read the same on both sides:** the app says who email alerts go to and dims Send Test until something is set, and both describe backup and disk alerts.
- **The app's Set Up This Server shows the "Not encrypted" note** for a plain http address, as the web does.
- **Help Someone in the app says why Get a New Code failed** after a code ran out.
- **The web console confirms Delete from the Server,** and removing a sign-in provider says the accounts stay.
- **A refused backup upload no longer breaks the next try in the app,** and the app's Sign In dialog scrolls on short screens.
- **wayvnc 0.10 works:** a VNC server that resizes its desktop and sends the new picture in the same update no longer ends the session with "Image data cannot be decoded correctly".
- **Saving a copied folder no longer stops on names that clash here:** names inside it get "name (2)" too, characters Windows refuses (`:` `?` and so on) become `_` in the browser viewer as in the app, and a canceled save leaves no empty folders.
- **The browser viewer's save into a chosen folder holds the computer back** when the folder is slower than the connection, as a download does.
- **Stopping a recording as it starts now stops it,** in the app and the browser viewer, and a second Record meanwhile does nothing.
- **Shared Files no longer copies two files at once** when more are added just as the last one finishes.
- **Smaller fixes:** a long address no longer cuts a card's status in the web console, empty Sessions puts "Nothing Open" on its own line, sign-in forms all say "saved", `periscope-agent help` lines up, and wording is tidied in a dozen places.

## [1.0.0-dev15] - 2026-10-28

### Added

- **Confirm Before Disconnecting, Pointer Speed, Magnifier and Natural Scrolling in the web console's Settings > Remote Desktop,** as in the app, and the browser viewer and the web console's sessions follow them: Disconnect (and a terminal tab's close, and Disconnect in Sessions) asks first when it's on, as does closing the browser tab on a live session; the browser viewer has the magnifier too. The app's own Disconnect in a session's More asks as well now, not only closing its tab.

### Changed

- **Capture Mouse in a Remote Desktop session sends the mouse's movement as it is** to a computer that takes relative mouse movement, so games that turn the view with the mouse work there; others still get the pointer moved by as much.
- **Remote Desktop connections use a newer IronRDP:** Periscope now answers a Windows computer that measures the connection's speed during a session, with when each part really arrived.
- **Sessions look and work the same in the app, the web console and the browser viewer:** Performance and the recording badge sit below the toolbar at the left everywhere, and the viewer's frames-a-second trace has the soft fill; the web console's collapsed toolbar tab is neutral, as the app's for RDP and VNC; a phone's bar in the web console puts the microphone before Special Keys and the viewer keeps Chat there while it's open; "Waiting for the first picture" shows between signing in and the picture in the web console and when the viewer reconnects; Disconnect in the browser viewer goes back to your computers, as the app and the web console do (a share link's guest still gets the ended page); the viewer's Virtual Display isn't offered while only watching; Session Info says "Windows 11 Pro 24H2" and "KDE (wayland)" on both sides.
- **Touch Mode and Show Key Bar are one choice in each browser:** the web console's own RDP and VNC sessions keep the Touch Mode chosen in Settings or in a session, and the browser viewer opens without Special Keys when Show Key Bar is off.
- **A computer's card in the app updates its agent, as the web console's:** admins get Update Agent on a computer that's out of date, then see Updating… (after the session, if someone's connected) and Update Failed: Try Again; everyone else sees Out of Date and who can update it. The list checks every second while an update runs.
- **Cards say whose a computer or host is, and every tag shows:** "Shared by Alex", "Help session for Alex", "Shared with 2 people" or "Shared with everyone" on a line of its own, then all the tags, onto more lines where needed rather than cut off, in the app and the web console alike. Tap a tag in the app to show only what has it, as on the web.
- **Compact view in the app shows each computer's status in words** (with In Use), and Connect or Wake at the end, as the web console's.
- **A computer's page in the app keeps itself current** every 5 seconds while it's in sight, as the web console's, and says when a refresh fails over what it last showed, with Try Again.
- **Deploy looks the same in the app and the web console:** Update All and New Deploy Key beside their headings, each key's install command right there to copy, and the day a build was made ("built Oct 21, 2026").
- **The app and the web console match in more places:** removing a computer from its card asks with its name and offers to uninstall the agent, as its page does; an offline computer's menu has no Connect, and Update Agent isn't offered while an update runs; a computer's page shows In Use and a pulsing dot while it's woken in the app, says Rename, Logs with Get Logs, and leaves out an empty Notes row and an unknown agent build; Restart and Reconnect asks in a dialog on the web; the share sheet explains Control, Files and Clipboard in the app; Wake's confirmation has its bolt in the app; the web's invite dialog shows a failure inside it, says what happens with the link before it's made, and explains the email field, and the app's Make Invite Link has its icon; the app's invite link page says an admin invite is one, says when the link stops working, and switches to the strong password hint when the server needs one; the app's setup says where the setup code is, or that it came with the link, with Change; Forgot Password on the web starts with the username typed; an account email holds to 120 characters in the app; Synced Connections sizes in powers of 1024 on both.

### Fixed

- **The web terminal's ended page says why the last reconnect try failed,** behind Details, once the tries run out, as the app's.
- **The app's file browser takes files dragged in from your desktop,** sent to the folder open on the remote, as the web console's does; folders are left out, and it says so.
- **Files picked while others are still sending wait their turn in the list,** each with its own Cancel, and go to the folder that was open when you picked them (the app and the web console; the browser viewer already did). The web console's Send Files in a Remote Desktop session lists the waiting ones too.
- **The web console's file browser is titled "Files on" the machine's name,** as in the app, and the app says "report.pdf sent to Desk." when uploads are through, as the web console does.
- **Leaving a file browser while files are on their way asks first,** in the app and the web console (closing or reloading the tab too); leaving stops them and nothing half sent is kept. A web terminal's Files panel keeps its uploads going while it's closed.
- **Files copied to a computer to paste there, and files copied on it to paste here, show how far along with Cancel,** and saving the computer's copied files counts up ("Saving 2 of 5") rather than staying at 1.
- **The web console's upload limits are said as every size is shown:** 100 MB to a computer and 1 GB over a terminal's SFTP (in powers of 1024), and a file over the limit is marked Failed before anything is sent, rather than after sending 100 MB of it.
- **A transfer's progress and Cancel in a session can't be lost any more:** another notice used to replace it for good, leaving the transfer running with no way to stop it. It now comes back once the other notice has had its turn, and never times out.
- **Uploads stop at once when an agent session reconnects in place,** rather than sending the rest of the file for nothing and then failing; Cancel works while a send waits for the connection too.
- **Web console uploads to a computer stop and are cleaned up when its agent loses the connection to the server:** before, the half-written file and its Stop in the tray stayed until the agent restarted (and the file after that).
- **Nothing half sent is left behind any more:** a web console upload whose page closed or whose file browser went away kept sending unseen; a browser viewer upload that failed (not canceled) left its partial file on the computer; and a canceled or failed download in the browser viewer left an empty file where you chose to save it.
- **Partial uploads are never listed:** every side writes them under one hidden name (`.report.pdf.periscope-part`), and the agent's, the app's SFTP and the web terminal's lists leave them out.
- **Every upload tells the computer its size,** so its tray says "3.2 MB of 10.0 MB" and it checks all of it came: the app's drag between panes and the web console's uploads didn't.
- **New Folder and Rename refuse names with / or \ in the web console, as in the app, and both say why** ("A name can't have / or \ in it.") rather than doing nothing.
- **Security updates for the app, agent and server's encrypted connections:** rustls 0.23.46 and the certificate checks behind it (rustls-webpki, webpki-roots), with fixes for published advisories, and the same for two cryptography libraries and tokio.
- **A computer no longer shows Asleep on the server for hours after it wakes:** if the network went away while its agent was connecting (a card dropping out a moment after waking), the agent waited on that connection forever and never tried again. Each step of connecting now gives up after 10 seconds and tries again.
- **The browser viewer's toolbar tab is easy to tap on an iPhone in portrait:** it sat under the status bar, where Safari gives taps to the system, and so did the top of the toolbar. Both sit below it now, and on a touch screen the tab takes a bigger tap.
- **View Only in a Periscope computer's session shows the computer's pointer,** where it is and as it looks, in the app and the browser viewer alike, and your own mouse is a plain arrow; turning it on lets a captured mouse go. Before, the pointer wasn't drawn at all while you watched, and your mouse vanished whenever the computer hid its pointer.
- **View Only in the browser viewer no longer moves the computer's pointer:** your mouse's movement still reached it (clicks and keys didn't).
- **A long In Use line on a computer's card in the web console** ("In Use by Alex Morgan (Pixel 9 Pro Fold)") ends in "..." inside its card, as in the app, rather than running into the next card; all of it shows when you point at it.

## [1.0.0-dev14] - 2026-10-21

### Added

- **The web console learns what a host runs and its MAC address** over its terminal's own connection, as the app does: the system's logo and name on the cards, Power's choices at once, and the MAC for Wake.
- **Terminal and Trusted Servers in the web console's Settings,** as the app's: snippets, color schemes with samples and text size before a session; the SSH keys and RDP certificates you've trusted, with Forget. Special Keys (on a touch screen) turns the key row off.
- **The web terminal's Files opens in the folder the shell is in,** and two fingers pinch its text size, as in the app.
- **A QR code in Help Someone,** in the app and the web console alike: on a phone, the person points the camera at it and it opens the help link, with nothing to type.
- **Get Help from any computer's browser:** the help page on a Windows PC, a Mac, a Chromebook or a Linux computer offers Share My Screen, with nothing installed. The helper watches it in their usual session (app or browser), points with a click (a ring shows on the person's page), and chats both ways; the person is asked first with the same check code, Pop Out (Chrome and Edge) keeps the page over their other apps, and Stop Sharing ends the help session at once. On Linux, the command for full control is still there.
- **Periscope Help for Windows:** the help page offers Let (you) Control This Computer, a download from your server with the help link built in; opened, it helps for that one session, asks first, installs nothing, and ends when its window is closed. While the person shares their screen, the same button hands over without a new code: once it's running, the helper's session offers Connect to it (app and browser alike). On Linux it gives the command, with a fresh link. Not signed yet, so Windows warns the first time.
- **Keep Periscope Agent after a help session:** when a help session shared from the browser ends (Windows or Linux), the page offers to keep Periscope Agent so the helper can help again without a new code. Nothing is installed unless the person chooses it, and it's set to ask every time before anyone connects.
- **A tip on your RDP and VNC hosts:** editing one while signed in to a server shows what Periscope Agent would add there, with Add Agent and Dismiss (in the app and the web console alike).
- **Allow 10 Min and View Only on Windows:** the question at the computer offers the same four choices as on Linux (Allow, Allow 10 Min, View Only, Deny), with a short note under each, Deny as the default, and a countdown to Deny when nobody answers. It stays on top of everything, as before.
- **Backups locked with a passphrase:** Download can lock a backup with a passphrase on the way, in age's format (so `age -d` opens it anywhere too), and Restore from File asks for it, in the app and the web console alike (the web's first-run restore as well). A copy fetched with the token can be locked the same way.
- **Copies of server backups elsewhere:** Server Backups can make a token for fetching a fresh backup without signing in (`curl` from a cron job or another computer), in the app and the web console alike. It can be replaced or turned off, and every fetch is in Activity.
- **Checksums with every release:** `SHA256SUMS.txt` lists each file's SHA-256, and the install guide shows how to check a download. Troubleshooting covers Windows' and antivirus warnings about the unsigned programs.
- **The help page's Get Periscope downloads the Android app from your server,** so a phone being helped needs no account anywhere. The server image includes the app, and Deploy lists it as Android App.

### Changed

- **The web terminal matches the app:** Power with the same choices and words, find with "3 of 12", No Matches and Match Case, network failures in plain words (the details behind Details), Username for SSH hosts, the same text size and scrollback to start with, and the full warning when a host's key changed.
- **Scheduled backups run in the server's own time zone** (`TZ`, else the system's), and the page names it, rather than always UTC. A server that sets `TZ` and had a schedule: check its time.
- **Deploy leaves help sessions out:** a phone, browser or Periscope Help being helped isn't an agent to update.
- **Agent downloads are sent in pieces as they're read,** rather than read whole into memory first.
- **A phone or browser being helped that stops sharing reads "The session was ended on (it)" in the browser viewer,** as in the app, rather than "ended from the server".
- **A help device that leaves on purpose ends its help session at once** (Stop Sharing on the help page), and Activity says the help session ended, rather than that the computer left.
- **The app and the web console match in more places:** Connect on every host's menu in the app; the backup schedule said the same way, with where backups are kept, in the app; Restore asks in red on the web; Update All counts only the online computers (only they can be told); the web terminal's ended page has Back to Computers, and its cursor follows your accent; the web file browser's buttons in the app's order; SSH fingerprints in groups of four in the app; turning off two-step sign-in in red in the app; the invite and reset links say when they stop working, and the app asks for an email only when the server can send one; the browser viewer says View Only's notices and "Screenshot saved.", and words its file notices as the app does.
- **Sizes read the same everywhere,** in powers of 1024 (the web's Shared Files, Deploy, Server and backups, and the app's Server).

### Fixed

- **Several machines behind one address no longer share what Periscope learns about them** (in the app and the web console alike): a router forwarding SSH to a NAS on port 22 and a Pi on 2222 kept flipping the logo, and a container's MAC could reach a PC's entry. Entries whose trusted keys differ are told apart, and Power and Browse Files for a desktop never go through another machine's SSH at the same address; one machine's several entries still share.
- **A phone's More menu in a remote desktop lists what the bar leaves out in the bar's own order** (the view, then input, then Chat), in the app, the web console and the browser viewer alike.
- **The app's SSH terminal reconnects after a dropped connection,** three times, 2, 4 then 8 seconds apart, with the terminal kept and a note counting down, as the web console's; it shows the connecting page with Cancel first, and an exit ends it with Reconnect.
- **A connection that dropped right after an SSH session opened** no longer left an error behind in the app (the check of what the machine runs).
- **A Periscope computer's colors come out as they are,** in the app's software, memory and graphics-card pictures alike: the agent's video was read as RDP's (full-range BT.709) when it's BT.601 in video range, so colors were washed out or shifted, some by up to 44 levels of 255.
- **A viewer whose UDP reaches the relay uses it,** even when its WebSocket got there first: it no longer stays on the slower WebSocket for the whole session.
- **Periscope Help's window shows only what's for the person** (Ready, messages, files): its log goes to a file in the temporary folder, not the window (it was full of technical lines on Windows).
- **Closing Periscope Help's window (or Ctrl+C in the Linux command) ends the help session at once,** and the helper's session says it was ended there, rather than reconnecting for a minute and a half.
- **The app no longer tries to reconnect when a phone, a browser or Periscope Help being helped stops sharing:** it says the session was ended there, as the browser viewer does.
- **Only the computer a connection was asked of can answer it:** the server took an answer for any connection waiting, from any computer signed in to it.
- **Keeping Periscope Agent after a help session on a computer that's already yours keeps what you gave it:** its name and group stay as they were, rather than becoming the help link's (and it asks every time before anyone connects, as the help page tells the person).
- **The agent tip in the app's host editor goes away when you sign out of the server, or your session there ends,** while the editor is open.
- **Uninstalling the Windows service removes everything:** the agent's icon in the taskbar exits with it (it kept the program open), and the Program Files folder goes too, even when the uninstall is run from the program in it.
- **The Windows notice that files are on their way no longer covers the menu** it points to: opening the menu takes it down.
- **Chat times from a phone being helped** showed a date thousands of years away: they're sent in seconds now.
- **A web console upload stopped at the computer** (its tray's Stop) says Stopped, as in the app, rather than Failed, and the server stops passing it on to the computer at once rather than sending the rest.
- **A failed transfer in the app says why** (point at or long-press Failed), and canceling an RDP clipboard download says Canceled.
- **Each row in the web console's file browser Transfers list is one line again,** rather than a tall gap with the name and its bar far apart.

## [1.0.0-dev13] - 2026-10-15

### Added

- **Hardware video decoding in the Windows and Linux app:** a Periscope computer's picture is decoded on the graphics card (VA-API on Linux, Direct3D 11 on Windows), for H.264 and H.265, using a fraction of the processor it took (about 0.7 ms a frame at 1080p, from 5 to 9 ms). H.265 is now asked for where this computer's card decodes it, so the same picture takes less bandwidth; Show Performance says "H.265, hardware". H.264 from the card is checked against the software decoder before it's used, as on a phone, and anything the card can't do stays in software. Video Codec and Hardware Video Decoding are in Settings on Linux and Windows too, and Video Codec starts at Automatic, as the browser's does. On a Linux computer without VA-API, the app decodes in software as before.
- **A share link can be limited to a number of opens in the app,** as in the web console; its list reads the same on both ("until 7:44 PM, 3 opens left, made by Jay"), and turning one off says so.
- **Share for Help Someone's link in the web console,** where the browser can share (most phones), as the app has.
- **Two-step verification in the app:** recovery codes can be saved as a file (Download, as on the web), turning it off says so, and on a phone the setup offers Open in Authenticator App.
- **Wake-on-LAN in the web console,** from the lightning button on Computers, as in the app: what can be woken with a Wake button each (Online once it answers), saved hosts that still need a MAC address with Add MAC, and how to find one. The app's Wake-on-LAN screen now lists the server's computers you may wake too, as the web's does.
- **Screen Previews and Show Groups in the web console's View menu,** as the app's.
- **Remote Desktop settings in the web console:** Video Codec, Show Performance, Choose Where to Send and Choose Where to Save (and Touch Mode on a touch screen), kept in the browser and used by its sessions, as the app's Remote Desktop settings are for that device. Before, they could only be changed from inside a session.
- **Copy the Computer's Clipboard in the browser viewer's More menu,** as the app and the web console have it.
- **The web console's file browser has Refresh, Download in each file's menu, and a folder that won't open says so with Try Again,** as the app's does.
- **Cancel for file transfers,** in the app and the browser alike: each running row in Transfers (Browse Files, and SFTP in the app) has a Cancel button, and so do the notices for files dropped into a Periscope computer's session or saved from it, and the web console's uploads (its file browser and Shared Files). A stopped transfer says Canceled and leaves nothing half-written behind, here or on the computer.
- **Get Help shows the person being helped each file on its way, and lets them stop it:** on the phone, a file the helper is sending or downloading shows how far it's come, with Stop. The helper's app and browser then show it as Stopped (not Failed), with "They stopped this transfer.", and nothing of a stopped file is kept on the phone.
- **The same at a computer being helped:** Periscope Agent's tray menu lists Files on Their Way, each with its Stop and how far it's come, and a notification says when files start (on Linux with Stop). In a help session's window, type /stop.
- **Block Keyboard and Mouse,** in a Periscope computer's session menu (app and browser): while you help, only your input works there. For a computer's owner and admins, on Windows with Periscope Agent installed as a service and on Linux on X11; never on a computer someone is being helped on. Ctrl+Alt+Del at the computer always takes them back, it ends when you disconnect, the computer shows a notice, and Activity records it. An admin can turn it off in Server > Features.
- **Pictures go straight from the graphics card to the screen in the Linux app on Wayland:** no copy back to memory, which was what limited 4K at 60 frames a second. On X11, and wherever a picture can't be shown that way, it goes through memory as before. On Windows it's built but off for now (PERISCOPE_ZERO_COPY=1 tries it).

### Changed

- **Sessions read the same in the app and the browser:** an ended session's way out is Back to Computers on both; the narrow menu has Fit to Window before Full Screen, the microphone as Mute or Unmute Microphone, and Touch Mode as the mode a tap switches to; Show Performance shows Round Trip from the start; Session Info lists the computer, how it's reached, the picture (with its Zoom) and its security in one order; the recording notice says the file is saved on this device.
- **The rest of the app and the web console line up:** Pure Black right under Theme, Clear Selection first in the selection bar, sign-in methods beside your email on Account, a search that finds nothing says what to try with Clear Filters, a server's address and relay explained on Server > Connection with its folders before its log, and a file list with "5 min ago" times, an icon for each kind of file and a message when one is deleted.
- **Files lists the same in the app and the web console:** the server's computers that send files, on ones first, with a status dot; one that's off or asks first is shown with why it can't be opened. Saved hosts have status dots and favorites first on both, and the web says how their files are reached, as the app does.
- **A computer's page matches:** the Agent section in the same order (version, build and an update under way, how it runs, then Restart and Reconnect, its button Restart, on both), the Update button saying Try Again or Updating… as it goes, a Help Session label, Offline Alerts saying whether they're on, and a note while its hardware isn't known yet, in the app as on the web.
- **The app's Deploy page matches the web console's:** how many computers are on the server's build, each build with its hash, an Update button on each computer behind (with when it'll happen), install keys that work for 1, 7 or 30 days or until turned off (30 to start, as on the web), turned-off keys kept out of the way until shown, and a message when one is turned off.
- **The app's People list matches the web console's:** "3 people, 1 admin" at the top, invites waiting first, You and Two-step on beside a name, and each person's computers and when they were last active ("Never" when never).
- **A computer's menu has the same items in the same order in the app and the web console:** Connect, Files, Wake, Power, then the rest. The app's menu gains Connect, and Files and the Power menu for the server's computers; the web's gains Select.
- **The Kind filter matches:** only the kinds you have, each with its icon, in the same order (Agent, RDP, VNC, SSH, SFTP), and only when there are two or more to choose from.
- **The server guide says to keep any login page off Periscope Server** (Cloudflare Access, Authelia or Authentik as forward auth, basic auth at the proxy): the agents, the app and the links you send (Help Someone, share, invite, install) can't get past one, and leaving their paths open leaves nearly the whole server open. Single Sign-On is how to use the same account instead.
- **A Windows computer whose screen Windows keeps refusing says why in its log:** after 3 seconds, one line with the agent's session and the one on the monitor (at the computer or by Remote Desktop, locked or not, who's signed in) and the desktop with the input, then a line once it's watched again.

### Fixed

- **An SFTP upload that's stopped or fails no longer leaves a cut-off file** in place of the one that was there: it's written beside it and takes the name only once all of it has arrived.
- **The web console's file browser keeps going after a failed upload,** as the app does: each file has its own row (sent, Failed or Canceled) instead of one line, and the rest of the queue is still sent.
- **Removing a computer means the same in the app and the web console:** "Also uninstall Periscope Agent from it" now starts ticked in the app too (it was unticked there and ticked on the web), with the same note on what happens when the computer is online or offline.
- **Cancel while a session reconnects gives up without closing it,** in the app as in the browser: the session stays, ended, with Reconnect. An agent session also keeps trying for a minute and a half in the app, as the browser does (it was half a minute).
- **Changing your password in the app asks for it twice,** says how strong it needs to be, and says whether your other devices were signed out, as the web console does. On the web, an account that signs in only with a provider is told it has no password, as the app says, instead of being shown a form it can't use.
- **The web console's computer page writes a date as a date** ("last seen Oct 9", not "oct 9").
- **Shared Files no longer shows in an agent session's menu in the app,** where it did nothing (it's for RDP; an agent session has Send Files and Browse Files).
- **Sound comes back by itself when the speaker or headset changes:** a Bluetooth headset dropping out (or the sound server restarting) left a Periscope computer's sound silent until Mute and Unmute, while the failed output kept the processor busy. The app now opens the output again, every two seconds until one plays.
- **Show Performance reads the same in the app and the browser:** the picture's codec as "H.265, hardware" (the browser says hardware or software where it knows), how long a picture takes to decode as its own Decode figure in the app too, and the same reasons in the same order for a slow picture.
- **A computer that wakes shows as online sooner:** a Windows agent didn't notice it had slept (the timer it compared the clock with ran on through the sleep), so it found its connection to the server gone only at its next ping, up to half a minute later. It now uses Windows' own count of time awake. After waking, the agent also tries the server every second for half a minute, while the network comes back, instead of waiting longer after each failed try.
- **A Windows computer woken over the network shows its screen:** Windows leaves the display off and the session locked without its lock screen, and refuses everyone the screen until the display is on, so a session waited for its first picture forever. The agent turns the display on (the pointer moved a pixel and back) when the screen is refused, and keeps the computer and its display awake while it's watched, so it isn't put back to sleep two minutes after waking.
- **The app's connecting screen no longer tints the window around it:** the computer's last picture, blurred behind it, spread its colors over the tab bar, the title bar and the sidebar.
- **A Linux AppImage installs its new icon even when it's the same size as the old one.**

## [1.0.0-dev12] - 2026-10-13

### Added

- **Capture Mouse in the Windows and Linux app** (X11, and Wayland where the desktop has pointer lock: KDE, GNOME, Sway), as on Android and in the browser: the mouse's own movement goes to the computer, before the system's acceleration, with the pointer hidden (and held in the window on Windows); Ctrl+Alt+Shift+Z, leaving the window or the session ending lets it go (Release Mouse in the menu on Android), and nothing in the window takes clicks meanwhile, the title bar included. RDP and VNC sessions in the app have it too, moving the pointer by as much as the mouse goes, as the web console's do.
- **Get Help on an Android phone:** someone you're helping can now be on their phone. Help Someone works as before; on the phone, **Get Help** in the Periscope app (on You, and in Settings) takes your code and server, or the /help page has **Open in Periscope**. They're asked before you see anything, Android shows the screen is shared with a Stop button, and you get **Back**, **Home** and **Recent Apps** in the session, with **Notifications** and **Quick Settings** in More, in the app and the browser alike. The whole screen is shared and kept on while it is. Tapping and typing for them needs **Periscope Get Help** turned on in Android's Accessibility settings, which the app walks them to (on Android 16, not during a phone call, which the app explains); without it you can only watch, and your session says so, but a click or tap on the picture points, with a ring on their screen where to tap (with Display Over Other Apps allowed). **Send Files** saves files in the phone's Downloads; the person chooses what else you reach (only files they share, the phone's storage to look at, or to change too) and sees every file sent or downloaded as it happens; **Share Sound** (Android 10 and later, off until they turn it on) lets you hear what the phone plays. The clipboard isn't shared with a phone.
- **Restart and Reconnect:** a computer whose agent runs as the service can be restarted from its page, in the app and the web console. It shows a short notice to whoever is at it, restarts, and your session reconnects on its own once it is back. Asked for by the owner or an admin, and noted in Activity.
- **Connecting works where only web traffic gets through,** as the big apps do: on a network that blocks UDP (a hotel, an office, a phone hotspot), or with the server behind a Cloudflare Tunnel or a reverse proxy, a connection that can't go direct or through the relay over UDP goes over HTTPS instead, through the server's own address, with no new port to open. The app and the agent reach the relay over a WebSocket (the same encrypted connection inside it); a browser whose own connection doesn't get through in 8 seconds gets the picture, sound and everything else through the server, decoded in the browser. The connection's details say Through the server's relay, over HTTPS. Needs agents updated with this release for a computer on such a network, and an HTTPS address for the browser's way.

### Fixed

- **Capture Mouse on Windows:** left-handed buttons stay swapped while captured, and the mouse is held in the window again after Ctrl+Alt+Del or a display change. In a browser that refuses with an event rather than a promise (older Firefox and Safari), the viewer and web console say so.
- **Controllers:** the notice says when a controller won't play because you only watch (app and browser); only the session in front says it; on Android, switching between two sessions no longer leaves the second one's controller unanswered.
- **Get Help typing into a password field keeps the password:** the field reads back as dots, which were typed back in; what the helper types into it is kept instead.
- **Get Help: a phone-storage choice still waiting on All files access can be taken back.**
- **Linux computers whose graphics driver can't encode H.264 now encode in software too** (Fedora's own Mesa, say). The software fallback was used only with no graphics card at all; now the card's captured pictures are copied out for it.
- **Browse Files opens a folder of thousands of files** (a phone's camera roll, a busy Downloads). Its list was too big for one message, and the files connection stopped until the next one; a long list now comes in parts, put back together in the app and the browser.
- **Get Help: a helper back after a dropped connection is let straight back in only within 30 seconds**, as long as the phone keeps its screen shared for them (it was two minutes, with control, unasked); the phone shows them as they were let in, watching only or with control. Ending the session while Android asks to share the screen no longer leaves the screen shared once the person taps Start Now.
- **A recording's sound stays with its pictures after a silence.** A Windows computer sends no sound while nothing plays, and its sound clock stood still meanwhile, so the sound after a silence was placed straight after the sound before; the agent now keeps that clock with real time (Linux's too, which started over when its capture restarted), gaps are filled with silence (each sample as long as its packet), and the Opus track follows its encapsulation's rules (80 ms pre-skip in an edit list, roll recovery for seeking). A network stall doesn't move the sound.
- **Get Help, This Phone to Look At: the phone's Download folder stays as it was.** A helper could delete, rename or replace files already there; now only what they send is theirs to change, and a file sent by a name already used lands beside it. A download shows in the phone's list as it starts, even if it's cancelled.
- **A computer that asks you to sign in keeps your saved codec, Game Mode and virtual display:** what the viewer or app said while it signed in was dropped, so they applied only once changed again.
- **The server's `compose.yml` starts again:** it listed `PERISCOPE_PASSWORD_LOGIN` twice, and Docker Compose refuses a file with a repeated key.
- **Send Microphone says when no microphone could be opened,** as the web console's does, instead of waiting for the computer to ask forever.
- **A share link that works once opens over HTTPS too:** when a guest's browser couldn't connect directly and fell back to the picture through the server, the direct try had used up a one-use link and the fallback was refused. A visit to a link is now one use, whichever way it connects.
- **A Linux computer without a VA-API graphics card shows its screen:** with NVIDIA's own driver or in most virtual machines the agent had no H.264 encoder and sent no picture. It now encodes in software (OpenH264) there, and says so in its log.
- **Capture Mouse in the browser viewer says when the browser refuses it,** as the web console does, instead of saying the mouse is captured when it isn't.
- **The person at the computer can open chat and reply,** even when the agent runs as a service: chat used to live only on the agent's settings page, which a standard user can't open, so they had no way to answer. It now has its own page that anyone on the computer can open from the tray icon or a message notice, separate from the administrator settings.

### Changed

- **The Android app is signed with the TraceApps key**, as the Trace apps are. It updates over earlier builds as before, keeping everything: the APK carries the old key's handover to the new one.
- **The README follows the Trace apps' layout**; contributor notes moved to ARCHITECTURE.md and CONTRIBUTING.md.
- **Support is its own section in the app's Settings, before About**, which comes last, as in the Trace apps; the web console's Settings has the same order.
- **Periscope is from TraceApps:** About (app and web console) and the sign-in page say so. The project lives at github.com/TraceApps/periscope, and the server image is now `ghcr.io/traceapps/periscope-server` (change `image:` in your compose file).
- **The Linux app no longer carries data over from dev05 and earlier** (when its app ID was `app.periscope.periscope`).
- **The web console's remote desktop shows the last picture while connecting, and Details when it can't connect** (the reason as the connection gave it), as the app does.
- **The web console's remote desktop shows the round trip** in Show Performance: your browser to the server plus the server to the computer, graded as the app's.
- **An overview while zoomed in the browser:** the web console's remote desktop and the browser viewer show the app's minimap of the whole desktop while the view moves; drag on it to move. It now shows only with part of the desktop off screen, in the app too (not zoomed out to Actual Size).
- **"Taking longer than usual" names the computer** in the app and the web console, as the browser viewer did.
- **The app's recordings of an agent session have its sound,** as the browser's do: the Opus it sends goes into the MP4 as it came, in step with the pictures.
- **The app says when a game controller is found,** as the browser viewer does: the first press of a button says whether it plays on the computer, or why not (on Windows, until Controller Support is installed), and the computer's log notes what was found.
- **The app, the web console and the browser viewer are one product throughout:** the web console now speaks entirely in the app's words (so it can be translated with it), uses the same type, spacing, motion and shadows, and the session toolbars keep one order everywhere (status, then the view, then input, then Chat, then More). Loading, empty and error states each have a way forward (Try Again), slow actions show progress, and nothing technical reaches you as an error message. It respects reduced motion, works from the keyboard and with a screen reader, and a light theme no longer flashes dark while the page loads.
- **The connection quality is a band of color again:** while a session's toolbar is tucked away, a smidgen of color at the top edge tells you the connection at a glance (green good, amber fair, red poor); reach for it and the full toolbar is there, the signal bars among its controls. The browser viewer now matches the app, which already had it.
- **A livelier connecting screen:** while a session connects with nothing to show yet, the periscope now sends its sonar out in a steady train of waves over water drifting past, in place of the old static mark with rings. The same in the app, the web console and the browser viewer; it holds still for anyone who prefers reduced motion. The last picture with its sweep is unchanged.

## [1.0.0-dev11] - 2026-10-11

### Added

- **Synced hosts say so, in the app and the web console:** when the app keeps your saved hosts in step with the server (Show My Hosts in the Web Console), the ones in no group are under **Synced Hosts**, with a line saying what that means, when the app last synced and where to change it, and each synced host carries a small sync mark by its kind. Its heading has **Move All to a Group**.
- **Saved hosts can be picked, as computers can:** tick any mix of computers and your saved hosts, then Move, Add Tag or Remove Tag in one go; Delete for hosts, Remove for computers (each asked on its own), and Wake and Update Agent where computers are picked. On the web console, a saved host can be dragged onto a group's heading, as in the app.
- **Your photo, beside your name everywhere,** in the app and the web console, as the Trace apps have it: Account > Photo (Change Photo, Remove Photo), cut to a square on your device and kept by the server; it shows at the foot of the sidebar, on You, People, a person's page and the Share list, with your initial where there's none.
- **Response Time and Ping on a computer's page,** in the app and the web console: how long it takes to answer the server (timed from the pings the server sends every 15 seconds anyway), with a line of the last hour where a lost ping shows in red, and **Ping** for ten in a row, each one's time, then the lowest, average and highest, and how many were lost. It works with every agent. An offline or asleep computer has **Check From the Network** (for whoever may wake it): its Wake Through, one of your own computers on its network, or your Wake Router pings its address and says whether it answered, so asleep or off is told apart from on with its agent not connected (computers check others once their agent is updated with this release).
- **Server Overview** (the web console's Server and the app's; admins): the version, people and computers online, then a line for each thing worth checking (backups, out-of-date agents, admins without two-step, alerts with nowhere to go, email, the public address, when the relay last carried a connection, the password policy, agent downloads and disk space), what needs you first, each opening where it's fixed. It replaces General's About card.
- **About and Support in the web console** (Settings, for everyone, as in the app): the server's version, **Open Source Licenses** (everything the server ships, the agent and the web page included, searchable by name), and Support with Ko-fi and GitHub Sponsors.
- **The web console installs as an app:** from the browser's menu (Install, or Add to Home Screen), it opens in a window of its own with Periscope's icon, and the title bar follows your theme. On a phone or tablet, a session opens in that window, with Back to Computers when it ends. When the server can't be reached it says so, with Try Again, instead of the browser's error page. It only keeps the page's own files; your computers and sessions always come from the server.

### Changed

- **Saved desktops get a picture on both sides,** as computers do: an RDP or VNC host's card shows its desktop as last seen, from its web desktop or the app's session (for a host the app keeps in step with the web console, or one shared with you), kept by the server under the same Computer Pictures switch. Each person's picture is their own (a shared host opens with your own sign-in, so no one sees another's desktop), and it goes when the host is pointed at another address.
- **Settings is one click away again,** in the app and the web console: a gear beside you at the foot of the sidebar (still in your menu too, and Ctrl+, opens it on both). An app update waiting shows as a dot on it.
- **Settings and Account use a wide window in the web console** as they do in the app: their cards side by side in balanced columns, one column on a phone, where they kept to one narrow column at the left. A card's heading is the same size on every card.
- **Move to Group on every card, computers included,** in the app and the web console, with one picker: each group a tap, No Group where everything moved can be in none, and New Group named on the spot. The web console's move asked for a group's name typed in.
- **The sidebar's collapse button is Fathom's:** lines with an arrow to fold it to its icons, and the menu mark to open it out, in the app and the web console.
- **The sidebar's highlight slides** from one place to the next, in the app and the web console, as the selector pills do (not with Reduce Motion).
- **No Group** names the hosts in no group, where it said "Other" (which read as if they came from another device).
- **Dropdowns look like Periscope, in the app and the web console:** a choice opens a raised, rounded menu with the current one ticked (the browser's own gray box is gone from the web console, and the app's menus no longer take the page's color with square corners). In a setting's row the value shows in the accent with a caret; in a form, as a field. Arrow keys, Enter, Escape and a letter to jump work on both, and a screen reader hears whether it's open and which one is chosen.
- **Out of Date, not "Update available" or "behind",** for an agent older than the server's build, the same in the app and the web console (Computers, a computer's page, Deploy, the Server Overview); the web console's agent states now come from the app's words.
- **About This Computer in groups, the same in the app and the web console:** Software, Hardware, Storage, Network and Streaming, where it was one long list. Drives are listed by letter with the system one tagged, and a bar takes the accent color only when it's nearly full. Windows shows its Build rather than a Kernel, Signed In shows the person at the computer (or No One) rather than the service's own account, Public Address replaces Connects From when it is one, and sizes count in 1024s on both sides, as Windows does (the web said 17.1 GB for 16 GB of memory). **Video Encoder** replaces Picture and says what sessions really used: "H.264 and H.265 on the graphics card (NVIDIA NVENC)", or "in software" (from agents updated with this release).
- **A new look, the same in the app, the web console and the browser viewer:** quiet graphite around the screens you came to see, and brass for everything you act on (buttons, selection, focus, links). Online, asleep and offline are told apart by light and shape as well as color: a disc, a crescent and a hollow ring, with a ring around the disc while someone's connected and a dotted ring while checking. Waking is moonlight, turning green when the computer's up; something that needs you (an update, a warning) is brass. The light theme now reads as well as the dark: every pairing passes WCAG contrast. One file of design tokens feeds all three, so they can't drift apart.
- **Type you can read aloud:** Atkinson Hyperlegible, drawn so I, l and 1, or O and 0, can't be mistaken, for help codes, setup codes and addresses read to someone. Nothing is smaller than 12 points, and labels are no longer in capitals. The terminal keeps a narrow coding typeface, now the same in the web console as in the app.
- **The browser viewer follows your look:** light or dark, pure black and your accent, as the web console has them, instead of its own dark colors.
- **Accent colors:** Brass (Periscope's own), then the Trace apps' Mint, Blue, Red, Purple, Orange, Teal, Pink, Yellow, Indigo, Lime, Rose and Cyan, and Graphite, the same in the app and the web console (one list, design/tokens.json). **Custom Accent** takes a color by hue, saturation and brightness, or typed as a hex code or red, green and blue, each kept in step. Any color is toned so it reads in both themes.
- **Lists simply appear,** without each card rising in turn.
- **One way around, the same in the app and the web console:** the sidebar has Computers, Sessions and Files, and for admins Activity, People, Deploy and Server. Your name at its foot opens Account, Settings, Keyboard Shortcuts and Sign Out. On a phone, Computers, Sessions and Files are tabs, and a fourth, You, lists the rest, each with a way back to it (the app's Bottom Bar setting is gone: the tabs are how you get around). The web console gains a Files page, as the app has, and its Settings page, which was the server's, is now called Server; how the page looks in your browser moved from Account to Settings. In the app, signing in to a server and your account moved out of Settings, and the server's pages are in the sidebar instead of under Manage Server.
- **One Computers list, the same in the app and the web console:** computers with the agent and saved hosts side by side in your groups, help sessions first and what's shared with you last, where the app had the server's computers in a section of their own and the web console its saved hosts in a separate list below. On the web, each has the same card: its last picture (dimmed while asleep, its system's mark while off), status, kind, address and tags; click it to connect (asleep, it's woken first), and its menu has the rest. One filter bar on both sides: search (with `tag:`, `status:` and the rest, in the app too), Status (All, Online, In Use, Asleep, Offline), Kind, Tags, Sort and View (Grid, List or Compact). One **Add** offers Add Computer, Add Host and Import Hosts (and Find on This Network in the app), Help Someone sits beside it, and the summary counts everything. Pick computers to Wake, Move, Tag, Update or Remove together from the list itself, in the app as on the web; the app's separate Computers page is gone. A group's Rename renames it for its computers and saved hosts alike.
- **One Share sheet for a computer, a saved host or a group,** the same in the app and the web console: Everyone on This Server first where it applies, a search once there are more than six people, each person with their initial, and for a computer what each may do summed up in plain words (no longer in the online green). A saved host is shared from its menu on the web too, where it was buried in Edit.
- **One host editor:** the web console's has the app's protocol tiles and its sections in the same order (Protocol, Connection, Display, Network, Group and Tags, Notes), with the same words; the app's Agent tile is gone from new hosts (Add Computer installs the agent), and labels stay above their fields in the app, as on the web. Disclosures in the web console turn a caret instead of showing the browser's triangle.
- **Help Someone in the app reads out a code, as the web console does:** nine digits in threes and the page to type them at, the link and the command for someone who'd rather paste, and how far they've got (opened the page, then ready), where the app only made a link to send. The same words on both sides.
- **One computer page, the same in the app and the web console:** its name and how it's doing ("Asleep, last seen 16 min ago"), then Connect (Wake and Connect when it's asleep), Files and Share; About This Computer as a fact sheet; its settings as one list; its agent, access and history; and Remove apart at the end. The app's page gains Connect and Files, and the web's loses its grid of boxes, the latest picture, and Remove between Share and Wake.
- **One Sessions page, the same in the app and the web console:** Yours first (in the app, what's open on that device, to switch to or disconnect; in the web console, the computers open in the browser's other tabs, with Disconnect), then Everyone for an admin, or who is On Your Computers for anyone else, with End Session. In the app it's the first of the session tabs, where Sessions used to be your tabs alone and the server's list was a page further in.
- **One empty Computers screen, the same in the app and the web console:** Periscope's mark, Nothing Here Yet, and Add's choices laid out to pick from, where the app had a page of selling points and four buttons and the web console two empty boxes. Add in the header steps aside while they show.
- **The waking dialog says what a wake went through in words,** in the app and the web console: "Sent through Garage Pi, Studio PC and Media Server." The addresses a wake from this device went to, and a router's interfaces, are in Details instead of a line of addresses under the wait.
- **Find Hosts says what you've saved already:** "Saved as Office Desktop", with its system's mark where it's known, and the count of what's been found while it's still looking.
- **One connecting page, and one for when it can't connect or ends, in the app, the web console and the browser viewer:** the computer's last picture as the hero, with what it runs on its corner, and one line saying how far it's got, where the app had a row of steps, the browser viewer a note in a black page, and the web console a spinner. Couldn't Connect and Disconnected say why, then offer the way back on the left, Try Again or Reconnect, and Wake and Connect last when it's asleep (now in the browser viewer and the web terminal too); on a phone they stack, with that on top. The toolbar, special keys and stats are out of the way on both pages. The browser viewer's words use straight apostrophes, as everywhere else.
- **Reconnecting says the same everywhere:** "Connection lost. Reconnecting in 4 s (2 of 3)", counting down, with Cancel and Reconnect Now, over the picture as it was, grayed, in the app, the web console's remote desktop and terminal, and the browser viewer (which tries for a minute and a half, so it has no count). The web console waits 2, 4, then 8 seconds between tries, as the app does.
- **Trusting a host asks the same way in the app and the web console:** Trust This Host? with Cancel and Trust and Connect the first time; Host Key Changed (or Certificate Changed) with the key trusted before beside the one now, Disconnect as the main button and Trust New Key in red. The web console's changed key used to look much like a new one, with the same teal button. SSH fingerprints are in groups of four on both sides, to compare by eye; certificates stay in colon pairs, as openssl prints them.
- **Session bars fit a phone:** the computer's name, the connection, one button for the moment (View Only, unread chat, or the microphone), Special Keys and More, which takes Touch Mode, Fit, the keyboard, Full Screen and Monitors, the same in the app, the web console and the browser viewer, where the viewer's seven icons cut the name to "St…". The toolbar's tab is a thumb's height to hit (it was 12 pixels), shows the connection as bars rather than only a color in the browser viewer, and the bar folds away after 3 seconds everywhere. The web console's remote desktop no longer shows a Round Trip it never has.
- **A share link's guest sees whose computer it is:** "Shared by Alex · 30 min left" under the name, with Leave, and none of the controls a watcher can't use (Touch Mode, Special Keys). A link that has run out opens a page saying so, instead of bare text.
- **Recording says so in words:** a red dot and "Recording 0:05", instead of "● REC" in capitals; the viewer's menu says Stop Recording without the time.
- **The browser viewer's Performance is the app's card:** frames a second with its trace, then the numbers in pairs, each with a dot and its name in words, where it was a line of lowercase figures; it no longer says "Looks good." while the picture waits in the buffer.
- **Special Keys say Win, Cmd or Super, by what the computer runs,** the same in the app, the web console and the browser viewer (which said Meta), with the arrows as icons; the app's key caps use the interface's typeface.
- **The web terminal on a phone is the terminal:** no console header or bottom tabs, one bar with back, the sessions and +, text size, colors and Clear behind Aa, Copy and Paste on the key row (arrows as icons), and the terminal sized to the room above the keyboard, where it had about 40% of the screen.
- **Files in the web console have a row menu** with Rename and Delete, as the app's, instead of both buttons on every row.
- **The same words for the same settings in the app and the web console:** Password Sign-In is one switch that's on when passwords work (the web console's was "Turn Off Password Sign-In", the other way round); the three backups have three names, a **Backup File** on a device, **Synced Connections** for your account (Sync to the Server, Sync Now) and **Server Backups** for the server; **Wake Routers** in a **Wake** section; and the password policy, computer pictures, web terminal, alerts address (ntfy, Gotify or Apprise Server, or Webhook) and server name say the same on both sides, from one list of words. Deploy keys count computers added, not uses.
- **Activity in the app reads like the web console's:** grouped by day, the same thing in a row folded into one line with a count and its time span, the time of day on each line rather than a full date, a line saying it keeps 90 days, and Nothing Here Yet or Nothing Matches when it's empty. People, invites and deploy keys in the app say "Last active 51 min ago" and "works until Friday at 7:34 PM", where they showed full dates, and a deploy key shows how its computers are reached (Ask Every Time or Connect Right Away), as on the web.
- **Each person has a page, in the app and the web console:** their role, two-step verification, when they were last active and joined, their own computers, their recent activity, and what an admin can do for them as labeled buttons, with Remove apart at the end. The lists are just people, with a role pill, where the web console had a role menu that changed someone's role as soon as it was touched, and the app hid everything in a sheet. Making someone an admin asks first; stepping down applies at once, with Undo. The server's Activity can be asked for one person's.
- **Server settings in the app have the web console's sections:** General, Sign-In, Notifications, Features, Connection, Server Backups and Diagnostics, each a page, where the app had one long page. Where the server keeps its files moved from General to Diagnostics on both sides, and the web console's switches are on the right everywhere, as the app's.
- **Smaller admin fixes:** the Server Backups schedule applies as soon as it's picked (the time and how many to keep save with a Save that shows once they change), and typing in them is no longer put back by the page refreshing; a page an older server doesn't have says so ("needs a newer Periscope Server. Update the server, then Try Again") instead of "Not found"; the app says plainly when its connection engine didn't load, with Copy Details; the app's Appearance says what follows your account; deploy key actions are labeled buttons; Copy is the main button on the server log, on both sides; removing a sign-in method in the app is a plain button.
- **Setting up a new server is a link:** its log prints a link to open for each of its addresses (under Docker, the public address and one for the machine running it), with the setup code in it and a QR code of the first, where it printed only the code. A link from an earlier start shows the code field again, to type the new one. The setup page fills the code in from the link, and Restore from a Backup is a quiet link under the form. Setting up, accepting an invite and choosing a new password ask for the password once (it can be shown, and on the web the strength meter says how good it is), and the app's sign-in takes the server's setup link pasted in, code and all.
- **A new server starts by adding this computer:** the first page an admin sees is Add This Computer, with the command for the computer it's open on ready to copy, a line that waits for it to check in, and Connect the moment it does, where it was an empty list and a dialog that asked for a group and how it's reached before showing any command. Add Computer's dialog ends with Connect too, and the install link's page says It's In once the computer has joined. A link kept for a reload is checked with the server first, and the page steps aside as soon as a saved host or another computer is added.
- **The app starts with a welcome:** on a first launch, Sign In to Your Server (its address, or a new server's setup link) or Use Without a Server, where it opened on an empty list with signing in three levels down.
- **Two-step sign-in sends the code itself:** on the web and in the app, the sixth digit signs in without a press of Verify, and a code pasted as "123 456" is taken as is. On the web, Back sits quietly under the card instead of beside Use a Recovery Code.
- **New app icons, in the new colors:** the launcher on Android, the Linux and Windows apps, the web console's install icons and favicon, and the Windows agent are Periscope's mark in brass on graphite, where they were teal on a blue tile; Android's themed icon follows. The agent's tray icon is the mark with the same dots (green connected, brass asking, red recording, faded offline): in the panel's own color on KDE, light or dark to match the taskbar on Windows, brass elsewhere. The agent's Linux notifications show the mark in brass, where they named a theme icon most desktops don't have. Android's launcher shortcuts, widget and Quick Settings tile use the app's own icons, and the widget, splash, web app frame, offline page, emails and the Periscope terminal theme moved to the new colors.
- **One icon per meaning, the same everywhere:** every icon in the app, the web console and the browser viewer now stands for exactly one thing, with the same picture on every side. An agent computer shows Periscope's own mark and a VNC host a monitor with a play button, where both were one screen-cast icon; RDP is a desktop tower on both sides, apart from Computers' monitor; Connect is one plug everywhere (it was a play button, a monitor, a terminal or an arrow depending on the screen) and Disconnect its unplugged pair; Deploy is a rocket, Shut Down the power symbol and the Power menu a charging plug, View Only a pair of glasses, the key bar's arrow keys solid arrows, and Find on This Network binoculars. 170 of 284 meanings changed picture; the full table is design/icon-meanings.json, and a test keeps new icons to it.
- **Connect grows the picture into the session:** in the app, a session opens out of the card's picture rather than the whole card; in the web console, a saved host's card grows into its desktop or terminal, and on an installed phone the computer viewer opens out of it too. A computer that wakes, or joins while the list is open, lights its picture once with a ring of green. Reduced motion turns all of it off.
- **The app shows how strong a new password is,** as the web console does: setting up a server, accepting an invite, a reset link and Change Password show the meter, what would make the password better, and, on a server that asks for Strong, hold the button until it is. The server judges it (a new `POST /api/password-strength`), the same way it judges its policy, so the meter and the server can't disagree.
- **A command bar, Ctrl+K, in the app and the web console (also / there):** type a computer's name, address or tag and Enter connects; a word first does something else ("wake kitchen", "files media", "page garage", "share studio"). With nothing typed it lists what you used last (computers too, from any app or browser, from the server's activity log) and every place to go to; an address offers Quick Connect (on the web, Add Host). Ctrl+K was the search; that's Ctrl+F now.
- **The app's cards match the web console's:** the preview is the card, lit when the computer is on, dimmed asleep and down to its system's logo when it's off or previews are off (where a grid pattern stood in), with the status in words and the address under it rather than a pill over the picture, and Wake in place of the address when it's asleep. List rows are the web's too: a hairline between them instead of a box around each, and the status in words. "In Use by" someone reads the same everywhere.
- **One set of icons everywhere:** Phosphor, the same glyph for each thing in the app, the web console and the browser viewer, where the app had Material icons and the web console a set of its own. Inside the app, Periscope's mark is the line mark in your accent, as on the web.

### Fixed

- **A Linux computer's page lists its real drives,** by their labels as a file manager shows them (ArchLinux, Storage, Virtual_Machines), the system's tagged System: drives a file manager mounted (/media, /run/media), one disk per ZFS pool, LVM and encrypted volumes by their labels, and Fedora Atomic's system disk. It listed the system's disk and the home folder's, the same partition twice where they're btrfs subvolumes of one, and none of the other drives (from agents updated with this release).
- **Waking a computer from the server sends what the app sends:** beside its broadcast, to the computer's network's own broadcast address and straight to its address, and the broadcast leaves by the server's network card on that network even where the default route uses another. A computer with the agent asked to pass a wake on, on the sleeping computer's network, does the same (from agents updated with this release). The broadcast goes to both wake ports, where it only reached the first, and the wake's log lists each send.
- **Naming a new group in the app no longer trips as its dialog closes** (its field was let go before the dialog had faded).
- **The menu under you opens in full with the web console's sidebar slim,** beside it and above the page, where the sidebar cut it off or the page's cards covered it.
- **Pictures the server keeps can't be too big to show:** a photo or a desktop's picture is checked for its size in pixels too, not just its file size, and the app shows them at the size they're drawn. The web console's and the browser viewer's desktop pictures fit 320 by 200 pixels, as the app's do.
- **A computer that sleeps or drops off the network shows offline within a minute,** in the web console and the app. The server waited for a message to it to fail, which a sleeping computer never makes happen (and a tunnel in between, such as Cloudflare Tunnel, never lets happen), so it could show online for many minutes, then asleep. Now one that hasn't answered for 45 seconds is offline, with Last Seen when it was last heard from. A help session now waits 10 minutes for its computer to come back (a lid closed for a moment), where it waited 2.
- **The web console's Activity page no longer breaks on today's events:** grouping by day named its time "t", which hid the page's words, so any event from today or yesterday stopped the page from showing.
- **Sharing a computer in the web console keeps your choices:** its page refreshing behind the Share dialog every few seconds put back who had it, undoing what you'd just picked.
- **A server's computer that's off but can be woken shows as Asleep,** in the app and the web console, with Wake beside it, where it showed Offline (the web console's Asleep was never reached). Search finds them with `status:asleep`.
- **The web console wakes a computer wired to another network:** a computer on Wi-Fi beside the server but wired elsewhere was taken to be on the server's network, so the server broadcast where it couldn't hear and stopped there, without trying a Wake Router. It now wakes through the Wake Through of the same machine saved as a host, as the app does; goes by the network of its wired address, whatever order it reported them in; and when nothing reaches that network, tries a Wake Router, then that network's broadcast address and the computer's own address.
- **A computer shows online again as soon as it wakes:** its agent didn't notice that its connection to the server had died while it slept, so the server showed it offline for up to 10 minutes. The agent now reconnects when it wakes, and whenever nothing has come from the server for over a minute.
- **Online and Offline on the web console's Computers page cover saved hosts too:** picking Online still listed saved hosts that didn't answer. A host still being checked shows until its answer comes.
- **Activity in the app names every change:** turning computer pictures on or off showed as "Jay: pictures_on". The server keeps a list of everything it records, and a test fails if either side has no words for one, or if the two sides' Activity filters differ; the app's People filter now includes computer pictures, as the web's did.
- **A run of the same thing within the same minute shows one time** in the web console's Activity, instead of "8:22 PM to 8:22 PM".
- **Settings search only finds what's there:** it listed App Lock's settings on devices whose Security page doesn't have them, and its fingerprint setting where there's no fingerprint or face to unlock with.
- **An older server says so:** the app said "The server answered 404." on a page the server doesn't have yet; it now says to update Periscope Server.
- **A system's version is shown once:** "Ubuntu 24.04.3 LTS 24.04" in the browser viewer's Session Info and on the computer's page in the app and the web console.
- **Making someone an admin asks first,** in the app and the web console, where the web's role menu changed it as soon as it was picked.
- **Connect Through's hint fits the choice:** with Direct chosen, it explained how an SSH host resolves addresses.
- **The web console fits a phone:** invite links' Copy and Cancel, the email field's Save and the host editor's Username ran past their edges; the bar for selected computers covered the tab bar; and Settings' tabs past the screen's edge had nothing to show they were there.

### Security

- **A device can't pass itself off as another:** a computer knew a device by the certificate its offer named, read loosely, while the encryption checked whichever certificate the connection's own reader took. An offer could name a paired device's certificate in a way only the first read, and connect with its own: anyone on the network who knew a paired device's fingerprint could get in unattended. Offers and answers are now read strictly (every certificate line well-formed and the same) and held to the certificate the encryption will check, on the computer and in the app alike.
- **An ask-first share link always asks:** a browser that had just watched through one link (or another way) was let straight back in through an ask-first link, with that link's rights, without anyone at the computer allowing it. Coming straight back after a dropped connection is now only for the same device, the same way, with what it was let do before (a viewer let in to watch only stays so), and only if it was allowed at the computer when that way asks. Leaving, End Session, another device taking over, a new password or a removed paired device all mean the door again.
- **Allow for 10 Minutes is for that device:** it was kept by the name the viewer goes by, so others with the same name (anyone holding the same share link) were let in too. It's now kept for that device, come that way.
- **Ask Every Time asks for passwords and one-time codes too:** they let a device in without anyone at the computer, though Ask Every Time is meant to ask for every connection.
- **End Session holds when nobody is watching at that moment:** sent between a dropped connection and its reconnect, it waited and ended the next viewer instead, and the reconnect got straight back in.

## [1.0.0-dev10] - 2026-10-04

### Added

- **The tray icon says what's going on:** a dot at its bottom right, green while someone's connected, red while they're recording, amber while someone's asking to connect, and the icon faded when the agent can't reach its server; pointing at it says the same in words. Windows 11 keeps it on the taskbar rather than under the arrow, unless you hide it.
- **Connection Notices:** whoever's at the computer gets a notification when someone connects and when they leave (on by default; a dropped connection that comes straight back isn't announced twice). Turned off on the computer's page (app and web console) or the agent's settings page; it shows in Activity.
- **Virtual displays on Windows:** an admin installs **Virtual Display** from a Windows computer's page (app and web console), and **Monitors > Virtual Display** in a session then adds a display the size of your screen, beside the computer's own (which keep their layout), and the primary display in Game Mode while you look at it. A computer with no monitor plugged in gets one, so there's a desktop to show. It uses the Virtual Display Driver (MIT licensed, signed), needs the service, and shows in Activity.
- **Driver updates are watched:** the drivers the Windows agent installs (ViGEmBus for controllers, the Virtual Display Driver) are each pinned to a release and checked for newer ones every week, and the computer's page offers Update when one's out.
- **Upgrade to Full Access:** a Windows computer whose agent runs for one person can become the service from its page (admins, app and web console) or from the agent's settings page at the computer, once someone there approves Windows' prompt. It keeps its identity, its place on the server and its paired devices, so it stays the same computer, with no second entry and nothing to pair again. The same goes for `periscope-agent install-service` from a terminal, on Windows and Linux.
- **Runs As** on a computer's page and the agent's settings page: **Service** (from startup, at the sign-in and lock screens and admin prompts) or **This Person** (limited). Upgrading shows in Activity.
- **The sign-in screen is said, not frozen:** when the sign-in screen, lock screen or an admin prompt comes up on a computer whose agent runs for one person (so it can't show them), the app and the browser viewer say so over the picture.

### Changed

- **Windows says "Periscope Agent":** its notifications, Task Manager, Explorer and firewall prompts name the agent and show its icon, instead of "periscope-agent.exe".
- **A still screen turns sharp:** once the picture stops changing after motion (scrolling, a dragged window), the agent sends it a few more times, and each one fixes up what was blurred while it moved (text after scrolling, a window after dragging), instead of leaving it soft until the next change. A picture held back by a bad moment on the network now climbs back by itself on a still screen too, more slowly than on a busy one.
- **Frames stay on the graphics card (NVIDIA on Windows):** the screen goes straight from the card to its encoder, instead of to memory, converted there and back again. Other cards go through memory as before, and it switches back by itself if anything fails; a `no-gpu-path` file in the agent's settings folder turns it off.
- **A lost packet no longer holds up the pointer:** pointer moves go on a channel of their own, unordered and never resent, from the browser viewer and the app alike, so on Wi-Fi or a phone network a lost one is simply replaced by the next instead of stalling everything behind it. Clicks and keys stay in order, each with the pointer where it was. Older agents get moves as before.
- **The pointer keeps up with your hand:** pointer moves that pile up while the computer's desktop is still taking the last one are folded into the newest (and a captured mouse's movements added up), so the pointer doesn't trail behind on a busy desktop.
- **Less work while nobody's watching:** the computer's sound is only encoded while a viewer is listening. Measured on Linux, the idle agent went from about 1.6% to 0.5% of a processor core.
- **Add a Computer asks the platform, then who it's for:** Windows or Linux (the one you're on to start with), then **Whole Computer** (the service: from startup, at the sign-in and lock screens) or **Just Me** (only while you're signed in), each with what it means and one command to copy. The same on the install link's page and deploy keys, in the web console and the app. New install scripts for Windows' Just Me and Linux's Whole Computer.
- **Windows installs the service by default:** the install command (Add a Computer, the install link's page, deploy keys) installs Periscope Agent for the whole computer, asking for an administrator's approval once, the way remote access tools install for the computers people reach. Without that approval it installs for the signed-in person, as before. Add a Computer on the web console and deploy keys show the Windows command beside the Linux one, as the app does, and the separate service command is gone. Linux still installs per person by default, until its service does everything the per-person agent does.

- **Logs come one per session, small enough to read whole:** a computer's agent keeps a log for each session (from a viewer's first try until 30 seconds after the last one leaves) and one for the time between sessions, each at most 256 KB (its start and newest lines kept when it fills), with the time on every line. A line repeated straight after itself is counted instead of written again, and the per-second network reports and buffer notices that filled most of a detailed log are left out. The newest 20 sessions are kept, 5 MB at most. **Get Logs** on the computer's page (web console and app) and the agent's settings page list them by session, with who, when, how long and how big, each to read, filter, copy or download. The app's Diagnostics does the same for its own log, now kept on the device so a session that ended with the app can still be copied, and the Server Log is kept to 256 KB too.

- **Pictures, sound and input go out the moment they're ready:** the agent used to look for a finished picture every half millisecond or so, which Windows stretched to as much as 15 ms. Now the encoder, the screen and the sound wake it the moment something's ready. The app does the same for what it receives, and for your taps, keys and controllers. While someone is connected to a Windows computer, the agent also asks Windows for its finest timer, keeps Windows from slowing it down to save power, and schedules the threads that carry the picture ahead of other work. With nothing to do it now loops about a quarter as often (measured on Linux: 1,300 times a second down to 350).
- **Install Controller Support is for admins**, as updating an agent is: it puts a driver on the whole computer.
- **Detailed logging times each picture:** each second, the agent's log gives how long a picture took from the screen to the encoder, through the encoder and onto the network, with the largest frame sent. The browser viewer and the app add how long they held a picture before decoding it.

### Fixed

- **A Windows computer running the service has its tray icon right away:** after installing or upgrading to the service (or an update), someone already signed in had no icon until they signed in again. The service starts it for them, and an icon from before an update hands over to the new one.
- **A browser on the same network as a Windows computer connects straight across, not through the server's relay:** Windows Firewall dropped what the browser sent before the agent had sent it anything, and a browser hides its own address from the computer. The service now lets viewers in through Windows Firewall (UDP on any network; its page over TCP on private and work networks only), and takes the rules away when it's uninstalled.
- **The Linux app no longer crashes when it's quit with a session open:** a picture arriving as it closed aborted it.
- **A Windows computer running the service can update more than once:** the second update failed with "can't move periscope-agent.exe aside: Access is denied", because the service's own process still ran the build the first update had set aside. That build is now moved out of the way and cleared once nothing runs it.
- **Pasting on a Windows computer pastes what you just copied:** in the browser viewer, Ctrl+V into programs that read the clipboard straight away (Windows Terminal) pasted the computer's old clipboard and a right click always did, and the app did the same within 2 seconds of copying. Ctrl+V and right clicks now send what you copied first. For right clicks the browser asks once to let the viewer read the clipboard.
- **No more stuck Windows key in the browser viewer:** a key whose release went to another window (the Meta key opening the desktop's launcher, a shortcut that took focus) stayed down on the computer, so every letter typed after it was a shortcut. The viewer now lets go of its keys when it loses focus, and lets go of any modifier the next key says isn't held. (The app already did.)
- **A connection a router cuts short says so:** when a computer is reached but a router on the way drops the rest (a one-way route between two networks, or a router's NAT acceleration), the app and the browser viewer say that, instead of "didn't answer".
- **The agent says why it can't show the lock or sign-in screen:** an agent installed for one person can't reach them (only the service can), and its log now says so instead of "Access is denied".
- **A Linux computer joined to a server stays on the server's agent:** opening the app put the agent it carries back in place whenever the two differed, undoing each update from the server (so the computer kept saying it needed one). The app now leaves an agent joined to a server alone, leaves the system service alone, and only puts its own in place when it's newer.
- **Removing a computer that runs the service, uninstalling it too, removes the service:** it used to remove a per-person install only, leaving the service running and unjoined.
- The agent's Get Log on Linux works for the system service too.
- A failure that repeats with every picture or every key (encoding, sending, input to a desktop that's gone) is logged every 10 seconds with a count, not each time.
- A wake-up signal inside the agent that couldn't be sent no longer leaves that connection waking late for good.
- **Installing controller support can't stay stuck:** an approval prompt nobody answers at the computer is given up on after 10 minutes (an answer that comes later is still reported), the computer's page takes an install it hears nothing about for 15 minutes as failed and offers Try Again, an install under way when the agent reconnects shows where it is, and the page says Installed when controllers work but Windows lists no version. The installer is checked again once saved and can't be changed until it has run.
- The app's computer page stops checking on an install or update while the app is in the background.
- The browser viewer no longer reloads the picture when the sound starts.
- **The web console's Agent Log stays put:** it fetched the log again every few seconds while open (back to the bottom each time, and an Activity entry each time).
- **The app's log viewer handles a large log:** filtering waits for a pause in typing and only the lines in view are drawn; Copy on a phone takes the newest part when the whole log is too big for the clipboard (and says so), and Copy and Share say when they fail.
- **Keep On set at the computer while the server couldn't be reached is kept** when the agent connects again, instead of the computer's page turning it off; a change made on the page while the computer was away still reaches it.
- **A recording in the app ends cleanly where the picture changes size or format** (a remote desktop resized, a fallback from H.265), instead of a frozen or broken file, and Video waits until a recording is saved. Closing the session while a recording is starting no longer leaves it running.
- Recording and log file names are made safe for any host or computer name.

### Security

- **The Windows service no longer shows a tray icon of its own:** its worker runs as SYSTEM, and that icon's menu opened the browser and windows as SYSTEM on the signed-in person's desktop. The person's own tray icon does all of it.

## [1.0.0-dev09] - 2026-10-04

### Added

- **Install Controller Support, when you choose:** a Windows computer's page, on the web console and in the app, shows its controller support driver (ViGEmBus) with Install Controller Support or Update Controller Support, and follows the install as it goes. Nothing installs on its own. A computer running Periscope as a service installs it quietly; otherwise Windows asks for an administrator's approval at that computer. Only its owner or an admin can start it, and it shows in Activity.
- **Logs can be copied, not only downloaded, and detailed logging can stay on:** a computer's agent log opens in a viewer with Filter, Copy and Download (Save in the app), on the web console and the app alike; Detailed Logging offers For an Hour or Keep On (until turned off, the log kept to its last 10 MB on Windows).
- **The app has the web console's session extras:** Record Session (MP4, saved on the device; the computer shows a notice), Frame Pacing and Video codec choice for Periscope computers, a live Send Microphone button in RDP, Copy the Computer's Clipboard, and in the terminal Smaller Text, Larger Text, Color Scheme, Copy, Paste and Clear.
- **Wake diagnostics, in the app and the web console:** the waking dialog has **Details**, showing what that wake did (the MAC and address it went to, the route and why, a router's interfaces and the command run there with its result, what the server answered, each resend, and how it ended). The server logs every wake as `wake:` lines, and admins can read its latest log lines in **Settings > Diagnostics > Server Log** on the web or **Manage Server > Server Settings > Server Log** in the app, with a filter, Wake Only, Copy, and Download (Save or Share in the app). The app's diagnostics log gets `WAKE` lines too.
- **Wake Through for agent computers** (the Computer page in the app, the computer's page in the web console): pick one of your SSH hosts, a router say, to send a computer's wake-up from inside its network, as saved hosts already can. Each person who can wake a computer picks their own, and the app and the web console share the choice. Leave it on Automatic for the usual order (an agent computer on its network, this server, or your Wake Routers).
- **Confirm Before Waking is shared with the web console** (Account > Wake Routers there, Settings > Wake in the app): with it on, both ask before any wake; with it off, both wake straight away.
- **Every wake shows the waking dialog, in the app and the web console:** Wake on a saved host or a computer, and the Computer page, show the beacon, how many wakes went out and for how long, then "{name} Is Awake" with Connect, or why it may not have arrived with Keep Trying. Closing it keeps watching and says when it's up. In the app, a computer from the server now wakes the same way as a host saved on the device, asking first when Confirm Before Waking is on and sending through your Wake Router when the server needs it.
- **A wake from the web console that nothing on the computer's network can send goes straight to its address**, as the app's does alongside its broadcast. It can cross from one network to another, and arrives where the router in front of the computer still knows it or its network card answers for it while asleep; if it doesn't come up, the wait says so and suggests a Wake Router on its network.
- **Wake Routers in the web console, one list with the app** (Account > Wake Routers): the routers set in the app's Settings > Wake are now kept with your account, so the app and the web console share them, with Add Router, Detect Networks, Edit Networks, Make Default and Remove on both. When no agent computer on a machine's network is online (or the server runs in Docker), the web wakes saved hosts and agent computers through the router serving that machine's network, asking for the router's sign-in (not saved), as the app does.
- **Export Hosts in the app** (Settings > Backup and Import): your hosts as a file, without passwords, keys, jump hosts or tunnels, in the same format as the web console's Export Hosts, and the app imports those files too. Import now treats a different username on the same address as a different host, as the web console does.
- **Saved hosts on the web are organized like the app's:** sort by Recently Used, Name, Online First or Order Added; tag chips and `tag:` searches filter hosts too; groups collapse, and can be renamed, ungrouped or shared from their menu; Duplicate; Files opens a host's files without a terminal; Edit Host shows its Trusted Key with Forget; Import reads .rdp, Remmina, ssh_config and Periscope JSON files and Export saves your hosts as JSON; and `/`, `n` and `?` are keyboard shortcuts.
- **Web desktops on a phone or tablet work like the app:** Show Keyboard (or a three-finger tap) brings up the device's keyboard and types into the computer in its own keyboard layout; tap to click, long press or two-finger tap to right-click, two fingers to scroll, pinch to zoom and pan, Fit or Actual Size, Trackpad mode with the computer's pointer, and the magnifier. 3840 × 2160 and Server's Own Size (VNC) are new desktop sizes, and a VNC desktop now really takes the size chosen.
- **Web terminal, closer to the app:** hosts that ask for a verification code or other questions at sign-in (keyboard-interactive, 2FA) can be opened, with the questions shown in the sign-in card; a dropped connection reconnects by itself up to three times, keeping the scrollback; Ctrl+Shift+F opens Find; password managers can fill the sign-in; and Choose Key File loads a private key from a file.
- **Waking on the web works as in the app:** saved hosts show whether they answer (online, asleep, offline), Wake keeps checking until the host is up and then offers Connect, and opening a sleeping host (or a session that couldn't reach one) offers Wake and Connect: the same beacon, wake count and clock as the app, resending every 15 seconds for up to two minutes, then connecting by itself when it answers.
- **Hosts shared with you, in the app too** (with web console hosts sync on): a Shared with You section lists hosts other people on the server shared with you, read only, with Save a Copy. Your own hosts get Share (Everyone on this server, or chosen people), the same as the web console, and the server switch for the web terminal is in the app's Server Settings.
- **Files, Power and several sessions in the web terminal:** a Files button browses the host over SFTP (open, download, upload, make folders, rename, delete), a Power button sleeps, restarts or shuts it down over the same connection (asking for the `sudo` password if needed), and the **+** opens more sessions as tabs, to the same host without signing in again or to another host. File actions and power changes are in Activity.
- **The look follows you between the app and the web console:** theme, accent, pure black, less motion and the terminal's color scheme, the newest choice winning (with Sync App Settings and the web console's hosts on). Text size and spacing stay per device.
- **Microphone in web RDP desktops:** an RDP host's Connection Options has Send Microphone (the same choice as the app's). When the computer asks for a microphone, the browser asks to use yours and sends it, with a toolbar button to mute it.
- **Trusted keys and certificates are shared between the app and the web console:** trusting an SSH host key or a certificate on one side trusts it on the other where it has none, so you aren't asked twice. Different ones are never swapped, and What Sync Changed says so.
- **The web terminal has the app's conveniences:** Find, text size, the app's seven color schemes, Copy, Paste, Clear, Full Screen, and on a touch screen a key row with sticky Ctrl and Alt, Esc, Tab, arrows, Home, End and paging.
- **Wake Through, on the web too:** a saved host can be woken through one of your SSH hosts (a router, say), the way the app does, and the choice is the same in both. Pressing Wake asks for that host's sign-in (not saved) and sends the wake-up from inside the computer's network, saying which interface it used. When the web can't wake a computer any other way, it now says exactly why: where the computer and the server are, and which of your agent computers are online and where.
- **Quick Connect** (web console, Add Host): opens a terminal or desktop to an address without saving it. The server keeps it for an hour, out of the lists and the app's hosts, then forgets it.
- **Server backups in the app** (Manage Server > Backups; admins): the same as the web console's, with the schedule, the kept list (download, restore, delete), Back Up Now, and Restore From File.
- **Generate A Strong Sync Passphrase, and see it again** (app: Settings > Account > Sync): a made-for-you 25-character passphrase with a note to keep it safe, and a Sync Passphrase screen to copy it, save it to a file, or read it out for another device.
- **Hosts sync field by field, and say what won** (app: Settings > Account > Sync > What Sync Changed): a name changed on one side and notes on the other both stay. Only the same field changed in both places is a clash, settled by the newer edit (the web console's when the times can't tell), with both values kept, the reason shown, and a button to take the other one back. The history also lists what came in, what went out, and hosts added or deleted. The web host list shows when a host was last edited and refreshes by itself.
- **A host looks and works the same in the app and the web console:** its MAC address, favorite, tags, notes, Remote Desktop Gateway, sound, shared files and view only now sync both ways along with the rest, and the system it runs shows as its logo on the web. The web list sorts favorite hosts first and shows tags and notes, and the host form has the same fields (MAC address, tags, notes, favorite).
- **Wake a saved host from the web console:** a host with a MAC address has a Wake button, sent through a computer on its network (or from the server if it's on it) and recorded in Activity.
- **Server backups** (web console: Settings > Backups; admins): a copy of everything the server keeps, made on a schedule (daily, weekly or monthly at a time you choose, keeping the last 1 to 99) or with Back Up Now, each one downloadable and deletable. **Restore** puts the server back to a kept backup or a file you bring (it checks the file, backs the server up first, then restarts), and a brand-new server's first-run page can **Restore From A Backup Instead** with the setup code. Recorded in Activity. `PERISCOPE_BACKUP_SCHEDULE`, `_TIME`, `_RETENTION` and `_PATH` set it from the environment.
- **Hosts in the web console, asked once, and a way to keep one off** (app): the first time a device is signed in to a server that has the web terminal on, it asks whether to show its SSH, VNC and RDP hosts in the web console (you can change it in Settings > Account > Sync), and a host's settings have **Keep Off the Web Console** for one only that device can reach or one you'd rather the server not list. The web Saved Hosts page now says the server has to be able to reach each address.
- **A home and a remote address for the server** (app: Settings > Periscope Server > Server Addresses): set the address you use at home and the one you use everywhere else, change either whenever you like, and the app uses Home when the server answers there and Remote when it doesn't, switching by itself as you come and go. A Home or Remote pill says which is in use, in Settings and on the server's heading in the host list. With one address, nothing changes.

### Changed

- **One version for all of Periscope:** the agent, the server and the web console now carry the release's version, the same as the app (1.0.0-dev09), instead of 0.1.0. Updates to an agent are still offered by its build, so a rebuild is offered too.
- **The app and the web console use the same words:** hosts are kept in Groups, Favorite replaces Star, Connect Once is Quick Connect, a saved host is deleted (after asking), and Reconnect, Shared Files, Play Sound, Send Microphone, Low Bandwidth, Tight Spacing and Special Keys read the same on both. The web console also asks before deleting a file or undoing a change, uses the app's Title Case labels, and its server messages are plainer.
- **More of the app's session screen in the web desktop viewer:** it signs in again by itself (three tries) when the connection drops, records the session to a WebM file with the computer's sound, goes Picture-in-Picture, and connects through a Remote Desktop Gateway. A host can also start view only, without sound or without a session folder. They're in the host's Connection Options.
- **A desktop host's display choices are the same in the app and the web console:** quality, keyboard layout, desktop size and the desktop effects set on the host in either place reach the other (the web's text size stays on the web). They go with Show My Hosts in the Web Console.
- **Display options for web desktops, as the app's host settings have them:** Quality, Desktop Size (follow the window or a fixed size that stays), Text Size on the computer, Keyboard Layout and the desktop effects (wallpaper, animations, visual styles, font smoothing), on the host (Edit) and on the connect form for one session. They live in a Display Options section.
- **The web RDP and VNC desktop matches the app's session screen:** a full-window viewer with the same floating toolbar the agent's browser viewer has (a tab at the top that folds the bar away), full screen that sends Alt+Tab and the Windows key to the computer, sound, a keys row for touch screens (sticky Ctrl, Alt, Shift and Win, arrows, Esc, Tab, F1 to F12, Ctrl+Alt+Del), touch as a trackpad (drag to move, tap to click, two fingers to right-click or scroll) or direct, View Only, Send My Clipboard and Copy the Computer's Clipboard, Session Files, Save Screenshot and Session Info with live numbers.
- **Authentication for RDP hosts on the web** (Automatic, TLS only, NLA), the same setting as the app's, saved on the host and kept the same between the app and the web console. KDE's remote desktop needs TLS only.
- **One search box on the Computers page** narrows the computers and the saved hosts together (words like `tag:` and `status:` still apply to computers).
- **Settings in the web console is a few short tabs** (General, Sign-In, Notifications, Features, Connection) instead of one long stack, in plainer words; a tab has its own address (`/settings#sign-in`).
- **Activity folds a run of the same event into one row** ("T signed in, 9 times", with the time span), unless it can be undone or has changes to show; Deploy's agent builds sit in even cards.
- **The web console reads like the app:** Devices is now **Computers** and holds the saved hosts below the computers (the separate Hosts page is gone; the old address goes to Computers), Sessions has a friendly empty state, the admin pages (People, Deploy, Activity, Settings) sit under an **Admin** heading in the sidebar, and the wording matches the app's (Add Computer, Saved Hosts). The Account page's note about turning on sync points at Settings > Account in the app.
- **A host saved on this device and the same computer on the server offer each other** (app): when a saved host is the same machine as one of the server's computers (matched by address, MAC or name), its sheet has **Connect Through** the server (when it's on, reachable from anywhere), and the server's computer has **Also Saved on This Device**. The server's computer list now includes each computer's wired and Wi-Fi addresses and MACs for this.
- **A server's computers can be woken, and managed, from the host list** (app): an offline computer the server can wake offers Wake in its sheet and in the "offline" note, and every server computer has a Computer Page row (share, tags, history, share link, update) instead of those living only under Manage Server.
- **Sessions and Files cover the server too** (app): the Sessions tab, when empty, shows who else is connected on the server, and Files lists the server's computers that are on and opens their files over a session.
- **Everything about your account and the server is under one card at the top of Settings** (app): it shows who is signed in, the server, the Home or Remote address in use and how syncing is going, and opens Settings > Account, where sign-in, addresses, sync (moved here from Backup and Import), Manage Server, Help Someone and Open Web Console now live. Backup and Import keeps files and imports only.
- **The host list says so when the server is a problem** (signed out, or can't be reached), with a button to sign in again or try again; nothing shows when it's fine.

### Fixed

- **The picture froze when a game or a monitor change switched the computer's resolution mid-session** (clicks stopped working too, until someone connected again). The agent now takes the screen again within a second.
- **A browser's picture could stop changing on a phone while the computer kept sending it.** The browser viewer now notices frames that are decoded but never reach the screen and attaches the video again (then reconnects if that isn't enough). Like the app, it now reports what it decodes and shows to the computer's log every two seconds.
- **On a phone, the browser's picture froze for a moment on the first tap.** That tap turns the sound on, and the sound played from the same element as the picture, which held the picture still while it lined up. Sound now plays from its own element, so the picture never stops. The browser viewer also no longer restyles the video for the computer's pointer shape on a touch screen, applies shape changes at most ten times a second, and shows trackpad mode's pointer from the first picture. The agent's detailed log counts pointer shapes sent.
- **Reconnect did nothing after Disconnect** in the browser viewer (or after another device or the server took the session). It now connects again, and Disconnect says "You disconnected from {computer}."
- **Quality dropped sharply after a single slow round trip on Wi-Fi** (15 Mbit/s down to under 2, with no loss). The agent now backs off only when the delay is still there in the next report.
- **Game controllers say why they aren't working:** the agent's log says at startup whether controllers can be plugged in (on Windows they need the ViGEmBus driver), and checks again for each connection, so installing the driver no longer needs a restart (the computer's page shows Game Controllers once the agent next checks in with the server). The browser viewer reports each controller it finds to the computer's log, names the missing driver in its notice, and no longer says a computer can't take controllers when a button was pressed before the computer had answered.
- **On a phone, the bottom of the session menu (Disconnect) couldn't be reached** when the special keys were showing. The menu now ends above them and scrolls, in the browser viewer and on the web console's desktop page.
- A viewer that hangs up is let go at once, instead of the computer sending it the screen for 30 more seconds.
- **Browsers couldn't connect to a computer when the web console was opened from a public address (a Cloudflare Tunnel, say):** Chrome-based browsers block a public page from reaching your home network unless you allow Local network access for the site. The viewer now says so and how to allow it. Also: the relay answers from the address it was reached at (a server on several networks lost its replies), an agent lets several viewers join at once (a browser retrying no longer knocks out the app), waits 20 seconds before giving up on a dropped connection, and logs exactly why a join failed. Agent viewers get Fit to Window and Actual Size.
- **A Windows computer's disks are named by letter and volume name** ("C: Windows (System)", "D: Games"), in the web console and the app, instead of all showing as Home Disk. The Game Mode item in the app's session menu has its icon.
- **Connecting to a computer on another of your home networks failed when the relay was off or the public address was a Cloudflare Tunnel.** The relay is now always offered on the server's own networks (and its Tailscale address), and an agent at home is told the server's home address for it, never an internet one it can't reach.
- **A Windows computer with Hyper-V, WSL, VirtualBox or VMware is woken by its real network card:** its agent reported their virtual adapters as wired, so the server could pick a virtual adapter's MAC and address for the wake, which never arrives. They're now reported as Virtual and left out of waking (a Hyper-V external switch carrying the computer's own network still counts), and on Linux taps and VMware and VirtualBox host networks are left out too.
- **A wake from the web says when it couldn't have worked:** a server in Docker's usual networking can't reach the computer's network, but used to report the wake as sent. Now it's only "sent" if an online computer on that network passed it on or the server is on that network, and otherwise says what to do (leave a computer with the agent on there, or run the server with host networking).
- **Found by a code review of this release's work:**
  - **Sync can't delete your hosts after a server reset:** the app's record of what it last agreed with the web console is now tied to its server, and a sync that would drop most of this device's hosts at once (a server restored from an older backup, or a different server) keeps them and sends them back, saying so in What Sync Changed.
  - **Long notes and names stay whole here:** only the fields that really changed are written back, so notes cut to the server's limit don't overwrite longer ones, and a trailing space doesn't make a host send again every sync.
  - **Edits made by the app itself no longer win clashes:** a learned MAC address, a found system, a key or a tunnel don't count as an edit.
  - **Quick Connect now connects** (the page used to say "No such host"), closing a terminal tab keeps it closed, the Power dialog no longer sticks after an action, and the microphone is released when a session ends or reconnects.
  - **A backup or restore can't be left half done by a browser that leaves:** they run to the end on the server, and a restore is staged only once it can finish. The backup copy no longer holds the live database, a future-dated backup file can't push out the real newest ones, an unpacked backup is capped, and two restores can't run at once.
  - **Wake only through your own computers, and only for the host's owner;** SFTP delete refuses a disk's top however it's spelled, and an upload keeps the file it replaces until the new one is in place.
  - **The 30-second give-up in the browser viewer no longer fires while someone is typing a password or being asked to allow the connection.**
  - **Windows files:** `/C:/…` paths and odd spellings are understood, back no longer leaves the Files screen after one failed folder, and a path keeps its slash style going up.
- **Back no longer gets stuck in a Windows computer's files (app):** the files screen only knew `/` as the top, so on a Windows computer (`C:\Users\…`) back tried to go up from a path it didn't understand and never left. Windows drives and network shares are understood now, and with a folder that wouldn't open showing, back leaves.
- **A viewer that can't connect leaves a trail in the agent's log:** what addresses it offered (and whether a browser hid its network address), how far the connection got (a path found, encrypted, lost) and how many packets from it ever reached the computer, so a firewall or router blocking the connection is told from anything else.
- **The app says "no way to reach it was found" when a connection never came up,** with how much got through, instead of "the agent went away" (which means a connection that worked and then stopped).
- **A connection that never gets in now says so:** the browser viewer waited on "Still working…" for good when the computer didn't answer. After 30 seconds it shows "Couldn't Connect" with the likely reasons (asleep or offline, a firewall, a network blocking direct connections) and a Try Again button.
- **Account page:** the Reduce Motion switch sits on the right like the others, and the subtitle reads "Signed in as jay (admin)".
- **A host edited in two places no longer loses one of the edits:** the whole host used to go to the server's copy, so a name changed in the app could vanish when the web console had changed anything else. A save in the web console is also refused if the app changed the host since it was opened, and the app doesn't overwrite a host the web console changed while it was sending.
- **A host option the server doesn't keep no longer makes it refuse the whole host** when the app syncs: it is left out and the rest is kept.
- **Browser viewer toolbar and menu on a phone:** buttons that weren't due yet (connection quality, monitors, touch, keyboard, chat) drew as empty boxes in the toolbar; the connection bars and the monitors icon now show dimmed until the computer reports in, and the others no longer take room. The More menu is as tall as the screen you can see and scrolls to its last item, with a soft edge and a slim scrollbar showing there is more.
- **A web desktop remembers the certificate you trust:** "Trust and Connect" is kept for the host, so it isn't asked about every time.
- **Every password field can be shown:** the web terminal and desktop sign-in (password and key passphrase), the single sign-on client secret, and the app's SSH sign-in prompts and agent password box now have the eye to show what's typed.
- **A web desktop that can't connect says where the server tried:** "10.0.0.5:3389 refused the connection" (or "couldn't reach") with what to check, since the connection is made from the server, not from your browser.
- **Computer pictures are never blank:** a blank frame (the video torn down as the browser tab closes, a texture not ready in the app) no longer replaces a computer's last good picture, and the pictures show the system's logo in the corner on the Computers page and a computer's page, as the app's host cards do.
- **A computer no longer stays "in use" by a viewer that vanished** (agent): a phone put away or a tab killed left the agent waiting for a goodbye that never came, so it kept saying someone was connected (and held updates back) for hours. A connected viewer that sends nothing for 30 seconds is now let go.
- **Signed out of the server is no longer a dead end in the app:** when the server says this device's session is over, Settings > Periscope Server shows "Signed Out" with the address that said so and a **Sign In Again** button, and the Manage Server screens offer the same instead of only Try Again. Your hosts and settings stay.
- **Single sign-on works with Authentik and Auth0.** Their issuer addresses end in a slash, which the server took off, so it never recognized them ("unexpected issuer"). Both forms of the address work now.
- **Signing in by a provider with an address someone here already has no longer makes a second account.** When the provider doesn't say the address is verified (Authentik's default since 2025.10), the sign-in is refused with a pointer to add the provider from Account; new accounts only keep an address the provider vouches for.
- **Authelia 4.39 and later sign people in with their name, username, email and groups**, which those versions only give from the provider's userinfo.
- **The apps on Linux and Windows hear about every sign-in error** instead of waiting five minutes when the server turned the sign-in down before it reached the provider.
- **Adding a provider from the app never links it to the wrong person:** a link that ran out is refused, instead of going to whoever the browser was signed in as.
- **Password sign-in comes back on its own** when it was turned off in Settings and the provider an admin signs in by is turned off, the same rule as the environment's setting.
- **The compose file passes `PERISCOPE_OIDC_SCOPES`, `PERISCOPE_OIDC_CLIENT_SECRET_FILE` and `PERISCOPE_PASSWORD_LOGIN` through**; set in `.env`, they were ignored.

### Security

- **The app's single sign-on no longer passes the session through the `periscope://` link**, which another app could claim. The link carries a one-time code that only the app that started the sign-in can turn into a session.

## [1.0.0-dev08] - 2026-10-02

### Added

- **Hosts and a web terminal** (off by default; an admin turns it on in Settings > Security or with `PERISCOPE_WEB_TERMINAL`): each person saves machines on the server and opens an SSH terminal to one from the browser. The host's key is confirmed the first time and refused if it changes. Passwords and keys are typed each time and never kept.
- **VNC and RDP desktops in the browser:** a saved host opens as a desktop with the picture, pointer, keys, clipboard text and Ctrl+Alt+Del. RDP desktops play the computer's sound, and a session folder shows up on the computer as a drive named Periscope and on the page as a Files panel; it's deleted when the session ends.
- **Shared hosts and folders:** share a host, or a whole folder of hosts, with everyone on the server or chosen people. They open it with their own password, and hosts added to a shared folder later are shared too. Share a folder from the web console or from a group's menu in the app.
- **The app's hosts in the web console** (Settings > Backup and Restore > On the Server, off by default): your SSH, VNC and RDP hosts and the ones saved in the web console become one list, both ways, with the app's groups as folders. The server sees where each host is and its user name, never passwords or keys.
- **Keep your connections on the server** (app: Settings > Backup and Restore > On the Server): an encrypted backup of your hosts (and, if you choose, passwords, keys and settings), locked with a sync passphrase the server and its admins never see. Restore the latest or one of the last five versions, or delete it. A new device signed in to a server that keeps your connections offers to bring them in, and Account on the web shows what's kept. `PERISCOPE_SYNC_MAX_MB` limits the size.
- **Keep In Sync Automatically:** merges hosts, snippets (and, if you choose, saved passwords and SSH keys) between your devices host by host, so an add, edit or delete on one reaches the others.
- **Sync App Settings** (on by default): your look, wake, session and terminal choices are the same on every device you sync, the newest choice winning. Things that depend on a device (text and terminal font size, touch aids, folders, the app lock, the signed-in account) stay per device.
- **A screen to review hosts changed in two places:** when a host is edited on this device and on the server, sync keeps the server's and Settings > Backup and Restore > On the Server shows "Changes to Review", with what differs, so you can use this device's, use the server's, or keep both.
- **Share links:** a link to watch one computer for 15 minutes to 7 days (and optionally a number of opens), for someone with no account. Watch only, asked at the computer first unless you turn that off, ending when the link does. On a computer's page and in the app; recorded in Activity.
- **Files in the browser:** a computer's page can browse its folders, download, upload (up to 100 MB), make folders, rename and delete without a screen session, for computers that let people in right away and people with the files right. Everything is in Activity.
- **Computer pictures:** the Devices page shows each computer's last picture, from the browser viewer and from sessions in the Android app (when one ends, and every few minutes). Seen only by people who can connect to it. Settings > Security > Computer Pictures turns it off and deletes them.
- **The performance overlay shows dropped pictures** (app, Periscope computers): pictures skipped per second because the phone's decoder was behind, and gaps from lost packets, with a plain line saying the phone (not the network) is the limit when that's what it is.
- **H.265 (HEVC):** in the browser viewer (Linux computers with an AMD or Intel graphics card that encodes it; Chrome and Edge decode it in hardware), in the Android app (Settings > Video Codec, H.264 by default), and on Windows computers with an NVIDIA or AMD graphics card (not yet tried on real cards). Automatic uses H.265 where both sides can and falls back to H.264 by itself when it won't decode.
- **Record Session** (browser viewer, More menu): saves the session to a WebM file on your computer, with a REC timer, and the computer shows a notice that it is being recorded.
- **View Only and Allow 10 Min when someone connects** (Linux): the notification at the computer offers Allow, Allow 10 Min, View Only and Deny.
- **Linux service for the whole computer** (first stage): `sudo periscope-agent install-service` runs the agent as root from systemd, so a computer is reachable at an X11 sign-in screen and in any X11 session. On Wayland, the system service reads sign-in screens, lock screens and sessions from the display framebuffers (works on KDE Plasma Wayland; not yet tried on a real sign-in screen). `sudo tool/drm_test.sh info|grab|serve` tries it.
- **Windows service tray icon:** who's connected, notices as notifications, and a way to the settings page, for whoever signs in.
- **The app can finish what the web console does:** set up a brand-new server, use an invite or reset link pasted in, turn Computer Pictures on or off, and see the server's data size and agent builds folder.
- **Cleaner computer and server pages in the app:** the access choice on a computer's page no longer wraps, and the two Manage Server rows in Settings are now Manage Server (in the app) and Open Web Console (in the browser).
- **Your shortcuts reach the computer in full screen** (Chrome and Edge): Alt+Tab, the Windows key and Ctrl+W go to it, not the browser; hold Esc to leave full screen.
- **Extra keys in the browser viewer on a touch screen:** a row above the keyboard with Esc, Tab, sticky Ctrl, Alt, Shift and Meta, the arrows, Home/End/paging, Del, Ins, F1 to F12 and Ctrl+Alt+Del.
- **Connecting says where it is:** the browser viewer shows each step and, if it takes a while, says why it might be slow (the computer asleep or offline, or a network blocking direct connections).
- **Activity shows what changed, and can undo it:** changes to a computer, someone's role, the server's name and the password policy show *was → now*, with **Undo** (web and app). It refuses when something has changed again since. An agent update finishing is recorded too.
- **Sign-in provider logos:** Authentik, Authelia, Keycloak, Pocket ID, Auth0 and Google show their logo on the sign-in button, in Account and in the admin list (web and app).
- **Agent update progress:** a computer's page and the Devices list show where an update has got to (sent, downloading with a percentage, waiting until nobody is connected, installing) and, when it fails, why, with Try Again. An agent too old to report progress says so.

### Fixed

- **Hosts shown in the web console no longer vanish from the app:** a host with a very long name or folder, or one an older server won't keep, is cut or left alone instead of being read as deleted on the next sync.
- **A shared folder's sharing ends with the folder:** moving or deleting the last host in a shared folder forgets who it was shared with, so a new folder of the same name starts private.
- **Session folders (RDP in the browser):** closed however the session ends, unfinished uploads no longer linger, and a session ends if the remote computer fills the folder past its limit.
- **Computer pictures from the app** fit the server's size limit for tall or busy screens, and web sound that falls behind is dropped instead of playing late.
- **Notices at the computer go away by themselves** (Linux): "Periscope Agent Is On" and the like stayed on screen until closed. They now show for about 10 seconds (a pairing code for a minute); only the question that needs an answer stays.
- **Updating the Windows agent (per-user install) works:** the new build was refused as "already running" and the old one came back every time, with a visible terminal window. The new build now waits for the old one to end and starts without a window.
- **A computer no longer stays "in use" after its viewer is gone,** which held an update back forever. Restart the agent once (or connect and leave) on a computer stuck like this.
- **The update status in a computer's page stays inside its card** while downloading.
- **Updates no longer get stuck behind a cache:** the server's downloads are never cached (Cloudflare keeps `.exe` files for hours by default), and an agent adds the build's checksum to the address it fetches.

### Security

- The web terminal and web desktops are off until an admin turns them on. They pin each host's key the first time and refuse a changed one, and passwords and keys are typed each time and never kept.
- Share links are watch only, expire, and ask at the computer first unless you turn that off. A shared folder forgets who it was shared with when its last host leaves it.
- Your synced connections are encrypted on your device with a passphrase the server never sees; a push from an out-of-date copy is refused so devices can't overwrite each other.
- An RDP session folder is private to the person who opened it, capped in size and deleted when the session ends.

## [1.0.0-dev07] - 2026-10-01

### Added

- **Offline alerts:** turn on Offline Alerts on a computer's page and the server messages you when it's been offline a while (5 minutes by default) and when it's back, through ntfy, Gotify, Apprise, Discord, Slack or a JSON webhook and/or email to the admins. Settings > Alerts, with Send Test, or `PERISCOPE_ALERT_...` in the environment.
- **Sessions:** a page (and an app screen) of who is connected to which computer right now and for how long, with **End Session**. The viewer is told it was ended from the server and doesn't reconnect by itself. Recorded in Activity.
- **Windows service for the whole computer:** `install-service` (or the Add a Computer page's service command) runs Periscope Agent as SYSTEM from before anyone signs in. You reach the sign-in and lock screens and UAC prompts, and it survives people signing in and out. Files are handled as the person signed in, never as SYSTEM; the settings page and command-line settings are for administrators; the program lives in Program Files and its data in ProgramData with administrator-only access. The per-user install stays the default, with no administrator needed.
- **The app's Performance overlay** for Periscope Agent sessions also shows packet loss and the path (LAN, internet or relay), what the network allows when the picture is held back, and a plain-language line on what's slow.
- **Manage the server from the app** (Android, Linux and Windows): Settings > Periscope Server > Manage Server has your account (name, email, password, two-step with its QR code and recovery codes, sign-in methods), your computers (search, add, rename, tag, share with Control, Files and Clipboard rights, wake, logging and its log, history, remove, and select several to act on together) and, for admins, People, Deploy, Activity and Server Settings (name, password policy, email, single sign-on providers). What your role can do on the web, in one place.
- **Add a single sign-on account from the app:** the server gives the app a one-time permission for it, so a provider can be added to your account without signing in again in a browser.
- **Single sign-on and Forgot password in the apps:** signing in to a Periscope Server from the Android, Linux and Windows apps lists its providers as **Continue with ...** buttons (the password form goes away when passwords are off), and **Forgot password?** sends the reset email. The provider's page opens in the browser, and the server hands the session back to the app (a `periscope://` link on Android, this computer's own loopback address on Linux and Windows; it refuses any other return address).
- **Clearer Performance in the browser viewer:** each number is colored green, amber or red by whether it's fine, frames dropped are shown, and a line says in words what's slow (packet loss, the relay, a slow decoder, the network's limit). **Frame Pacing** (More) offers Lowest Latency, Balanced and Smoothest, for choosing delay against smoothness.
- **Periscope Agent for Windows** (10 and 11, x64): the agent now runs on Windows, installed for the signed-in person with no administrator needed and started at sign-in. Screen capture through Desktop Duplication, H.264 on the graphics card (NVIDIA, AMD, or Media Foundation, with a software fallback), mouse, keyboard, sound and clipboard; game controllers through the ViGEmBus driver. Add a Windows computer with the install link (a PowerShell one-liner) or by hand.
- **Periscope Agent (Linux):** Periscope's own way into a computer. The screen straight from the graphics card at up to the monitor's refresh rate, sound, every monitor, and a clipboard that carries text, pictures and files. Pair a device with a code shown on the computer, allow a connection once, or use a password or a one-time code. A tray icon and a settings page on the computer; uninstall from either.
- **Email and single sign-on from the environment:** `PERISCOPE_SMTP_...` and `PERISCOPE_OIDC_...` (and `PERISCOPE_PASSWORD_LOGIN`) in a `.env` set them, show them locked in Settings, and take priority over what's saved; secrets can come from files (`_PASS_FILE`, `_CLIENT_SECRET_FILE`). A provider set this way stays as an ordinary one if the variables go. New people from a provider are never the first account (setup comes first), and passwords stay on until an admin has linked a provider, so nothing locks everyone out.
- **Email on the server (optional):** set an SMTP server in Settings (or PERISCOPE_SMTP_... in the environment) and people can reset a forgotten password themselves with **Forgot password?**, an admin's reset link also goes to the person's inbox, and an invite can be emailed as it's made. Everyone adds their address under Account. Send Test tries the form without saving it. Asking for a reset says the same thing whether or not the account exists. Without SMTP, everything stays a link an admin hands over.
- **Single sign-on (OpenID Connect):** sign in with Authentik, Authelia, Keycloak, Pocket ID, Google or any OpenID Connect provider. Admins add providers in Settings (the server checks the address as it's saved); people get a Sign in with button, link by verified email or from Account, and a provider can optionally add new people and make admins by a claim (promotions only). Password sign-in can be turned off once a provider works, with PERISCOPE_PASSWORD_LOGIN=on as the way back.
- **Windows agents are matched to the Windows build** on the server's Deploy page and in updates (they report the same processor as Linux, so they were being compared with the Linux build), and the server image now carries the Windows agent, so a Windows install link has something to download.
- **Devices page:** an offline computer that can be woken says so and has a Wake button in its row (then shows Waking… until it answers); wake-ups and tag changes read properly in Activity; names no longer wrap in the list; the list is a proper card layout on a phone.
- **Choose what each person a computer is shared with may do:** Control (pointer, keyboard, game controllers), Files and Clipboard, each on or off. A person with none can only look. The computer's agent holds to it, so it doesn't depend on their browser or app behaving, and Activity names anyone given less than everything.
- **Tags, filters and bulk actions on the server's Devices page:** tag computers, narrow the list with `tag:`, `group:`, `os:`, `owner:`, `status:` and `agent:` (and `-` to turn one around), tick several and Wake, Move, Tag, Update Agent or Remove them together. Every computer is reported on separately, so a bulk action never fails without a word.
- **Wake a sleeping computer from the server:** its page shows **Wake** when it's off and has reported a network address. The server has an online computer on the same network send the Wake-on-LAN packet (and sends one itself when it shares the network), so one always-on computer per site wakes the rest.
- **Periscope Server (Docker):** your own remote access hub. Accounts with roles, invites, password policy and two-step verification; computers added with install links or deploy keys, shared with the people who need them; agents updated from the web page; Help Someone links for one-off support; an activity log. Connections go straight between device and computer where the network allows, and through the server's relay where it doesn't.
- **Any browser as the viewer:** Connect from the server's web page, with touch, the keyboard, monitors, files, clipboard and sound, as in the app.
- **Agent hosts in the app,** and signing in to a Periscope Server to list its computers.
- **Files over agent sessions:** Browse Files, Send Files, drag and drop onto the picture (pasted where dropped), and copy and paste of files both ways.
- **Connection quality** in agent sessions: green, amber or red in the toolbar, a note when the picture is lowered for a slow network and when it's back, and round trip and path in Performance and Session Info.
- **Quality that follows the network:** bitrate, frame rate and then size come down on a slow connection and go back up after.
- **Sessions survive changing networks:** switching between Wi-Fi and mobile data reconnects by itself, keeping the last picture and the monitor you were on.
- **Game controllers in agent sessions:** controllers held at your phone, computer or browser play as Xbox controllers on the computer. The browser and the Android app can also capture the mouse for games (Capture Mouse), with the computer's pointer drawn where it is.
- **Virtual Display** (Monitors menu, KDE Plasma 6): the computer adds a display the size and refresh rate of your screen and shows it alone, so a phone gets a desktop that fills it. It turns with your phone, becomes the primary display in Game Mode (where games open), and goes when you disconnect.
- **A page for each computer** on the server: its system, model, hardware, disks, battery, networks (with MAC addresses) and agent, who can reach it and how, notes, and its history. Rename it, change its group or whether someone at it is asked first.
- **Game Mode** in agent sessions (app and browser): smooth motion first on a slow network (smaller rather than choppier), the least delay from the computer to your screen, and a virtual display as the primary display. Remembered per computer.
- **Chat** between whoever's connected (app or browser) and whoever's at the computer: messages arrive there as notifications with a reply box, and in the agent's settings page and a help session's terminal; nothing is lost when the connection drops.
- **Diagnostics:** detailed logging on an agent for an hour (it turns itself off), from the computer's page on the server or the agent's settings page, and its log fetched from either, without being at the computer.
- **Out-of-date agents** show in Devices, with Update Agent for admins to update just that computer.
- **Help codes:** Help Someone gives a nine-digit code to read out; the person types it at the server's /help page, with no link to send. The helper sees when they've opened it.
- **Appearance on the server's web page** (Account), as in the app: light, dark or the system's theme, an accent color (any color, picked by hue, saturation and brightness), pure black, text size, compact spacing and less motion. Choices like the theme and the device filters slide between options, as the app's do.
- **A collapsible sidebar** on the server's web page (Ctrl+B), as in the app.
- **Files Folder** in Settings, on computers and phones: where every file you save goes. **Choose Where to Send** and **Choose Where to Save** ask for a folder each time instead, and **Send Files Here by Default** picks one per computer.

### Changed

- Files saved from RDP sessions follow the Files Folder and Choose Where to Save.

### Fixed

- **A bad agent update puts the old build back:** a freshly updated agent is on trial, and one that keeps failing to stay up is replaced by the build before it, so an update can't leave a computer unreachable.
- **An agent no longer installs an update that isn't a program for its computer:** it checks the download is a Windows x64 program (or a Linux one for its processor) before replacing itself, so a server that names the wrong build can't leave it unable to start.

### Security

- Agent connections are encrypted end to end (WebRTC), with each side's identity pinned; a relayed connection can't be read by the server.
- Pairing codes are used for a key exchange (SPAKE2) and never cross the network.
- The server keeps passwords as Argon2 hashes and sign-in sessions as hashes, holds back repeated wrong tries, offers two-step verification, and serves its pages with a strict content security policy.
- Single sign-on returns an app only to its own `periscope://` link or this computer's loopback address, never anywhere else; adding a sign-in method from an app uses a one-time ticket good for two minutes.
- The Windows service keeps its program in Program Files and its data in ProgramData, closed to everyone but administrators; files are handled as the person signed in, never as SYSTEM; its settings page opens only for an administrator.
- An agent refuses an update that isn't a program for its own computer, and puts the build before it back if a new one keeps failing.
- An alert webhook address and its token are secrets: shown only as their last characters and never sent back out.

## [1.0.0-dev06] - 2026-09-28

### Added

- **Encrypted VNC:** servers that offer encryption (TigerVNC, servers built on libvncserver, QEMU) are now connected to over TLS, with the VNC password, a user account or no sign-in inside it. A server with a certificate is asked about the first time, as RDP servers are, and a changed certificate stops the connection before any password is sent. Session Info says whether a VNC session is encrypted and whether the server's identity was checked.
- **RealVNC's encrypted sign-in (RSA-AES):** RealVNC Server, which Raspberry Pi OS came with before Bookworm, turns down VNC clients without it by default; Periscope now signs in to it, with the session encrypted. The server's key is asked about the first time and pinned, as certificates are. TigerVNC servers that offer it work too.
- **UltraVNC's Windows sign-in (MS-Logon II):** give the host a Windows username (DOMAIN\name works) and password. Like UltraVNC's own viewer warns, it protects the password only weakly and doesn't encrypt the session; use it on a network you trust, or through an SSH host.
- VNC servers that sign in with a user account and password (not just a Mac's) are supported; the username field now says Username (Optional).
- **The VNC clipboard carries any language** (Chinese, emoji, accented letters) with servers that have the extended clipboard: TigerVNC, and servers built on libvncserver such as KDE's Desktop Sharing and x11vnc. Others still get Latin-1.
- **Less lag on VNC servers that push changes** (TigerVNC, TurboVNC): they send each change as it happens, without waiting to be asked, which saves a round trip per picture over a VPN or mobile data.
- **VNC desktops that can change size follow the window,** as RDP ones do: a virtual desktop (TigerVNC's, for one) is sized to the window and resized with it. Real screens keep their own size. Edit Host, Display, Resolution also takes a fixed size, or Server's Own Size to never ask.
- **Pick a monitor on VNC too:** a VNC desktop made of several monitors (TigerVNC and other servers that report each screen) gets the same Monitor menu as RDP, to show one monitor or all of them.
- **Keys by position on VNC servers that take them** (QEMU and so libvirt and Proxmox consoles, TigerVNC): a virtual machine's own keyboard layout decides what a key types, as with a keyboard plugged into it, so keys no longer come out wrong when the layouts differ.
- **See-through pointers on VNC:** servers that send the pointer with real transparency (TigerVNC) get soft edges and shadows, not a cut-out.
- Session Info shows what a VNC server calls its desktop.
- VNC servers that offer only Hextile or Zlib (older and embedded ones: KVM switches, some Raspberry Pi setups) now get compressed pictures instead of uncompressed ones.
- **View Only** for VNC and RDP: watch a remote screen without sending your mouse, keyboard or clipboard. Switch it from the session's menu, or make it a host's default (Edit Host, Display). While it's on, an eye button in the toolbar takes control again.
- **Back and forward mouse buttons** work in RDP sessions, and in VNC sessions where the server takes them.
- **Picture-in-picture** for VNC and RDP sessions: on Android, leaving the app during a session shrinks it into a small floating window with a Disconnect button (Settings, Remote Desktop, Picture-in-Picture turns that off). On Windows and Linux the toolbar's Picture-in-Picture button shrinks Periscope to a small borderless window above the others: drag it anywhere, resize it from its corner, double-click it or hover for Back to Full Size. It's for watching; back at full size the session takes input again.
- **Use All Monitors** for RDP (Edit Host, Display): the session spreads across every monitor on your computer, one remote screen each, as Windows' own Remote Desktop client does. On Windows and KDE Plasma (and X11 desktops); F11 or ending the session gives the window back. Monitors at different scales keep to one window.
- **RDP desktop effects one by one:** Edit Host, This Host Only, Desktop Effects has switches for Wallpaper, Animations, Visual Styles and Font Smoothing, each starting where the host's Quality puts it, so Low Bandwidth with smooth fonts, or Best without the wallpaper, is a switch away. Windows honors them.
- **Recent Hosts** in the open sidebar and the phone's menu: one tap to connect to a machine you used lately, even from inside another session. Settings, Appearance, Navigation turns it off.
- **Find Hosts** offers Connect for a machine you've already saved, and shows what it's doing while it looks.
- **Files:** the folder path is a row of steps you can tap to go back up, and an empty folder says so.
- **Reconnect Now** on the note shown while a dropped session tries again.

### Changed

- VNC works with desktops up to 8K (7680×4320), so a 5K or 6K Mac, or two 4K monitors side by side, can connect. The limit was 4K.
- A VNC host without a username signs in with its password alone, and a Mac account named "vnc" can now sign in with its username.
- **Settings has nine sections in three groups.** Updates is now part of About, "Backup and Restore" is now "Backup and Import", and the Picture-in-Picture switch moved to Remote Desktop.
- **A dropped session keeps its desktop in sight,** dimmed, under a small note counting down to the next try, instead of the full connecting page.
- **An SSH connection that fails** shows the same page as a remote desktop: what went wrong, Details, Try Again, Wake and Connect where it may be asleep, and Edit Host.
- **On an unfolded foldable,** nothing sits on the crease: the host grid, Settings and other pages, dialogs, menus, the lock screen and Files all keep to one side or split at the fold. Settings pages such as SSH Keys open beside the Settings list.
- **On a phone,** the host filters fit on one row (Sort is inside View), the session toolbar fits (Picture-in-Picture is under More), and key bar keys are taller, with the row fading where there's more to scroll.
- **On a big screen,** search and filters share a row, and Edit Host lays out in two columns.
- **Hosts:** Wake is only offered for machines that aren't online, the View button names the layout that's on, and the Hosts header drops its menu for plain buttons.
- **Files:** dates read the way a file manager's do and follow the 24-hour setting, and a folder that can't be opened offers Try Again.
- **Easier-to-read** descriptions and hints, consistent wording, and Delete in red wherever it appears.

### Fixed

- RDP always told the server it was on a fast local network, even at Low Bandwidth. The network it reports now follows Quality, so Windows can make its own choices for a slower link.
- A VNC session kept a processor core busy the whole time it was open, draining a phone's battery. It now waits for the server and uses almost no processor time between pictures.
- VNC asked the server for a new picture every 16 ms whether or not the last one had arrived. It now asks once each picture has arrived, so a slow link doesn't pile up requests.
- A VNC session ended when the remote desktop changed resolution (or a monitor was plugged in or unplugged). It now resizes to match.
- Accented and other non-English characters copied on a VNC server pasted here garbled, and some copied here arrived garbled there.
- Print Screen, Pause, Scroll Lock, Num Lock, the Menu key, F13 to F24, the keypad with Num Lock off, and media and browser keys did nothing in a VNC session, including the key bar's PrtSc button.
- When a VNC session failed because of what the server sent, it ended without saying why.
- Keyboard shortcuts (Ctrl+K, Ctrl+N and the rest) did nothing until you clicked in the window.
- On a phone, the Sessions tab had no button for the menu.
- Wake-on-LAN's help showed a button label where its explanation belonged.

### Security

- VNC sessions are encrypted whenever the server offers it (VeNCrypt, or RealVNC's RSA-AES), instead of only through an SSH host. A server whose certificate or key isn't the one you trusted is stopped before any password is sent.
- Servers that offer only anonymous TLS (TigerVNC's default) are encrypted too, but can't prove who they are; Session Info says so.
- UltraVNC's Windows sign-in protects the password only weakly and leaves the session unencrypted, as UltraVNC's own viewer warns.

## [1.0.0-dev05] - 2026-09-27

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **SSH agent forwarding:** turn on **Forward SSH Agent** for an SSH host to let it sign in onward (git, the next server) with your Periscope keys, which never leave the device. A note says whenever a key is used, and it's off unless turned on.
- **System keys go to the remote desktop:** on Windows and Linux, Alt+Tab, the Windows key and similar keys reach the remote desktop in full screen instead of switching windows on your computer (Settings, Touch and Input, System Keys, also Always or Never). Ctrl+Alt+Home gives them back, and Ctrl+Alt+End sends Ctrl+Alt+Del.
- **Import from SSH configs:** bring in the hosts from `~/.ssh/config` (Settings, Backup and Restore, Import From SSH Config on a computer, or pick the file anywhere), with their users, ports, port forwards, agent forwarding and key files.
- **Two-step sign-in over SSH:** servers that ask for a verification code (an authenticator app, Duo) or their own questions at sign-in now get a prompt for them, with the saved password filled in where the server asks for it the same way.
- **SSH through a jump host:** an SSH host can now connect through another (Edit Host, Connect Through), as OpenSSH's ProxyJump does, for terminals and the file browser as well as desktops. Jump hosts can chain, and a single-hop ProxyJump in an imported SSH config comes across as Connect Through.
- **Copy files on the remote, paste them on Linux:** files and folders copied in Explorer paste in your file manager (Dolphin, Files), as text does. They come over only as the paste runs, so copying a big file to paste somewhere else on the remote transfers nothing.
- **Copy files on your computer, paste them on the remote:** on Linux and Windows, files and folders copied in your file manager (Dolphin, Files, Explorer) paste in a Windows remote desktop, as text does. Folders arrive whole.
- **Drag and drop files onto a remote desktop:** drop files from your file manager onto a folder window or the desktop in a Windows session, and they're pasted there. The session says when a server can't take files.
- **Several routers for Wake-on-LAN:** add a router for each place you have machines (Settings, Wake on LAN, Routers). Each machine wakes through the router on its own network, read from the router, and anything else through the first one.
- **Waking machines on a VLAN:** a router with a VLAN per network (guest, IoT, a lab) now sends the wake-up packet out the side the machine is on, so machines on every VLAN wake, not only the main network.
- **Support Development** in Settings, About, linking to the fund for a Mac, so Periscope can come to macOS and iOS.
- **Find in the terminal:** search an SSH terminal's output, scrollback included, from the search button or Ctrl+Shift+F. Enter goes to older matches and Shift+Enter to newer ones.

### Changed

- **View menu on the host list:** Grid, List, the new **Compact** (one line per host) or Automatic, and previews and groups on or off, right beside Sort. **Show Groups** off gives one flat list. On a computer, drag a host onto a group's heading to move it there. The Compact Layout setting is now called Tight Spacing, which is what it does.
- **Sidebar on computers and foldables:** always beside the app, slim with its icons or opened out (its top button, or Ctrl+B) with Periscope's name, each place's name, your open sessions under Sessions (one click to any of them, from anywhere) and your favorite hosts to connect to. It slides open and shut, and remembers which you chose. The host list is headed Hosts, as each page names itself. Settings, Appearance, Navigation has the sidebar (Slim or Open) and the phone's bottom bar.
- **The sidebar on phones too:** ☰ at the top of Hosts, Files and Settings (or a swipe in from the left edge) opens the same sidebar as a drawer, with your open sessions and favorites. The bottom bar is now optional (Settings, Appearance, Bottom Bar); on, it slides away as you scroll down a list and comes back as you scroll up.
- A VNC host's username field says Username (Mac Only), and its password field says which password the server wants; VNC servers other than a Mac's sign in with the password alone.
- **Waking shows whether it worked:** after a wake, the machine's card reads Waking… until it answers, then "is awake" with Connect, or after a minute and a half "hasn't answered yet" with Wake Again.
- **Wide windows everywhere:** Settings, Wake-on-LAN, SSH Keys, Trusted Servers, Port Forwards, Diagnostics, Updates, Files and Find Hosts lay their groups and cards out side by side in as many columns as fit (one on a phone, two or three on a monitor, more at 4K), instead of one column in the middle or rows stretched edge to edge. On a book-style foldable, Settings' list ends on the hinge. Touch and Input is now two groups, Touch and Keyboard.
- On a wide window, the host list uses the whole width in every view, rather than staying in a narrow strip in the middle: more columns of cards, list rows side by side, and a Compact line with room for what each host runs, its tags and when it was last used.
- **Periscope's own title bar on Windows and Linux:** a slim, see-through bar with Periscope's name in the middle and minimize, maximize and close at the right, in place of the system's (on Linux, a bar with only a close button). Drag it to move the window, and double-click to maximize.
- On Linux, Periscope's app ID is now app.periscope.remote, as on Android. Hosts, settings, saved passwords and keys come across on first launch, and nothing under the old ID is removed.
- On a computer, a remote desktop takes the keyboard as soon as it shows the desktop, instead of waiting for a click.

### Fixed

- Windows remote desktops that send RemoteFX Progressive (Windows 11 in a VM without a graphics card, for one) ended a few seconds after the first picture, and then reconnected over and over.
- On Linux, an AppImage showed a generic icon in the taskbar and window switcher. It now installs its launcher entry and icon, which also registers it for ssh://, vnc:// and rdp:// links.
- A session that kept failing soon after its first picture was retried forever. It now gets the usual few tries.
- Leaving a remote desktop with the keyboard (Alt+Tab to another window, switching tabs) left keys such as Alt held down on the remote. They're let go of now.
- A remote desktop's Num Lock or Caps Lock could flip on the first key typed after connecting.
- A password or passphrase prompt could briefly use its text field after closing, which showed an error in debug builds.
- A remote desktop that went to sleep or dropped off the network mid-session stayed open, frozen and looking connected, for up to a quarter of an hour, so connecting again brought back the frozen session instead of a new one. Sessions now notice within about half a minute and end, ready to reconnect or wake the machine.
- Checking whether a Linux remote desktop was online made KDE announce "session started" on it, because its server (krdp) starts screen sharing for any connection, even one that never signs in. Periscope now pings those machines first and only knocks on the port when the ping goes unanswered.
- Find Hosts started its network scan before it could read the saved hosts, which showed an error in debug builds.

### Security

- No security changes in this release.

## [1.0.0-dev04] - 2026-09-26

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **Hardware video decoding on Android:** H.264 from a remote desktop (KDE's krdp, most Windows PCs and GNOME) is decoded by the phone's video hardware, for less battery and heat in long sessions. Periscope checks the first frames against its own decoder and switches only when every picture matches and arrives on time; otherwise it keeps decoding on the processor. Settings, Remote Desktop, **Hardware Video Decoding**, and **Show Performance** says "hardware" while it's in use.

### Changed

- Connecting from a host card opens the session out of that card.
- Screen readers now read out host status dots and name each accent color, including which one is chosen.
- H.264 color conversion on computers uses the processor's vector instructions, for smoother H.264 at high resolutions.
- Remote desktops on Android spend less time per frame on memory, for smoother H.264 at high resolutions.

### Fixed

- Smoother remote desktops over Wi-Fi: Periscope answers the server's round-trip checks the moment they arrive, even while a frame is decoding. KDE's krdp sets its frame rate from those checks, and waiting behind a frame made the phone look slower than it is. Color conversion also uses every core.
- Android phones let their Wi-Fi doze between packets, adding up to half a second to round trips, which cost frame rate and made typing lag. Periscope now keeps Wi-Fi awake while a session is open and Periscope is on screen.
- A remote desktop could end with an "H.264 decode" error, for example on reconnecting to a KDE monitor quickly. A frame that can't be decoded now shows the last picture, and Periscope asks the server to start the picture over, so it recovers in moments.
- A connection that signs in but gets no picture no longer waits at the last step: Periscope asks the server to restart the picture, and if that doesn't help, connects again once by itself.
- Connected to a server that keeps its own screen size (KDE's krdp), Periscope asked it to resize many times a second for as long as the session lasted.

### Security

- No security changes in this release.

## [1.0.0-dev03] - 2026-09-24

**Heads-up:** Periscope's releases are still private, so the updater needs your GitHub token (Settings, Updates, GitHub Token) to see this one.

### Added

- **Stays connected in the background:** switching apps no longer drops your sessions. A quiet notification shows what's open, with **Disconnect All**.
- **App lock:** a PIN, plus fingerprint or face unlock. It locks after 1, 5 or 15 minutes away, or at once. Settings, Security.
- **Backup and restore:** hosts, passwords, SSH keys, snippets and settings in one encrypted file. Settings, Backup and Restore.
- **Quick Connect:** type an address in the host search bar to connect without adding the host first.
- **Import from other apps:** `.rdp` files, Remmina profiles and aRDP exports; opening a `.rdp` file on the phone offers it to Periscope.
- **Remote keyboard layouts:** 11 layouts, AltGr included, set from the phone's language or per host.
- **Wake-on-LAN finds MAC addresses itself**, from Windows PCs, from Linux machines that announce them, or over SSH from the machine itself or your router, whichever you have saved. A machine's other hosts (one per screen, say) get the address too. Set Up Wake-on-LAN opens a short panel.
- **Quick Settings tile and launcher shortcuts:** wake a machine from the tile; recent hosts on the app icon; any host on the home screen.
- **SSH snippets and a terminal key bar** with Esc, Tab, Ctrl, Alt and arrows.
- **RDP folder sharing** (Android and Linux), **microphone**, and **Remote Desktop Gateway**.
- **Favorites and sorting** for the host list.
- **Sleep, Restart and Shut Down:** **Power** in a host's menu, a session's menu or an SSH terminal puts the machine to sleep, restarts it or shuts it down over SSH, asking for the administrator password only when the machine needs it (never saved). Routers restart only.
- **A wide desktop fills an upright phone:** the new **Automatic** scaling fills the screen top to bottom instead of leaving most of it black, and fits again when you turn the phone. An overview in the corner shows where you are on a zoomed desktop; drag on it to move.
- **Magnifier:** pointing directly at a small desktop, holding or dragging a finger shows a close-up above it with a crosshair on the exact spot.
- **Performance overlay:** **Show Performance** in a desktop session's menu shows frames a second with a half-minute trace, bandwidth, the network's round trip, the codec and the desktop's size, for RDP and VNC.
- **Opens ssh://, vnc:// and rdp:// links:** a link to a saved machine connects to it; any other opens in Quick Connect. Microsoft's `rdp://full address=...` links work too. On Linux and Windows, Periscope now runs once: opening it again, or a link, brings the open window forward.
- **Home screen widget (Android):** your hosts with whether each is up; tap to connect, or the bolt to wake one without opening the app.
- **Groups:** the host list in sections (Home, Work, Lab) that fold away, set in Edit Host or with **Move to Group**. Remmina's groups come across on import.
- **Linux and Windows builds:** each release carries AppImages, a Windows installer and a Windows zip, and they update themselves.
- **Diagnostics:** Settings, About, Diagnostics records each step of every connection, wake and address lookup, to share, copy or save for a bug report. Off by default, and never holds passwords.
- **SFTP hosts:** a host type for files only. Tapping it opens its files rather than a terminal, for accounts with no shell or a machine you use as a file server.
- **Notes on hosts:** a description for each machine; the first line shows on its card, and search finds it.
- **Connected hosts:** a card shows when a session to it is open, and its menu offers **Go to Session** and **Disconnect**.
- **One-time Wake-on-LAN setup:** Settings > Wake on LAN > Router adds your router over SSH, and then every machine on its network wakes through it (and gets its address found) with no per-host setup. **Add Your Router** also appears in a host's Wake-on-LAN panel.
- **A Files tab** lists every machine you can browse (once each, with its logo) and the file browsers already open.
- **Files for every host:** Browse Files now works from RDP and VNC hosts and from a session's menu, over SSH to the same machine. On wide screens (unfolded foldables, tablets, computers) this device's files sit beside the host's: tap or drag to copy either way. From a terminal, Files opens in the folder you're in.
- **Routers and NAS boxes show their maker:** over SSH, a router or NAS gets its maker's logo and its model and firmware (ASUS, Ubiquiti, MikroTik, pfSense, OPNsense, Synology, QNAP, Firewalla, DD-WRT, and OpenWrt on TP-Link, NETGEAR, Linksys, GL.iNet and more).
- **RDP hosts get a logo without SSH:** an RDP connection now reads the operating system the server declares, so Windows and Linux (KDE) hosts show their logo on the host list even with no SSH login saved. Windows hosts using NLA also show their edition (10 or 11) and build.
- **Knows what each machine runs:** host cards show the operating system's logo (Arch, Ubuntu, Fedora, Windows, macOS and many more), and Edit Host shows its name, version, kernel and architecture. Found over SSH where there's a saved login, otherwise from what the server says about itself.
- **Faster VNC:** servers using Tight (TigerVNC, TightVNC, libvncserver and others) now send JPEG for photos and video, following the quality setting (Best stays lossless).
- **Macs sign in with their own account over VNC:** enter the Mac's username and password; the separate VNC password option is no longer needed.
- **Copy and paste files over RDP:** files copied on a Windows PC can be saved to the phone (Downloads) or computer, and **Send Files** puts files from here on the remote's clipboard to paste. KDE's krdp shares text only.

### Changed

- Unfolded foldables and tablets get a side rail, more host columns and two-pane Settings.
- The desktop resizes when a foldable folds or unfolds.
- A hardware keyboard hides the on-screen key bars.
- The notification permission is asked once a session is running.
- SSH tries the host's chosen key and then your other saved keys before asking for a password, as `ssh` does, so a server that only accepts keys lets you in even when the key isn't chosen (or the wrong one is).
- The host list's tag filters are one **Tags** menu, and on phones the header keeps Wake and Add, with the rest in its menu (pull down to recheck).
- Screenshots (a desktop session's menu) flash as they're taken, and a phone offers to share them.
- Connecting shows the machine's own logo, over a soft blur of its desktop as last seen, and fades into the live desktop.
- Settings has a **Wake on LAN** section (router, waking, tile and widget); Protocol Engine and Show Input Log moved to Diagnostics; **Show Performance** can be left on from Remote Desktop settings.
- A host's **...** or long-press opens a sheet on phones with Connect, Wake, Files and Power up top, and grouped menus on wide screens; long-press no longer opens Edit. A session's menu is grouped too.
- **Settings search:** find any setting by name or what it does; it opens with the setting lit up.
- On phones the host filters fold into **Type** and **Tags** menus beside an icon-only sort, and an SSH terminal's Snippets, Files and Power sit under **...**.
- Every icon means one thing: snippets, groups, port forwards, Wake Through, Power, Reconnect and others no longer share an icon with something else.
- SSH host cards show the terminal as you left it, like desktop hosts show their last screen (Settings, Appearance, Screen Previews turns both off).
- The operating system's logo sits in the bottom-right corner of a host's preview, and its name is on the card.
- After fixing a host's address (or port, username or key), connecting uses the new one; a tab left open from the failed try no longer takes you back to the old address.
- A session ended on the remote machine (someone disconnecting it there, including stopping the screen share on a KDE desktop) stays ended; only a dropped connection reconnects on its own.
- With fingerprint or face unlock on, the lock screen waits on it; the PIN pad appears if you cancel it or tap **Use PIN**.
- Updates are checked against the checksum GitHub keeps for each release file before they install.
- The Licenses page (Settings, About) lists every open-source component, the Rust ones included.
- Android's own cloud backup no longer copies Periscope's data; **Backup and Restore** (always encrypted) is the way to move to a new phone.

### Fixed

- Connection failures are explained in plain words, for RDP, VNC and SSH.
- A failed SSH connection squeezed the title bar.
- A mouse right-click could act as Back and leave the session.
- Some keyboards' keys went as characters, which KDE mishandles.
- The first trackpad tap clicked the top-left corner.
- An RDP connection could hang before the desktop appeared until you backed out and tried again (seen with KDE's krdp).
- The MAC Address field's example looked like a real address.

### Not tested yet

Folder sharing, the microphone, gateways and copying files over RDP haven't been tried against a real Windows machine or gateway, nor the Mac sign-in against a real Mac.

## [1.0.0-dev02] - 2026-09-24

**Heads-up before installing:** Periscope's releases are private for now, so the new updater needs a GitHub token to see them: Settings, Updates, GitHub Token (a fine-grained token with read access to this repository's contents).

### Added

- **Updates:** Periscope checks for new releases and installs them in place, with a Stable or Dev channel, automatic checks at every launch, daily or weekly, and a banner when an update is ready.
- **Wake-on-LAN screen:** the bolt button on the Hosts screen lists every host that can be woken, with a Wake button each, and the ones still missing a MAC address, with how to find it.
- **Wake Through:** a host can be woken by an SSH host on its own network, such as the router, which works from anywhere; set it in Edit Host under Network.
- **MAC addresses fill themselves in** where possible: from the desktop's network table once a host answers, and from an SSH host when you connect.
- **Type as Key Presses** in Touch and Input, on by default.

### Fixed

- Typing on the on-screen keyboard repeated letters over and over on KDE hosts, or dropped some.
- Rotating the phone reconnected every open session.
- Going from Settings back to Hosts or Sessions left Settings on screen.
- Pinch to zoom was usually taken as a scroll.
- Sessions in landscape now use the whole screen, as they do upright.

## [1.0.0-dev01] - 2026-09-23

First test build.
