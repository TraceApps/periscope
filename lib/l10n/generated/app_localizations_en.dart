// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String hostsWakeAndConnectBody(String host) {
    return '$host isn\'t answering. Wake it and connect when it\'s up?';
  }

  @override
  String hostsWakeBody(String host) {
    return 'Wake $host?';
  }

  @override
  String hostsWakeSent(String host) {
    return 'Wake sent to $host.';
  }

  @override
  String hostsDeleteTitle(String host) {
    return 'Delete $host?';
  }

  @override
  String get hostsDeleteBody =>
      'Its saved password, preview and port forwards go with it. This can\'t be undone.';

  @override
  String get hostsDeleteBodyApp =>
      'Its saved password, preview and port forwards go with it, and it\'s deleted from the web console too. This can\'t be undone.';

  @override
  String hostsTagFilter(String tag) {
    return '#$tag';
  }

  @override
  String hostsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count computers',
      one: '1 computer',
    );
    return '$_temp0';
  }

  @override
  String get hostsChecking => 'checking';

  @override
  String hostsOnlineCount(int count) {
    return '$count online';
  }

  @override
  String hostsAsleepCount(int count) {
    return '$count asleep';
  }

  @override
  String hostsInUseCount(Object count) {
    return '$count in use';
  }

  @override
  String get hostsEmptyBody =>
      'Add the computers you connect to, and see at a glance which are on.';

  @override
  String get welcomeTitle => 'Welcome to Periscope';

  @override
  String get welcomeBody =>
      'Reach your computers from anywhere: through your own Periscope Server, or straight from this device.';

  @override
  String get welcomeSignIn => 'Sign In to Your Server';

  @override
  String get welcomeSignInBody =>
      'Its address, or the setup link from its log for a new one.';

  @override
  String get welcomeWithout => 'Use Without a Server';

  @override
  String get welcomeWithoutBody =>
      'Add RDP, VNC and SSH machines on this device, or find them on this network.';

  @override
  String get firstTitle => 'Add This Computer';

  @override
  String get firstBody =>
      'Install Periscope on the computer this is open on: it joins this server, and you can reach it from anywhere.';

  @override
  String get firstWaiting => 'Waiting for this computer to check in…';

  @override
  String firstJoined(String name) {
    return '$name Is In';
  }

  @override
  String get firstJoinedBody =>
      'Its agent starts on its own from now on, so it\'s there whenever the computer is on.';

  @override
  String get firstAnother => 'Another Computer';

  @override
  String get firstMany => 'Many Computers';

  @override
  String get firstHost => 'A Machine Without the Agent';

  @override
  String hostCardVia(String endpoint, String jump) {
    return '$endpoint  via $jump';
  }

  @override
  String hostCardForwards(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count forwards',
      one: '1 forward',
    );
    return '$_temp0';
  }

  @override
  String sessionsDisconnectTitle(String host) {
    return 'Disconnect from $host?';
  }

  @override
  String get navHosts => 'Computers';

  @override
  String get navFiles => 'Files';

  @override
  String get navSessions => 'Sessions';

  @override
  String get navSettings => 'Settings';

  @override
  String get navServer => 'Server';

  @override
  String get navYou => 'You';

  @override
  String get navAdmin => 'Admin';

  @override
  String get navSignIn => 'Sign In to a Server';

  @override
  String get hostsWakeAndConnectTitle => 'Wake and Connect?';

  @override
  String get hostsWakeTitle => 'Wake Host?';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonBack => 'Back';

  @override
  String get settingsThisComputer => 'This Computer';

  @override
  String get settingsThisComputerSummary =>
      'Let your other devices connect here';

  @override
  String get settingsKeywordsThisComputer =>
      'remote access agent host share screen allow connect to this computer unattended pair devices password one-time code';

  @override
  String get remoteAccessAllow => 'Allow Remote Access';

  @override
  String get remoteAccessAllowBody =>
      'Your other devices can connect to this computer with Periscope. It runs in the background and starts when you sign in.';

  @override
  String get remoteAccessRunning => 'Running';

  @override
  String get remoteAccessRunningBody =>
      'Paired devices can connect. New ones need someone here to allow them.';

  @override
  String get remoteAccessStopped => 'Not Running';

  @override
  String get remoteAccessStoppedBody =>
      'It was quit from its tray icon, and starts again when you next sign in.';

  @override
  String get remoteAccessManage => 'Devices and Passwords';

  @override
  String get remoteAccessManageBody =>
      'Paired devices, a password, one-time codes, and asking every time.';

  @override
  String get remoteAccessMissing =>
      'This build of Periscope doesn\'t include the agent.';

  @override
  String remoteAccessFailed(String error) {
    return 'Couldn\'t switch it: $error';
  }

  @override
  String get hostsWakeAndConnect => 'Wake and Connect';

  @override
  String get commonWake => 'Wake';

  @override
  String get hostsNeedsUsername => 'Set a username on this host first';

  @override
  String get commonDelete => 'Delete';

  @override
  String get hostsSearchHint => 'Search or type an address';

  @override
  String get commonClear => 'Clear';

  @override
  String get statusOnline => 'Online';

  @override
  String get hostsTagline => 'Remote desktops, terminals and files';

  @override
  String get hostsRecheckAll => 'Recheck All Hosts';

  @override
  String get hostsAdd => 'Add Host';

  @override
  String get hostsClearFilters => 'Clear Filters';

  @override
  String get hostsEmptyTitle => 'Nothing Here Yet';

  @override
  String get hostsPointWakeTitle => 'Wake';

  @override
  String get statusAsleep => 'Asleep';

  @override
  String get statusOffline => 'Offline';

  @override
  String get statusChecking => 'Checking';

  @override
  String get statusUnknown => 'Unknown';

  @override
  String get hostCardOpenTerminal => 'Open Terminal';

  @override
  String get hostCardOpenPage => 'Open Its Page';

  @override
  String get commonConnect => 'Connect';

  @override
  String get hostCardBrowseFiles => 'Browse Files';

  @override
  String get hostCardPortForwards => 'Port Forwards';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonDuplicate => 'Duplicate';

  @override
  String get commonMore => 'More';

  @override
  String get commonClose => 'Close';

  @override
  String get commonLoading => 'Loading…';

  @override
  String get sessionsGoToHosts => 'Go to Computers';

  @override
  String get sessionsYours => 'Yours';

  @override
  String get sessionsEveryone => 'Everyone';

  @override
  String get sessionsOnYourComputers => 'On Your Computers';

  @override
  String get sessionsNothingOpen => 'Nothing Open';

  @override
  String get sessionsNothingOpenBody =>
      'A computer you connect to from here shows here while it\'s open.';

  @override
  String get sessionsNobodyElse => 'Nobody else is connected right now.';

  @override
  String get sessionsDisconnectBody =>
      'The session ends and anything unsaved on the other end stays there.';

  @override
  String get sessionsStay => 'Stay';

  @override
  String get commonDisconnect => 'Disconnect';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsAppearanceFollows =>
      'Theme, accent and motion follow your account (the web console\'s too); text size and spacing are for this device.';

  @override
  String get settingsConnections => 'Connections';

  @override
  String get settingsRemoteDesktop => 'Remote Desktop';

  @override
  String get settingsTouchInput => 'Touch and Input';

  @override
  String get settingsTerminal => 'Terminal';

  @override
  String get settingsSecurity => 'Security';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsAppearanceSummary => 'Theme, accent, text size and layout';

  @override
  String get settingsConnectionsSummary =>
      'Checking hosts and keeping sessions going';

  @override
  String get settingsRemoteDesktopSummary =>
      'Scaling, quality, sound and clipboard';

  @override
  String get settingsTouchInputSummary => 'Trackpad, pointer speed and keys';

  @override
  String get settingsTerminalSummary => 'Snippets, colors and font size';

  @override
  String get settingsSecuritySummary =>
      'App lock, SSH keys and trusted servers';

  @override
  String get settingsAboutSummary => 'Version, updates and diagnostics';

  @override
  String get settingsHelp => 'Help and Support';

  @override
  String settingsVersion(String version) {
    return 'Version $version';
  }

  @override
  String get settingsEngineFailed =>
      'Periscope\'s connection engine didn\'t load, so remote desktops and terminals can\'t open. Copy the details into a report.';

  @override
  String get settingsEngineCopy => 'Copy Details';

  @override
  String trustedForgetTitle(String endpoint) {
    return 'Forget $endpoint?';
  }

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsPureBlack => 'Pure Black';

  @override
  String get settingsPureBlackBody =>
      'True black backgrounds in the dark theme. Easier on OLED screens and in the dark.';

  @override
  String get settingsAccent => 'Accent';

  @override
  String get settingsAccentFooter =>
      'Used for buttons, links and what\'s selected. Online, asleep and offline keep their own colors.';

  @override
  String get settingsLayoutText => 'Layout and Text';

  @override
  String get settingsTextSize => 'Text Size';

  @override
  String get settingsCompact => 'Tight Spacing';

  @override
  String get settingsCompactBody => 'Tighter spacing, more on screen at once.';

  @override
  String get settingsHostLayout => 'Host Layout';

  @override
  String get commonAutomatic => 'Automatic';

  @override
  String get settingsGrid => 'Grid';

  @override
  String get settingsList => 'List';

  @override
  String get settingsPreviews => 'Screen Previews';

  @override
  String get settingsPreviewsBody =>
      'Host cards show each desktop or terminal as it was when you last left it.';

  @override
  String get settingsReduceMotion => 'Reduce Motion';

  @override
  String get settingsReduceMotionBody =>
      'Fewer animations, whatever the system setting.';

  @override
  String get settingsProbe => 'Check Hosts Automatically';

  @override
  String get settingsProbeBody =>
      'A brief check of each host to see if it\'s up: when the app opens, each minute while the list is showing, and when you come back to it. Turn off on metered connections.';

  @override
  String get settingsWakeRouter => 'Router';

  @override
  String get settingsWakeRouterBody =>
      'Wake machines from anywhere and find their addresses, through your router over SSH.';

  @override
  String get settingsWakeRouterClear => 'Remove as Router';

  @override
  String get settingsWakeOnConnect => 'Wake Before Connecting';

  @override
  String get settingsWakeOnConnectBody =>
      'Connecting to a sleeping host with a MAC address wakes it and waits until it answers.';

  @override
  String get settingsConfirmWake => 'Confirm Before Waking';

  @override
  String get settingsConfirmWakeBody =>
      'Asks before waking a machine, so it never wakes by accident.';

  @override
  String get settingsAutoReconnect => 'Reconnect Automatically';

  @override
  String get settingsAutoReconnectBody =>
      'A dropped session tries again a few times before giving up.';

  @override
  String get settingsStayConnected => 'Stay Connected in the Background';

  @override
  String get settingsStayConnectedBody =>
      'Sessions keep running in the background, with a notification. Off, Android may close them.';

  @override
  String get keepAliveChannel => 'Open Sessions';

  @override
  String keepAliveOne(String name) {
    return 'Connected to $name';
  }

  @override
  String keepAliveMany(int count) {
    return '$count connections open';
  }

  @override
  String get keepAliveBody =>
      'Stays open while Periscope is in the background.';

  @override
  String get keepAliveDisconnectAll => 'Disconnect All';

  @override
  String get settingsConfirmDisconnect => 'Confirm Before Disconnecting';

  @override
  String get settingsConfirmDisconnectBody =>
      'Asks before closing a live session.';

  @override
  String get settingsDisplay => 'Display';

  @override
  String get settingsDisplayFooter =>
      'Defaults for every host. A host can set its own resolution in its settings.';

  @override
  String get settingsScaling => 'Scaling';

  @override
  String get settingsScalingFitBody =>
      'The whole desktop, with bars where the shapes differ.';

  @override
  String get settingsScalingFillBody =>
      'The window filled edge to edge; move to the edges to see the rest.';

  @override
  String get settingsScalingActualBody =>
      'One remote pixel per screen pixel, sharpest for text.';

  @override
  String get settingsScalingFit => 'Fit';

  @override
  String get settingsScalingFill => 'Fill';

  @override
  String get settingsScalingActual => 'Actual Size';

  @override
  String get settingsQuality => 'Quality';

  @override
  String get settingsQualityAutoBody => 'Chosen from the connection.';

  @override
  String get settingsQualityBestBody =>
      'Full color and effects, for a fast network.';

  @override
  String get settingsQualityBalancedBody =>
      'Wallpaper and animations off, for everyday use.';

  @override
  String get settingsQualityBandwidthBody =>
      'Everything cosmetic off, for mobile data and slow links.';

  @override
  String get settingsQualityBest => 'Best';

  @override
  String get settingsQualityBalanced => 'Balanced';

  @override
  String get settingsQualityBandwidth => 'Low Bandwidth';

  @override
  String get settingsSoundClipboard => 'Sound, Clipboard and Files';

  @override
  String get settingsPlayAudio => 'Play Sound';

  @override
  String get settingsPlayAudioBody =>
      'Sound from RDP and agent hosts plays on this device. Takes effect on the next connection.';

  @override
  String get settingsShareClipboard => 'Share Clipboard';

  @override
  String get settingsShareClipboardBody =>
      'Text copied on either side can be pasted on the other.';

  @override
  String get settingsScreen => 'Screen';

  @override
  String get settingsImmersive => 'Full Screen on Phones';

  @override
  String get settingsImmersiveBody =>
      'Hides the status and navigation bars during a session.';

  @override
  String get settingsKeepScreenOn => 'Keep Screen On';

  @override
  String get settingsKeepScreenOnBody =>
      'The screen doesn\'t sleep while a session is open.';

  @override
  String get settingsTouch => 'Touch';

  @override
  String get settingsTouchMode => 'Touch Mode';

  @override
  String get settingsTouchTrackpadBody =>
      'Drag to move a cursor, tap to click where it is. Precise on a small screen.';

  @override
  String get settingsTouchDirectBody => 'Tap exactly where you want to click.';

  @override
  String get settingsTouchTrackpad => 'Trackpad';

  @override
  String get settingsTouchDirect => 'Direct';

  @override
  String get settingsPointerSpeed => 'Pointer Speed';

  @override
  String get settingsPointerSpeedBody =>
      'How far the trackpad cursor moves for a swipe.';

  @override
  String get settingsNaturalScroll => 'Natural Scrolling';

  @override
  String get settingsNaturalScrollBody =>
      'Content follows your fingers, as on a phone. Off: it moves the other way, as with a wheel.';

  @override
  String get settingsShowKeyBar => 'Special Keys';

  @override
  String get settingsShowKeyBarBody =>
      'The bar with Esc, Tab, Ctrl, arrows and function keys opens with each session.';

  @override
  String get settingsColors => 'Colors';

  @override
  String get settingsText => 'Text';

  @override
  String get settingsTerminalFooter =>
      'Pinch in a terminal to change it there too.';

  @override
  String get settingsFontSize => 'Font Size';

  @override
  String get settingsSshKeys => 'SSH Keys';

  @override
  String get settingsSshKeysBody => 'Sign in without passwords.';

  @override
  String get settingsTrustedServers => 'Trusted Servers';

  @override
  String get settingsTrustedServersBody =>
      'SSH host keys and RDP certificates you have accepted.';

  @override
  String get settingsSecretsTitle => 'Where Secrets Live';

  @override
  String get settingsKeychain => 'System Keychain';

  @override
  String get settingsKeychainBody =>
      'Passwords, private keys and API tokens are kept by the operating system, never in Periscope\'s own files.';

  @override
  String get settingsAboutTagline =>
      'Remote desktops, terminals and files, in one place.';

  @override
  String get settingsFromTraceApps => 'from TraceApps';

  @override
  String get settingsLicenses => 'Open Source Licenses';

  @override
  String get settingsEngine => 'Protocol Engine';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String settingsThemeChoice(String name) {
    return '$name theme';
  }

  @override
  String get settingsAccentDefault => 'Brass';

  @override
  String get settingsAccentCustom => 'Custom Color';

  @override
  String get settingsAccentCustomTitle => 'Custom Accent';

  @override
  String get settingsHue => 'Hue';

  @override
  String get settingsSaturation => 'Saturation';

  @override
  String get settingsBrightness => 'Brightness';

  @override
  String get settingsUseColor => 'Use Color';

  @override
  String get settingsRustCore => 'Rust Core';

  @override
  String get settingsEngineOk => 'Loaded and responding';

  @override
  String get settingsProtocols => 'Protocols';

  @override
  String get settingsPipelineTest => 'Frame Pipeline Test';

  @override
  String get settingsPipelineTestBody =>
      'Measures how fast frames reach the screen on this device.';

  @override
  String get trustedForgetBody =>
      'The next connection will ask you to check and trust it again.';

  @override
  String get trustedForget => 'Forget';

  @override
  String get trustedNone => 'None yet';

  @override
  String get trustedNoneBody => 'They appear here after you trust one.';

  @override
  String get trustedSshKeys => 'SSH Host Keys';

  @override
  String get trustedRdpCerts => 'RDP Certificates';

  @override
  String get timeJustNow => 'Just now';

  @override
  String timeMinutesAgo(int count) {
    return '$count min ago';
  }

  @override
  String timeHoursAgo(int count) {
    return '$count h ago';
  }

  @override
  String get timeYesterday => 'Yesterday';

  @override
  String get timeToday => 'Today';

  @override
  String timeUntil(String time) {
    return 'until $time';
  }

  @override
  String timeUntilTomorrow(String time) {
    return 'until tomorrow at $time';
  }

  @override
  String timeUntilDay(String day, String time) {
    return 'until $day at $time';
  }

  @override
  String timeSpan(String from, String to) {
    return '$from to $to';
  }

  @override
  String timeDaysAgo(int count) {
    return '$count days ago';
  }

  @override
  String get sessionStageTunnel => 'Opening a tunnel';

  @override
  String get sessionStageConnecting => 'Connecting';

  @override
  String get sessionStageVerifying =>
      'Waiting for you to check the certificate';

  @override
  String get sessionStageSigningIn => 'Signing in';

  @override
  String get sessionStageFirstPicture => 'Waiting for the first picture';

  @override
  String get sessionStageReconnecting => 'Reconnecting';

  @override
  String get sessionStageEnded => 'Disconnected';

  @override
  String get sessionEditHost => 'Edit Host';

  @override
  String get sessionReconnect => 'Reconnect';

  @override
  String get sessionReconnectNow => 'Reconnect Now';

  @override
  String get sessionBackToComputers => 'Back to Computers';

  @override
  String get sessionChangeSignIn => 'Change Sign-In';

  @override
  String get sessionClosedByServer => 'The connection was closed.';

  @override
  String sessionEndedRemotely(String host) {
    return 'The session was ended on $host.';
  }

  @override
  String get sessionCertRejected =>
      'Certificate not trusted. Nothing was sent to the server.';

  @override
  String rdpErrNlaRequired(String host) {
    return '$host requires NLA (Network Level Authentication). Set Authentication to Automatic or NLA in its settings.';
  }

  @override
  String rdpErrTlsRequired(String host) {
    return '$host requires TLS. Set Authentication to Automatic or TLS Only in its settings.';
  }

  @override
  String rdpErrOldSecurityOnly(String host) {
    return '$host only offers the older Remote Desktop security, which Periscope doesn\'t use. On that computer, set Remote Desktop\'s security layer to Negotiate or TLS.';
  }

  @override
  String rdpErrEntraRequired(String host) {
    return '$host only takes Microsoft Entra ID sign-ins, which Periscope doesn\'t support. Allow NLA sign-ins on that computer.';
  }

  @override
  String rdpErrClientCertificate(String host) {
    return '$host asks for a client certificate, which Periscope doesn\'t support.';
  }

  @override
  String rdpErrNoServerCertificate(String host) {
    return '$host has no certificate for a secure connection. Set Authentication to NLA in its settings, or give Remote Desktop a certificate on that computer.';
  }

  @override
  String rdpErrWrongPassword(String host) {
    return '$host turned down the username or password. Check both and try again; a domain account may need its domain, as name@domain.';
  }

  @override
  String rdpErrPasswordExpired(String host) {
    return 'The password for this account on $host has expired or has to be changed. Change it on that computer or with your organization, then connect again.';
  }

  @override
  String rdpErrAccountLocked(String host) {
    return 'This account is locked on $host after too many wrong passwords. Wait, or ask its administrator, then try again.';
  }

  @override
  String rdpErrAccountDisabled(String host) {
    return 'This account is turned off on $host. Ask its administrator.';
  }

  @override
  String rdpErrNotAllowed(String host) {
    return 'This account may not sign in to $host over Remote Desktop. Add it to Remote Desktop Users there, or use another account.';
  }

  @override
  String rdpErrLicensing(String host) {
    return '$host has no Remote Desktop license for this connection. Its administrator needs to check Remote Desktop licensing.';
  }

  @override
  String rdpErrTls(String host) {
    return 'The secure connection to $host couldn\'t be set up. Details has what went wrong.';
  }

  @override
  String rdpErrGateway(String host) {
    return 'The Remote Desktop Gateway refused the connection to $host. Check the gateway\'s address, and that it can reach $host.';
  }

  @override
  String rdpErrGatewaySignIn(String host) {
    return 'The Remote Desktop Gateway turned down the sign-in for $host. Check the gateway\'s username and password.';
  }

  @override
  String rdpErrGatewayDenied(String host) {
    return 'The Remote Desktop Gateway doesn\'t let this account reach $host (its access policy). Ask the gateway\'s administrator, or use another account.';
  }

  @override
  String rdpErrGatewayUnreachable(String host) {
    return 'Couldn\'t reach the Remote Desktop Gateway for $host. Check the gateway\'s address, and that this network can reach it.';
  }

  @override
  String rdpEndOtherConnection(String host) {
    return 'Someone else connected to $host, which ended this session.';
  }

  @override
  String rdpEndIdle(String host) {
    return '$host ended the session after it was idle too long.';
  }

  @override
  String rdpEndTimeLimit(String host) {
    return '$host ended the session when its time limit for sessions ran out.';
  }

  @override
  String rdpEndSignedOut(String host) {
    return 'The session on $host was signed out.';
  }

  @override
  String rdpEndByAdmin(String host) {
    return 'An administrator on $host ended this session.';
  }

  @override
  String rdpEndShutdown(String host) {
    return '$host is shutting down or restarting.';
  }

  @override
  String get sessionTouchTrackpad => 'Touch Mode: Trackpad';

  @override
  String get sessionTouchDirect => 'Touch Mode: Direct';

  @override
  String get sessionMonitors => 'Monitors';

  @override
  String get sessionAllMonitors => 'All Monitors';

  @override
  String get sessionVirtualDisplay => 'Virtual Display';

  @override
  String get sessionVirtualDisplayMaking => 'Making a virtual display…';

  @override
  String get sessionVirtualDisplayAdded =>
      'Virtual display added, sized to this screen. It goes when you disconnect.';

  @override
  String get sessionVirtualDisplayFailed =>
      'The computer couldn\'t make a virtual display.';

  @override
  String get sessionFollowCursor => 'Follow Remote Cursor';

  @override
  String get sessionFollowFocus => 'Follow Remote Window Focus';

  @override
  String get sessionFollowOneMonitor => 'Works when one monitor is shown.';

  @override
  String get sessionFollowCursorCant =>
      'This computer doesn\'t say where its pointer is.';

  @override
  String get sessionFollowFocusCant =>
      'This computer doesn\'t say which window is in use.';

  @override
  String sessionFollowUpdate(String host) {
    return 'Update the agent on $host to follow its monitors.';
  }

  @override
  String get sessionActualSize => 'Actual Size';

  @override
  String get sessionFitToWindow => 'Fit to Window';

  @override
  String get keyBarShowKeyboard => 'Show Keyboard';

  @override
  String get keyBarHideKeyboard => 'Hide Keyboard';

  @override
  String get sessionShowKeys => 'Show Special Keys';

  @override
  String get sessionHideKeys => 'Hide Special Keys';

  @override
  String get sessionCtrlAltDel => 'Send Ctrl+Alt+Del';

  @override
  String get sessionPhoneBack => 'Back';

  @override
  String get sessionPhoneHome => 'Home';

  @override
  String get sessionPhoneRecents => 'Recent Apps';

  @override
  String get sessionPhoneNotifications => 'Notifications';

  @override
  String get sessionPhoneQuickSettings => 'Quick Settings';

  @override
  String get sessionControlLimited =>
      'You can look at this computer, not control it.';

  @override
  String get sessionPhoneLimited =>
      'You can see this phone, not control it. Click or tap to point at something on it.';

  @override
  String get sessionPhoneLimitedNoPoint =>
      'You can see this phone, not control it.';

  @override
  String get sessionScreenLimited =>
      'You can see their screen, not control it. Click or tap to point at something on it.';

  @override
  String get sessionHandoff =>
      'They started Periscope Help, so you can control their computer.';

  @override
  String get sessionTypeClipboard => 'Type Clipboard Text';

  @override
  String get sessionSaveScreenshot => 'Save Screenshot';

  @override
  String get sessionShowToolbar => 'Show Toolbar';

  @override
  String get sessionInfoTitle => 'Session Info';

  @override
  String get sessionInfoProtocol => 'Protocol';

  @override
  String get sessionInfoAddress => 'Address';

  @override
  String get sessionInfoThrough => 'Through';

  @override
  String get sessionInfoConnection => 'Connection';

  @override
  String get sessionInfoRoundTrip => 'Round Trip';

  @override
  String get sessionPathLan => 'Direct (local network)';

  @override
  String get sessionPathInternet => 'Direct (internet)';

  @override
  String get sessionPathRelay => 'Through the server\'s relay';

  @override
  String get sessionPathRelayWeb => 'Through the server\'s relay, over HTTPS';

  @override
  String get sessionConnectionGood => 'Connection: Good';

  @override
  String get sessionConnectionFair => 'Connection: Fair';

  @override
  String get sessionConnectionPoor => 'Connection: Poor';

  @override
  String sessionSlowNetwork(int fps) {
    return 'Slow network: $fps fps';
  }

  @override
  String sessionSlowNetworkSmaller(int fps) {
    return 'Slow network: $fps fps, lower resolution';
  }

  @override
  String get sessionFullQuality => 'Full quality again';

  @override
  String get sessionInfoResolution => 'Resolution';

  @override
  String get sessionInfoZoom => 'Zoom';

  @override
  String get sessionInfoSecurity => 'Security';

  @override
  String get sessionInfoRdpTls =>
      'TLS, certificate checked against the one you trusted';

  @override
  String get sessionInfoVncPlain =>
      'Not encrypted. VNC sends the picture and your keystrokes in the clear; on an untrusted network, connect through an SSH host.';

  @override
  String get sessionInfoAgentSecurity =>
      'Encrypted from end to end. This computer\'s identity is checked against the one you first connected to.';

  @override
  String get sessionInfoSystem => 'System';

  @override
  String get sessionInfoGraphics => 'Graphics';

  @override
  String get sessionInfoVideo => 'Video';

  @override
  String get sessionInfoVncTunnelled => 'Encrypted by the SSH tunnel';

  @override
  String get sessionTunnelHostGone =>
      'The SSH host this connects through has been deleted.';

  @override
  String get sessionNoClipboardText => 'The clipboard has no text to type.';

  @override
  String sessionEndedTitle(String host) {
    return 'Disconnected from $host';
  }

  @override
  String sessionReconnectingIn(int seconds, int attempt, int max) {
    return 'Connection lost. Reconnecting in $seconds s ($attempt of $max)';
  }

  @override
  String sessionReconnectingNow(int attempt, int max) {
    return 'Connection lost. Reconnecting ($attempt of $max)';
  }

  @override
  String sessionScreenshotSaved(String where) {
    return 'Screenshot saved to $where';
  }

  @override
  String sessionScreenshotFailed(String error) {
    return 'Couldn\'t save the screenshot: $error';
  }

  @override
  String sessionMonitor(int number, String size) {
    return 'Monitor $number, $size';
  }

  @override
  String sessionTunnelOpening(String host) {
    return 'Opening a tunnel through $host';
  }

  @override
  String sessionTunnelFailedHost(String host) {
    return 'Couldn\'t open the tunnel through $host.';
  }

  @override
  String sessionTunnelFailed(String error) {
    return 'Couldn\'t open the tunnel: $error';
  }

  @override
  String certFirstBody(String endpoint) {
    return 'This is the first connection to $endpoint. Remote desktop servers usually sign their own certificates, so check this fingerprint against the one on the host before trusting it. Nothing has been sent to the server yet.';
  }

  @override
  String certChangedBody(String endpoint) {
    return 'The certificate for $endpoint isn\'t the one trusted before. Servers sometimes renew their certificates, and someone intercepting the connection would also present a different one. Only trust it if you know why it changed.';
  }

  @override
  String keyCapFunction(int number) {
    return 'F$number';
  }

  @override
  String get certPreviousFingerprint => 'Previously';

  @override
  String get certFingerprint => 'SHA-256 Fingerprint';

  @override
  String get certNewFingerprint => 'Now';

  @override
  String get certSubject => 'Subject';

  @override
  String get certIssuer => 'Issuer';

  @override
  String get certExpires => 'Expires';

  @override
  String get certVerifyTitle => 'Trust This Host?';

  @override
  String get certChangedTitle => 'Certificate Changed';

  @override
  String get certTrustAndConnect => 'Trust and Connect';

  @override
  String get certTrustNew => 'Trust New Certificate';

  @override
  String get keyCapEsc => 'Esc';

  @override
  String get keyCapTab => 'Tab';

  @override
  String get keyCapCtrl => 'Ctrl';

  @override
  String get keyCapAlt => 'Alt';

  @override
  String get keyCapShift => 'Shift';

  @override
  String get keyLeft => 'Left';

  @override
  String get keyUp => 'Up';

  @override
  String get keyDown => 'Down';

  @override
  String get keyRight => 'Right';

  @override
  String get keyCapHome => 'Home';

  @override
  String get keyCapEnd => 'End';

  @override
  String get keyCapPageUp => 'PgUp';

  @override
  String get keyCapPageDown => 'PgDn';

  @override
  String get keyCapInsert => 'Ins';

  @override
  String get keyCapDelete => 'Del';

  @override
  String get keyCapPrintScreen => 'PrtSc';

  @override
  String get keyCapCtrlAltDel => 'Ctrl+Alt+Del';

  @override
  String get editorAddTitle => 'Add Host';

  @override
  String get editorEditTitle => 'Edit Host';

  @override
  String get editorSave => 'Save';

  @override
  String get editorAdd => 'Add';

  @override
  String get editorDeleteHost => 'Delete Host';

  @override
  String get editorAgentTipTitle => 'Add Periscope Agent to This Computer';

  @override
  String get editorAgentTipBody =>
      'A sharper, faster picture than RDP or VNC, with files, sound and chat, and it reaches this computer through your server from anywhere.';

  @override
  String get editorAgentTipAdd => 'Add Agent';

  @override
  String get editorSectionProtocol => 'Protocol';

  @override
  String get editorProtocolSshBody => 'Terminal, files and tunnels';

  @override
  String get editorProtocolSftpBody => 'Files only, over SSH';

  @override
  String get editorProtocolRdpBody => 'Windows and Linux';

  @override
  String get editorProtocolVncBody => 'Any shared screen';

  @override
  String get editorProtocolAgentBody =>
      'Preview: Periscope\'s own agent, fast enough for video and games. Same network only: from elsewhere, use Computers on a server.';

  @override
  String get editorSectionConnection => 'Connection';

  @override
  String get editorName => 'Name';

  @override
  String get editorNameHint => 'Living Room PC';

  @override
  String get editorRequired => 'Required';

  @override
  String get editorAddress => 'Address';

  @override
  String get editorPort => 'Port';

  @override
  String get editorPortInvalid => '1 to 65535';

  @override
  String get editorUsername => 'Username';

  @override
  String get editorPassword => 'Password';

  @override
  String get editorPasswordUnchanged => 'Unchanged';

  @override
  String get editorPasswordHelper =>
      'Stored in the system keychain, never in the hosts file.';

  @override
  String get editorKey => 'SSH Key';

  @override
  String get editorKeyNone => 'None, Password Only';

  @override
  String get editorKeyEmpty =>
      'No keys yet. A key signs in without a password.';

  @override
  String get editorKeyHelp => 'The key is tried first, then the password.';

  @override
  String get editorManageKeys => 'Manage Keys';

  @override
  String get editorAuth => 'Authentication';

  @override
  String get editorAuthHelp =>
      'Leave on Automatic unless the server refuses. KDE hosts need TLS only; most Windows hosts need NLA.';

  @override
  String get editorAuthTls => 'TLS Only';

  @override
  String get editorAuthNla => 'NLA';

  @override
  String get editorSectionDisplay => 'Display';

  @override
  String get editorResolution => 'Resolution';

  @override
  String get editorResolutionMatch => 'Match This Device';

  @override
  String get editorResolutionMatchBody =>
      'Sized to this window, and resized with it where the server allows. KDE hosts always use their own screen size.';

  @override
  String get editorResolutionFixedBody =>
      'Always this size; the window scales it to fit.';

  @override
  String get editorSectionNetwork => 'Network';

  @override
  String get editorThrough => 'Connect Through';

  @override
  String get editorDirect => 'Direct';

  @override
  String get editorDirectHelp => 'Periscope connects to this address itself.';

  @override
  String editorThroughItem(String name) {
    return '$name (SSH)';
  }

  @override
  String get editorThroughEmpty =>
      'Add an SSH host to tunnel through, for servers that only listen on localhost or sit behind a bastion.';

  @override
  String get editorThroughHelp =>
      'The address is resolved from the SSH host, so localhost means the SSH host itself.';

  @override
  String get editorMac => 'MAC Address';

  @override
  String get editorMacHelp => 'Enables Wake-on-LAN. Any separator works.';

  @override
  String get editorMacInvalid => 'Needs 12 hex digits';

  @override
  String get editorSectionTags => 'Group and Tags';

  @override
  String get editorTags => 'Add a Tag';

  @override
  String get editorTagsHint => 'Type a tag and press Enter';

  @override
  String hostTagsTooMany(int count) {
    return 'A host can have up to $count tags.';
  }

  @override
  String editorRemoveTag(String name) {
    return 'Remove $name';
  }

  @override
  String get editorSectionOverrides => 'This Host Only';

  @override
  String get editorOverridesBody => 'Everything else follows Settings.';

  @override
  String editorAppDefault(String value) {
    return 'App Default ($value)';
  }

  @override
  String get editorOn => 'On';

  @override
  String get editorOff => 'Off';

  @override
  String get keysImportedKey => 'Imported Key';

  @override
  String get keysTitle => 'SSH Keys';

  @override
  String get keysGenerateKey => 'Generate Key';

  @override
  String get keysGenerate => 'Generate';

  @override
  String keysCreated(String name) {
    return 'Created $name';
  }

  @override
  String keysImported(String name) {
    return 'Imported $name';
  }

  @override
  String get keysUnlockTitle => 'Unlock Key';

  @override
  String get keysUnlockBody =>
      'This key is protected by a passphrase. It is needed once, to import the key; after that the system keychain protects it.';

  @override
  String get keysUnlockWrong =>
      'That passphrase didn\'t unlock the key. Try again.';

  @override
  String get keysPassphrase => 'Passphrase';

  @override
  String get keysUnlock => 'Unlock';

  @override
  String get keysName => 'Name';

  @override
  String get keysImportKey => 'Import Key';

  @override
  String get keysEmptyTitle => 'No keys yet';

  @override
  String get keysEmptyBody =>
      'A key signs you in without a password, and can\'t be guessed or phished. Generate one here, install it on a host, then pick it in that host\'s settings.';

  @override
  String get keysActions => 'Key Actions';

  @override
  String get keysCopyPublic => 'Copy Public Key';

  @override
  String get keysInstall => 'Install on Host';

  @override
  String get keysCopied =>
      'Public key copied. Add it to ~/.ssh/authorized_keys on the host.';

  @override
  String get keysRenameTitle => 'Rename Key';

  @override
  String get keysRename => 'Rename';

  @override
  String get keysDeleteTitle => 'Delete Key?';

  @override
  String get keysDeleteBody =>
      'The private key is removed from this device. Hosts that have the public key keep it until you remove it there.';

  @override
  String get keysInstallNoHosts => 'Add an SSH host first.';

  @override
  String get keysInstallNoUser => 'Set a username on that host first.';

  @override
  String keysInstallPassword(String name) {
    return 'Needed once, to add the key to $name.';
  }

  @override
  String keysInstallFailed(String problem) {
    return 'Couldn\'t install the key: $problem';
  }

  @override
  String keysInstalled(String name) {
    return 'Installed on $name, which now signs in with this key.';
  }

  @override
  String get keysPrivateKey => 'Private Key';

  @override
  String get keysChooseFile => 'Choose File';

  @override
  String get keysImport => 'Import';

  @override
  String get filesNotConnected => 'Not connected';

  @override
  String filesNoSftp(String error) {
    return 'This host doesn\'t offer file access: $error';
  }

  @override
  String filesOpenFailed(String path, String error) {
    return 'Couldn\'t open $path: $error';
  }

  @override
  String filesSaved(String path) {
    return 'Saved to $path';
  }

  @override
  String filesDownloadFailed(String error) {
    return 'Download failed: $error';
  }

  @override
  String filesMkdirFailed(String error) {
    return 'Couldn\'t create the folder: $error';
  }

  @override
  String filesRenameFailed(String error) {
    return 'Couldn\'t rename: $error';
  }

  @override
  String filesDeleteFailed(String error) {
    return 'Couldn\'t delete: $error';
  }

  @override
  String get filesName => 'Name';

  @override
  String get filesSize => 'Size';

  @override
  String get filesModified => 'Modified';

  @override
  String get filesNewFolder => 'New Folder';

  @override
  String get filesCreate => 'Create';

  @override
  String get filesRename => 'Rename';

  @override
  String get filesDeleteFolderTitle => 'Delete Folder?';

  @override
  String get filesDeleteFileTitle => 'Delete File?';

  @override
  String filesDeleteFolderBody(String name, String host) {
    return '$name and everything in it will be deleted from $host. This can\'t be undone.';
  }

  @override
  String filesDeleteFileBody(String name, String host) {
    return '$name will be deleted from $host. This can\'t be undone.';
  }

  @override
  String filesTitle(String host) {
    return 'Files on $host';
  }

  @override
  String get filesUpload => 'Upload Files';

  @override
  String get filesRefresh => 'Refresh';

  @override
  String get filesUp => 'Up One Level';

  @override
  String get filesEmptyFolder => 'This folder is empty.';

  @override
  String get filesActions => 'Actions';

  @override
  String get filesDownload => 'Download';

  @override
  String get filesTransfers => 'Transfers';

  @override
  String get filesHomeOpen => 'Open';

  @override
  String get filesHomeMachines => 'Saved Hosts';

  @override
  String filesHomeOverSsh(String address) {
    return 'Over SSH to $address';
  }

  @override
  String get filesHomeFooter =>
      'Files are browsed over SSH (SFTP). A desktop host uses the same machine\'s saved SSH host if there is one, otherwise port 22 with the host\'s own sign-in.';

  @override
  String filesCopyHere(String place) {
    return 'Copy to $place';
  }

  @override
  String get filesOpen => 'Open';

  @override
  String get filesSaveToDownloads => 'Save to Downloads';

  @override
  String get filesThisPhone => 'This Phone';

  @override
  String get filesThisComputer => 'This Computer';

  @override
  String get filesThisDevice => 'this device';

  @override
  String filesUploadFailed(String error) {
    return 'Upload failed: $error';
  }

  @override
  String filesChooseFolderFor(String name) {
    return 'Choose a folder for $name';
  }

  @override
  String filesChooseFolderForMany(int count) {
    return 'Choose a folder for $count files';
  }

  @override
  String get filesSendHere => 'Send Here';

  @override
  String get filesSendHereByDefault => 'Send Files Here by Default';

  @override
  String get filesFailed => 'Failed';

  @override
  String get filesCanceled => 'Canceled';

  @override
  String filesCancelTransfer(String name) {
    return 'Cancel $name';
  }

  @override
  String get filesStopped => 'Stopped';

  @override
  String get filesStoppedThere => 'They stopped this transfer.';

  @override
  String get tunnelsListeningServer => 'Listening on the server';

  @override
  String tunnelsListeningLocal(String port) {
    return 'Listening on 127.0.0.1:$port';
  }

  @override
  String tunnelsTitle(String host) {
    return 'Port Forwards on $host';
  }

  @override
  String get tunnelsAdd => 'Add Forward';

  @override
  String get tunnelsIntro =>
      'Forwards run while Periscope is open, and listen on this device only, never the network around it.';

  @override
  String get tunnelsEmptyTitle => 'No forwards yet';

  @override
  String get tunnelsEmptyBody =>
      'Reach a service on the far side of this host as if it were running here: a web admin page, a database, a VNC server that only listens on localhost.';

  @override
  String get tunnelsStopped => 'Stopped';

  @override
  String get tunnelsCopyAddress => 'Copy Address';

  @override
  String get tunnelsActions => 'Forward Actions';

  @override
  String get tunnelsLocalBody =>
      'A port on this device reaches the target as seen from the server. The usual way to reach something behind it.';

  @override
  String get tunnelsRemoteBody =>
      'A port on the server reaches the target as seen from this device. Useful for showing the server something running here.';

  @override
  String get tunnelsDynamicBody =>
      'A SOCKS proxy on this device. Point a browser at it and everything it loads goes out through the server.';

  @override
  String get tunnelsEditTitle => 'Edit Forward';

  @override
  String get tunnelsPortServer => 'Port on the Server';

  @override
  String get tunnelsPortDevice => 'Port on This Device';

  @override
  String get tunnelsTargetHost => 'Target Host';

  @override
  String get tunnelsTargetPort => 'Target Port';

  @override
  String get tunnelsTargetNoScheme =>
      'Just the name or address, without http:// or a path.';

  @override
  String get tunnelsTargetNoPort =>
      'The port goes in Target Port. For an IPv6 address, write it in brackets: [fe80::1].';

  @override
  String get tunnelsTargetNoSpaces => 'A name or address has no spaces.';

  @override
  String get tunnelsDuplicate => 'This forward is already on the list.';

  @override
  String get tunnelsLowPort =>
      'Ports below 1024 need administrator rights on this device; 1024 or above works without them.';

  @override
  String get tunnelsKindLocal => 'Local';

  @override
  String get tunnelsKindRemote => 'Remote';

  @override
  String get tunnelsKindSocks => 'SOCKS';

  @override
  String tunnelsSummaryRemote(String port, String target) {
    return 'server:$port → $target';
  }

  @override
  String tunnelsSummarySocks(String port) {
    return 'SOCKS on $port';
  }

  @override
  String tunnelsTraffic(int count, String received, String sent) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count connections',
      one: '1 connection',
    );
    return '$_temp0, $received in, $sent out';
  }

  @override
  String tunnelsServerRefused(String port) {
    return 'The server refused to listen on port $port.';
  }

  @override
  String wakeTitle(String host) {
    return 'Waking $host';
  }

  @override
  String get wakeSending => 'Sending the wake.';

  @override
  String wakeSentThrough(String names) {
    return 'Sent through $names.';
  }

  @override
  String listAnd(String rest, String last) {
    return '$rest and $last';
  }

  @override
  String wakeWaiting(String protocol, String port, int count, String elapsed) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wakes',
      one: '1 wake',
    );
    return 'Waiting for $protocol on port $port to answer. $_temp0 sent, $elapsed so far.';
  }

  @override
  String wakeAwakeTitle(String host) {
    return '$host Is Awake';
  }

  @override
  String get wakeAwakeBody => 'Connecting now.';

  @override
  String wakeTimedOutTitle(String host) {
    return '$host Did Not Answer';
  }

  @override
  String get wakeTimedOutArp =>
      'The wake went out, but nothing answered in time. If the host is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.';

  @override
  String get wakeTimedOutFirmware =>
      'The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the host\'s firmware and network settings.';

  @override
  String get wakeFailedTitle => 'Couldn\'t Send the Wake';

  @override
  String get wakeKeepTrying => 'Keep Trying';

  @override
  String get wakeDetails => 'Details';

  @override
  String get wakeHideDetails => 'Hide Details';

  @override
  String get wakeDetailsCopy => 'Copy';

  @override
  String get wakeDetailsCopied => 'Copied.';

  @override
  String get wakeConnectAnyway => 'Connect Anyway';

  @override
  String wakeWaitingComputer(String host, int count, String elapsed) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wakes',
      one: '1 wake',
    );
    return 'Waiting for $host to come online. $_temp0 sent, $elapsed so far.';
  }

  @override
  String get wakeReadyBody => 'It\'s ready.';

  @override
  String wakeRouterNotHere(String router) {
    return 'It\'s woken through $router, which isn\'t saved on this device. Wake it from the web console, or save $router here too.';
  }

  @override
  String get sshConnecting => 'Connecting';

  @override
  String get sshNoUsername => 'This host has no username to sign in with.';

  @override
  String get sshKeyUnloadable =>
      'The key for this host couldn\'t be loaded, so only the password will be tried.';

  @override
  String get sshConnected => 'Connected';

  @override
  String get sshKeyRejected => 'Host Key Rejected';

  @override
  String get sshKeyNotAccepted =>
      'The server didn\'t accept the key. Install it on the host from Settings > Security > SSH Keys, or sign in with the password.';

  @override
  String get sshCanceled => 'Canceled';

  @override
  String get sshNoShell => 'Couldn\'t open a shell';

  @override
  String get sshClosed => 'Session Closed';

  @override
  String get sshUnknownKeyTitle => 'Trust This Host?';

  @override
  String sshUnknownKeyBody(String endpoint) {
    return 'Periscope hasn\'t connected to $endpoint before. Check that this matches the host\'s key before trusting it.';
  }

  @override
  String get sshFingerprint => 'Fingerprint';

  @override
  String get sshAccept => 'Trust and Connect';

  @override
  String get sshChangedKeyTitle => 'Host Key Changed';

  @override
  String sshChangedKeyBody(String endpoint) {
    return 'The key for $endpoint isn\'t the one previously accepted. This can mean the server was rebuilt, or that the connection is being intercepted. Only continue if you know why it changed.';
  }

  @override
  String get sshPrevious => 'Previously';

  @override
  String get sshNow => 'Now';

  @override
  String get sshAcceptNew => 'Trust New Key';

  @override
  String sshPasswordFor(String user) {
    return 'Password for $user';
  }

  @override
  String get sshBrowseFiles => 'Browse Files';

  @override
  String get sshSetUsername => 'Set a username on this host first.';

  @override
  String sshConnectFailed(String error) {
    return 'Couldn\'t connect: $error';
  }

  @override
  String get passwordShow => 'Show Password';

  @override
  String get passwordHide => 'Hide Password';

  @override
  String get discoveryFromClient => 'From the Tailscale client on this device.';

  @override
  String get discoveryFromApi => 'From the Tailscale API.';

  @override
  String discoveryTailscaleFailed(String error) {
    return 'Couldn\'t reach Tailscale: $error';
  }

  @override
  String get discoveryTitle => 'Find Hosts';

  @override
  String get discoveryThisNetwork => 'This Network';

  @override
  String get discoveryScanning => 'Looking for SSH, RDP and VNC servers nearby';

  @override
  String get discoveryScanAgain => 'Scan Again';

  @override
  String discoverySavedAs(String name) {
    return 'Saved as $name';
  }

  @override
  String get discoveryNothing =>
      'Nothing answered. Hosts that are asleep, behind a firewall, or on another network won\'t show up here.';

  @override
  String discoveryAdd(String protocol) {
    return 'Add $protocol';
  }

  @override
  String discoveryFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hosts found',
      one: '1 host found',
    );
    return '$_temp0';
  }

  @override
  String discoveryConnectProtocol(String protocol) {
    return 'Connect ($protocol)';
  }

  @override
  String discoveryAddPort(String protocol, String port) {
    return 'Add $protocol :$port';
  }

  @override
  String get discoveryTailnetTitle => 'Connect to Your Tailnet';

  @override
  String get discoveryTailnetMobile =>
      'The Tailscale app doesn\'t share its device list, so Periscope asks the Tailscale API instead. Create an access token in the admin console under Settings > Keys, and paste it here. It\'s kept in the system keychain.';

  @override
  String get discoveryTailnetDesktop =>
      'The tailscale command isn\'t available here, so Periscope asks the Tailscale API instead. Create an access token in the admin console under Settings > Keys, and paste it here. It\'s kept in the system keychain.';

  @override
  String get discoveryToken => 'API Access Token';

  @override
  String get discoveryLoad => 'Load Devices';

  @override
  String get discoveryForgetToken => 'Forget Token';

  @override
  String get pipelineNoTexture => 'Texture unavailable';

  @override
  String get pipelineTitle => 'Frame Pipeline Test';

  @override
  String get pipelineStop => 'Stop';

  @override
  String get pipelineStart => 'Start';

  @override
  String get pipelineThroughput => 'Throughput';

  @override
  String get pipelineWaiting => 'Waiting for frames';

  @override
  String get pipelineProduced => 'Produced';

  @override
  String get pipelineRasterized => 'Rasterized';

  @override
  String get pipelineFrames => 'Frames';

  @override
  String get pipelineSurface => 'Surface';

  @override
  String get pipelineNotCopied => 'Copies Avoided';

  @override
  String get pipelineBody =>
      'Rust renders on its own thread and Flutter composites the texture directly. Only the frame counters cross the bridge.';

  @override
  String get keyErrorNotPrivate =>
      'That isn\'t a private key. It should start with \"-----BEGIN OPENSSH PRIVATE KEY-----\" or similar.';

  @override
  String get keyErrorNeedsPassphrase =>
      'This key is protected by a passphrase.';

  @override
  String get keyErrorWrongPassphrase =>
      'Couldn\'t unlock the key. Check the passphrase.';

  @override
  String keyErrorUnreadable(String error) {
    return 'Couldn\'t read the key: $error';
  }

  @override
  String get keyErrorEmpty => 'The file doesn\'t contain a key.';

  @override
  String get tailscaleTokenRejected =>
      'Tailscale didn\'t accept the token. It may have expired; access tokens last at most 90 days.';

  @override
  String tailscaleStatus(String code) {
    return 'Tailscale answered with status $code.';
  }

  @override
  String sshShellFailed(String error) {
    return 'Couldn\'t open a shell: $error';
  }

  @override
  String get keyInstallUnsafe =>
      'The public key contains characters that can\'t be installed safely.';

  @override
  String keyInstallExit(String code) {
    return 'The host reported exit status $code.';
  }

  @override
  String keyInstallFailed(String error) {
    return 'Couldn\'t run the install command: $error';
  }

  @override
  String tunnelsNotConnected(String host) {
    return 'Not connected to $host.';
  }

  @override
  String tunnelsListenFailed(String port, String error) {
    return 'Couldn\'t listen on port $port: $error';
  }

  @override
  String get sessionStatusVerifying => 'Verifying certificate';

  @override
  String get sessionStatusAuthenticating => 'Authenticating';

  @override
  String get sshAuthFailed => 'The host refused that sign-in.';

  @override
  String get fullScreenEnter => 'Full Screen (F11)';

  @override
  String get fullScreenExit => 'Exit Full Screen (F11)';

  @override
  String get sessionNeedsUsername =>
      'This host has no username. Add one in Edit Host to sign in.';

  @override
  String sessionSignInRefused(String detail) {
    return 'The server closed the connection right after sign-in, which usually means the username or password was not accepted. Check them in Edit Host.\n\n($detail)';
  }

  @override
  String get updatesTitle => 'Updates';

  @override
  String get updateCurrentVersion => 'Current Version';

  @override
  String get updateChannel => 'Update Channel';

  @override
  String get updateChannelHelp =>
      'Dev includes the latest pre-release test builds.';

  @override
  String get updateChannelStable => 'Stable';

  @override
  String get updateChannelDev => 'Dev';

  @override
  String get updateAutoCheck => 'Automatic Update Checks';

  @override
  String get updateFrequency => 'How Often';

  @override
  String get updateFrequencyLaunch => 'Every Launch';

  @override
  String get updateFrequencyDaily => 'Daily';

  @override
  String get updateFrequencyWeekly => 'Weekly';

  @override
  String get updateCheckNow => 'Check for Updates';

  @override
  String get updateChecking => 'Checking…';

  @override
  String get updateUpToDate => 'You\'re on the latest version.';

  @override
  String get updateCheckFailed =>
      'Couldn\'t reach GitHub. Check your connection and try again.';

  @override
  String get updateNeedsToken =>
      'Periscope\'s releases are private. Add a GitHub token below to check for updates.';

  @override
  String updateAvailable(String version) {
    return 'Version $version is available';
  }

  @override
  String get updateReleaseNotes => 'Release Notes';

  @override
  String get updateViewOnGitHub => 'View on GitHub';

  @override
  String get updateDownloadInstall => 'Download & Install';

  @override
  String get updateInstallDownloaded => 'Install';

  @override
  String updateDownloading(String percent) {
    return 'Downloading… $percent%';
  }

  @override
  String get updateInstallFailed =>
      'Download failed. Try again, or use View on GitHub.';

  @override
  String get updateBannerCta => 'Tap to view what\'s new and install.';

  @override
  String get updateBannerView => 'View';

  @override
  String get updateBannerDismiss => 'Dismiss Update Banner';

  @override
  String get updatePrivateReleases => 'Private Releases';

  @override
  String get updateToken => 'GitHub Token';

  @override
  String get updateTokenHelp =>
      'Only needed while Periscope\'s repository is private.';

  @override
  String get updateTokenSet => 'Set. Stored in the system keychain.';

  @override
  String get updateTokenRemove => 'Remove Token';

  @override
  String get updateTokenTitle => 'GitHub Token';

  @override
  String get updateTokenBody =>
      'A fine-grained token with read access to the repository\'s contents lets Periscope see and download its private releases. It\'s kept in the system keychain.';

  @override
  String updateErrorRefused(String status) {
    return 'The download was refused (HTTP $status).';
  }

  @override
  String updateErrorStopped(String error) {
    return 'The download stopped: $error.';
  }

  @override
  String updateErrorIncomplete(String received, String total) {
    return 'The download was incomplete ($received of $total bytes). Your current version was kept.';
  }

  @override
  String updateErrorInstaller(String error) {
    return 'Couldn\'t open the installer: $error';
  }

  @override
  String get wakeNoMac => 'This host has no MAC address to wake it with.';

  @override
  String get wakeSendFailed =>
      'Couldn\'t send the wake packet from this device.';

  @override
  String wakeRelayUnreachable(String host) {
    return 'Couldn\'t sign in to $host to wake it.';
  }

  @override
  String wakeRelayNoTool(String host) {
    return '$host has no way to send a wake. Install wakeonlan or etherwake there.';
  }

  @override
  String wakeRelayFailed(String host) {
    return '$host couldn\'t send the wake.';
  }

  @override
  String get editorWakeThrough => 'Wake Through';

  @override
  String get editorWakeDirect => 'This Device';

  @override
  String get editorWakeThroughHelp =>
      'From outside the host\'s network, pick an SSH host on that network, such as its router, to send the wake from there. From this device, it reaches other networks only while their router remembers the sleeping machine.';

  @override
  String get hostSetUpWake => 'Set Up Wake-on-LAN';

  @override
  String get wakeScreenTitle => 'Wake-on-LAN';

  @override
  String get wakeScreenIntro =>
      'Wake a sleeping machine, then connect to it. A host needs its MAC address to be woken; tapping a sleeping host wakes it first.';

  @override
  String get wakeReady => 'Ready to Wake';

  @override
  String get wakeNotSetUp => 'Not Set Up';

  @override
  String get wakeAddMac => 'Add MAC';

  @override
  String wakeVia(String host) {
    return 'Through $host';
  }

  @override
  String get wakeFindTitle => 'Finding a MAC Address';

  @override
  String get wakeFindWindows =>
      'Windows: run getmac /v, or open the network adapter\'s properties; it\'s the Physical Address.';

  @override
  String get wakeFindLinux =>
      'Linux: run ip link; it follows link/ether. To let Periscope find it by itself, set publish-workstation=yes in /etc/avahi/avahi-daemon.conf and restart avahi-daemon.';

  @override
  String get wakeFindMac => 'macOS: run ifconfig en0 | grep ether.';

  @override
  String get wakeFindAutoBody =>
      'Periscope fills it in by itself when it can: Linux machines found on this network, desktop builds from the network\'s address table, and SSH hosts when you connect.';

  @override
  String get wakeFindFirmware =>
      'The machine also needs Wake-on-LAN turned on in its firmware and network adapter settings, and should sleep rather than shut down.';

  @override
  String wakeLearnedMac(String host) {
    return 'Learned the MAC address of $host, so it can now be woken.';
  }

  @override
  String get settingsTypeAsKeys => 'Type as Key Presses';

  @override
  String get settingsTypeAsKeysBody =>
      'Send on-screen typing to RDP hosts as key presses, which every server understands.';

  @override
  String get settingsInputLog => 'Show Input Log';

  @override
  String get settingsInputLogBody =>
      'Lists each key the phone sends, over the remote desktop, to work out a keyboard that misbehaves.';

  @override
  String get sessionInputLogEmpty => 'Input log: type something.';

  @override
  String wakeSetupTitle(String host) {
    return 'Wake-on-LAN for $host';
  }

  @override
  String get wakeSetupIntro =>
      'Periscope wakes a sleeping machine through its network card. All it needs is that card\'s MAC address.';

  @override
  String get wakeSetupNeedsMac => 'Enter the MAC address to wake this host.';

  @override
  String get wakeSetupSaveAndWake => 'Save and Wake Now';

  @override
  String get wakeSetupNoRelays =>
      'Sent from this device, which only works on the same network. Add Your Router lets Periscope find the address and wake the machine from anywhere.';

  @override
  String get wakeAddRouter => 'Add Your Router';

  @override
  String get wakeRouterLabel => 'Router';

  @override
  String get wakeRouterNote =>
      'Wakes machines and finds their addresses. Turn on SSH in the router\'s settings (on ASUS: Administration > System).';

  @override
  String get lockTitle => 'Periscope Is Locked';

  @override
  String get lockEnterPin => 'Enter your PIN.';

  @override
  String lockWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tries left before a wait.',
      one: '1 try left before a wait.',
      zero: 'The next wrong one means a wait.',
    );
    return 'Wrong PIN. $_temp0';
  }

  @override
  String lockWait(String time) {
    return 'Too many wrong PINs. Try again in $time.';
  }

  @override
  String get lockWaitShort =>
      'Too many wrong PINs. Wait a moment, then try again.';

  @override
  String get lockKeychainUnavailable =>
      'The system keychain is locked or unavailable, so the PIN can\'t be checked. Unlock or start it, then try again. This doesn\'t count as a wrong PIN.';

  @override
  String get keychainUnavailableWhy =>
      'the system keychain is locked or unavailable (on Linux, GNOME Keyring or KWallet has to be running)';

  @override
  String get keychainUnavailableSettings =>
      'The system keychain is locked or unavailable, so passwords and keys can\'t be kept. On Linux, GNOME Keyring or KWallet has to be running.';

  @override
  String get editorSaveWithoutPasswordTitle => 'Save Without the Password?';

  @override
  String editorSaveWithoutPasswordBody(String why, String host) {
    return 'The password can\'t be kept: $why. Save $host without it? You\'ll be asked for it when you connect.';
  }

  @override
  String get editorSaveWithoutPassword => 'Save Without Password';

  @override
  String savedWithoutPassword(String host, String why) {
    return 'Saved $host without its password: $why.';
  }

  @override
  String keysCouldntSave(String why) {
    return 'Couldn\'t save the key: $why.';
  }

  @override
  String lockCouldntSetPin(String why) {
    return 'Couldn\'t set the PIN: $why. App Lock stays as it was.';
  }

  @override
  String importCouldntRead(String file, String error) {
    return 'Couldn\'t read $file: $error';
  }

  @override
  String importSkippedFiles(String files) {
    return 'Skipped what couldn\'t be read: $files.';
  }

  @override
  String importPasswordsNotKept(int count, String why) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count passwords or keys weren\'t kept',
      one: '1 password or key wasn\'t kept',
    );
    return '$_temp0: $why.';
  }

  @override
  String get lockUseBiometrics => 'Use Fingerprint or Face';

  @override
  String get lockBiometricHint => 'Use your fingerprint or face to unlock.';

  @override
  String get lockUsePin => 'Use PIN';

  @override
  String get lockBiometricReason => 'Unlock Periscope';

  @override
  String get lockForgot => 'Forgot Your PIN?';

  @override
  String get lockForgotTitle => 'Forgot Your PIN?';

  @override
  String get lockForgotBody =>
      'A forgotten PIN can\'t be recovered. The only way back in is to erase everything Periscope keeps on this device: hosts, saved passwords, SSH keys and settings. If you made a backup, you can restore it afterward.';

  @override
  String get lockEraseEverything => 'Erase Everything';

  @override
  String pinDigitsEntered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count digits entered',
      one: '1 digit entered',
    );
    return '$_temp0';
  }

  @override
  String get pinBackspace => 'Delete';

  @override
  String get pinContinue => 'Continue';

  @override
  String get pinChooseTitle => 'Choose a PIN';

  @override
  String get pinChooseBody =>
      '4 to 8 digits. Periscope asks for it when it opens.';

  @override
  String get pinConfirmTitle => 'Enter It Again';

  @override
  String get pinConfirmBody => 'To make sure it\'s the one you meant.';

  @override
  String get pinMismatch => 'Those didn\'t match. Choose a PIN again.';

  @override
  String get pinVerifyTitle => 'Enter Your PIN';

  @override
  String get pinVerifyBody => 'Needed to change the app lock.';

  @override
  String get settingsAppLockTitle => 'App Lock';

  @override
  String get settingsAppLock => 'Lock Periscope';

  @override
  String get settingsAppLockBody =>
      'Ask for a PIN or your fingerprint to open Periscope. Open sessions keep running while it\'s locked.';

  @override
  String get settingsAppLockFooter =>
      'While the lock is on, Android 13 and later show no picture of Periscope in Recent Apps.';

  @override
  String get settingsLockBiometric => 'Unlock with Fingerprint or Face';

  @override
  String get settingsLockBiometricBody =>
      'Instead of typing the PIN each time.';

  @override
  String get settingsLockAfter => 'Lock After';

  @override
  String get settingsLockAfterBody =>
      'How long Periscope can be in the background, or a computer\'s window go untouched, before it asks again.';

  @override
  String get lockAfterImmediately => 'Immediately';

  @override
  String get lockAfterOneMinute => '1 Minute';

  @override
  String get lockAfterFiveMinutes => '5 Minutes';

  @override
  String get lockAfterFifteenMinutes => '15 Minutes';

  @override
  String get settingsChangePin => 'Change PIN';

  @override
  String get settingsLockNow => 'Lock Now';

  @override
  String get wakeFindAuto => 'Find It Automatically';

  @override
  String get wakeFinding => 'Looking for it on the network…';

  @override
  String get wakeFindFound => 'Found it on the network. Save to keep it.';

  @override
  String get wakeFindNotFound =>
      'Couldn\'t find it automatically. Windows PCs answer when they\'re on your network. For Linux, choose an SSH host on its network (its router, say) under Wake Through and try again, or look the address up as shown below.';

  @override
  String get wakeFindYourself => 'Find It Yourself';

  @override
  String get settingsBackup => 'Backup and Import';

  @override
  String get settingsBackupSummary =>
      'Back up, restore, and bring hosts in from other apps';

  @override
  String get backupCreate => 'Save a Backup File';

  @override
  String get backupCreateBody =>
      'Save your hosts, and optionally their passwords, SSH keys and settings, to one encrypted file.';

  @override
  String get backupRestore => 'Restore a Backup File';

  @override
  String get backupRestoreBody =>
      'Bring in hosts from a backup made on this or another device.';

  @override
  String get backupFooter =>
      'Backups are encrypted with a password you choose. Nobody can open one without it, including you, so keep it somewhere safe.';

  @override
  String get backupIncludeSecrets => 'Include Passwords and SSH Keys';

  @override
  String get backupIncludeSecretsBody =>
      'Off, the backup has your hosts but you sign in to each again.';

  @override
  String get backupIncludeSettings => 'Include Settings';

  @override
  String get backupPassword => 'Backup Password';

  @override
  String backupPasswordHelp(int count) {
    return 'At least $count characters. It can\'t be recovered if forgotten.';
  }

  @override
  String get backupPasswordConfirm => 'Confirm Password';

  @override
  String get backupPasswordMismatch => 'The passwords don\'t match.';

  @override
  String get backupSave => 'Save Backup';

  @override
  String get backupWorking => 'Encrypting the backup…';

  @override
  String get backupRestoring => 'Restoring…';

  @override
  String backupSaved(String name) {
    return 'Backup saved: $name';
  }

  @override
  String get backupFailed => 'Something went wrong. Nothing was changed.';

  @override
  String get commonSomethingWrong => 'Something went wrong.';

  @override
  String get backupFileType => 'Periscope Backup';

  @override
  String get backupNotABackupTitle => 'Not a Periscope Backup';

  @override
  String get backupNotABackupBody =>
      'This file isn\'t a Periscope backup, or it\'s damaged.';

  @override
  String get backupOpenTitle => 'Open Backup';

  @override
  String get backupOpenBody => 'Enter the password this backup was made with.';

  @override
  String get backupOpen => 'Open';

  @override
  String get backupWrongPassword => 'That\'s not this backup\'s password.';

  @override
  String get backupTooNew =>
      'This backup is from a newer version of Periscope. Update Periscope, then try again.';

  @override
  String backupMadeOn(String when) {
    return 'Made $when. It has:';
  }

  @override
  String backupHosts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hosts',
      one: '1 host',
    );
    return '$_temp0';
  }

  @override
  String backupKeys(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count SSH keys',
      one: '1 SSH key',
    );
    return '$_temp0';
  }

  @override
  String get backupHasPasswords => 'Saved passwords';

  @override
  String get backupHasSettings => 'Settings';

  @override
  String get backupMerge => 'Add to What\'s Here';

  @override
  String get backupMergeBody =>
      'Hosts already on this device stay. Ones in the backup are added, or updated if they came from it before.';

  @override
  String get backupReplace => 'Replace Everything';

  @override
  String get backupReplaceBody =>
      'This device ends up with exactly the backup\'s hosts and keys.';

  @override
  String get backupRestoreSettings => 'Restore Settings Too';

  @override
  String get backupRestoreAction => 'Restore';

  @override
  String backupRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Restored $count hosts.',
      one: 'Restored 1 host.',
    );
    return '$_temp0';
  }

  @override
  String get settingsRemoteLayout => 'Remote Keyboard Layout';

  @override
  String get settingsRemoteLayoutBody =>
      'The keyboard layout your remote computers use. Hosts can set their own in Edit Host.';

  @override
  String get layoutUs => 'English (US)';

  @override
  String get layoutUk => 'English (UK)';

  @override
  String get layoutGerman => 'German';

  @override
  String get layoutSwissGerman => 'Swiss German';

  @override
  String get layoutFrench => 'French';

  @override
  String get layoutSpanish => 'Spanish';

  @override
  String get layoutItalian => 'Italian';

  @override
  String get layoutPortuguese => 'Portuguese';

  @override
  String get layoutSwedish => 'Swedish and Finnish';

  @override
  String get layoutNorwegian => 'Norwegian';

  @override
  String get layoutDanish => 'Danish';

  @override
  String get quickTitle => 'Quick Connect';

  @override
  String get quickIntro => 'Connect to a machine without adding it first.';

  @override
  String get quickAddressHint => '192.168.1.20, desk.local:3390, pi@10.0.0.5';

  @override
  String get quickAddressInvalid =>
      'Enter a host name or IP address, with a port if it isn\'t the usual one.';

  @override
  String get quickNeedsUser => 'Enter the account to sign in with.';

  @override
  String get quickSave => 'Save as a Host';

  @override
  String get quickSaveBody => 'Keep it in your hosts for next time.';

  @override
  String quickConnectTo(String address) {
    return 'Connect to $address';
  }

  @override
  String get quickConnectToBody => 'Without adding it as a host';

  @override
  String get importGroup => 'Import and Export';

  @override
  String get importFiles => 'Import Hosts';

  @override
  String get importFilesBody =>
      'From .rdp files, Remmina profiles, an aRDP export, an SSH config or a Periscope host list.';

  @override
  String get importRemmina => 'Import from Remmina';

  @override
  String get importRemminaBody =>
      'Every connection saved in Remmina on this computer.';

  @override
  String get importTitle => 'Import Hosts';

  @override
  String importFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Found $count hosts.',
      one: 'Found 1 host.',
    );
    return '$_temp0';
  }

  @override
  String get importPasswordsNote =>
      'Saved passwords come along and go into this device\'s keychain.';

  @override
  String get importAlready => 'Already in your hosts';

  @override
  String importGateway(String gateway) {
    return 'Through the gateway $gateway';
  }

  @override
  String importAction(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Import $count Hosts',
      one: 'Import 1 Host',
      zero: 'Import',
    );
    return '$_temp0';
  }

  @override
  String importDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Imported $count hosts.',
      one: 'Imported 1 host.',
    );
    return '$_temp0';
  }

  @override
  String get importNothingTitle => 'Nothing to Import';

  @override
  String get importNothingBody =>
      'Periscope can import .rdp files, Remmina profiles (.remmina), aRDP\'s exported settings, SSH configs (~/.ssh/config) and Periscope host lists. These files weren\'t any of those, or held no hosts.';

  @override
  String get exportHosts => 'Export Hosts';

  @override
  String get exportHostsSubtitle =>
      'Your hosts as a file for the web console or another device. No passwords or keys.';

  @override
  String exportHostsBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Your $count hosts are saved as a file you can import here or in the web console.',
      one: 'Your 1 host is saved as a file you can import here or in the web console.',
    );
    return '$_temp0 Passwords, keys, jump hosts and tunnels stay on this device and are never in it.';
  }

  @override
  String get exportHostsAction => 'Export';

  @override
  String get exportHostsFileType => 'Periscope Host List';

  @override
  String exportHostsSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Exported $count hosts.',
      one: 'Exported 1 host.',
    );
    return '$_temp0';
  }

  @override
  String get exportHostsNone => 'No hosts of yours to export yet.';

  @override
  String get exportHostsFailed => 'Couldn\'t save the file.';

  @override
  String get sharedTitle => 'Shared Files';

  @override
  String sharedBody(String name) {
    return 'The remote computer sees this folder as a drive named $name. On Windows, it\'s under This PC.';
  }

  @override
  String get sharedAdd => 'Add Files';

  @override
  String get sharedOpenFolder => 'Open Folder';

  @override
  String get sharedSave => 'Save a Copy';

  @override
  String get sharedRefresh => 'Refresh';

  @override
  String sharedAddFailed(String name, String error) {
    return 'Couldn\'t add $name: $error';
  }

  @override
  String get sharedEmpty =>
      'Nothing here yet. Add files for the remote computer to open, or save files into this drive from the remote and they\'ll show up here.';

  @override
  String get sessionSharedFiles => 'Shared Files';

  @override
  String get settingsShareFolder => 'Share a Folder';

  @override
  String get settingsShareFolderBody =>
      'Remote desktops see Periscope\'s transfer folder as a drive, for moving files either way.';

  @override
  String get settingsShareFolderWindows =>
      'The Windows app can\'t share a folder with a remote desktop. Send files to a computer with Periscope Agent with Send Files, or over SSH with Browse Files.';

  @override
  String get settingsChooseSendFolder => 'Choose Where to Send';

  @override
  String get settingsChooseSendFolderBody =>
      'Send Files asks which folder on the computer they go to. Off, they go to its Downloads folder.';

  @override
  String get settingsChooseSaveFolder => 'Choose Where to Save';

  @override
  String get settingsChooseSaveFolderBody =>
      'Saving files from a computer asks where they go. Off, they go to Downloads.';

  @override
  String get settingsFilesFolder => 'Files Folder';

  @override
  String get settingsFilesFolderPhoneDefault => 'Downloads';

  @override
  String get settingsSharedFolderDefault => 'Periscope in Downloads';

  @override
  String get settingsMicrophone => 'Send Microphone';

  @override
  String get settingsMicrophoneBody =>
      'Remote programs can hear this device\'s microphone, for calls and dictation.';

  @override
  String get editorShareFolder => 'Share a Folder';

  @override
  String get editorMicrophone => 'Send Microphone';

  @override
  String get editorSectionGateway => 'Remote Desktop Gateway';

  @override
  String get editorGatewayBody =>
      'For computers reached through a company\'s gateway. Leave empty to connect directly.';

  @override
  String get editorGateway => 'Gateway Address';

  @override
  String get editorGatewayHint => 'gateway.example.com';

  @override
  String get editorGatewayUsername => 'Gateway Username';

  @override
  String get editorGatewayUsernameHelp => 'Leave empty to use the host\'s.';

  @override
  String get editorGatewayPassword => 'Gateway Password';

  @override
  String get editorGatewayPasswordHelp => 'Leave empty to use the host\'s.';

  @override
  String get editorGatewayWithJump =>
      'A gateway replaces the SSH tunnel; choose one or the other.';

  @override
  String shortcutConnect(String host) {
    return 'Connect to $host';
  }

  @override
  String shortcutWake(String host) {
    return 'Wake $host';
  }

  @override
  String get tileSending => 'Sending…';

  @override
  String get tileSent => 'Wake sent';

  @override
  String get tileFailed => 'Couldn\'t send';

  @override
  String get tileDefault => 'Wake-on-LAN';

  @override
  String get hostAddToHome => 'Add to Home Screen';

  @override
  String get hostGoToSession => 'Go to Session';

  @override
  String get hostCardConnected => 'Connected';

  @override
  String get hostAddToHomeFailed =>
      'This launcher doesn\'t take shortcuts from apps.';

  @override
  String get settingsTile => 'Quick Settings Tile';

  @override
  String get settingsTileBody =>
      'Wakes this host from the Quick Settings panel, without opening Periscope.';

  @override
  String get settingsTileNone => 'None';

  @override
  String get settingsTileAdd => 'Add the Tile to Quick Settings';

  @override
  String get settingsTileAddBody =>
      'Or add it yourself: pull down Quick Settings, tap the pencil, and drag Wake-on-LAN in.';

  @override
  String get shortcutHostGone => 'That host isn\'t in Periscope anymore.';

  @override
  String get snippetsTitle => 'Snippets';

  @override
  String get snippetsNew => 'New Snippet';

  @override
  String get snippetsEdit => 'Edit Snippet';

  @override
  String get snippetsSendBody => 'Tap one to send it to this terminal.';

  @override
  String get snippetsManageBody =>
      'Commands you send often, one tap away in any terminal.';

  @override
  String get snippetsEmpty =>
      'No snippets yet. Save a command you type often, like a service restart or a log you tail.';

  @override
  String get snippetsName => 'Name';

  @override
  String get snippetsCommand => 'Command';

  @override
  String get snippetsRun => 'Run It';

  @override
  String get snippetsRunBody =>
      'Press Enter after it. Off leaves it at the prompt to finish.';

  @override
  String get settingsSnippets => 'Snippets';

  @override
  String get settingsSnippetsBody => 'Saved commands for the terminal.';

  @override
  String netRefused(String host, String port) {
    return 'Nothing answered on port $port at $host. Check the port, and that the server is running there.';
  }

  @override
  String netTimedOut(String endpoint) {
    return '$endpoint didn\'t answer. It may be asleep, off, or on a network that can\'t be reached from here.';
  }

  @override
  String netCutShort(String host) {
    return '$host was reached, but a router on the way drops the rest of the connection. This is often a one-way route between two networks, or a router\'s NAT acceleration.';
  }

  @override
  String netNotFound(String host) {
    return 'Couldn\'t find $host. Check the name, or use its IP address.';
  }

  @override
  String netUnreachable(String host) {
    return 'There\'s no route to $host from here. Is it on the right network, or behind a VPN?';
  }

  @override
  String netReset(String host) {
    return '$host closed the connection as it opened. The server may not speak this protocol on that port.';
  }

  @override
  String get snippetsCommandHint => 'sudo systemctl restart nginx';

  @override
  String get hostFavorite => 'Add to Favorites';

  @override
  String get hostUnfavorite => 'Remove from Favorites';

  @override
  String get hostsSort => 'Sort';

  @override
  String get hostsSortAndView => 'Sort and View';

  @override
  String get hostsSortRecent => 'Recently Used';

  @override
  String get hostsSortName => 'Name';

  @override
  String get hostsSortStatus => 'Online First';

  @override
  String get hostsSortAdded => 'Order Added';

  @override
  String get hostsEmptyImport => 'Import Hosts';

  @override
  String get vncWrongPassword =>
      'The VNC server didn\'t accept that password. Check it in Edit Host, then reconnect.';

  @override
  String get vncNeedsPassword =>
      'This VNC server needs a password. Add it in Edit Host, then reconnect.';

  @override
  String get vncUnsupportedSecurity =>
      'This VNC server asks for a kind of sign-in Periscope doesn\'t support.';

  @override
  String get vncNeedsUsername =>
      'This server signs in with a user account. Add its username and password in Edit Host, then reconnect.';

  @override
  String get editorSectionNotes => 'Notes';

  @override
  String get editorNotesHint => 'Living room PC. BIOS is F2.';

  @override
  String get editorNotesHelper =>
      'Anything that helps tell your machines apart. Not for passwords: notes aren\'t kept in the keychain.';

  @override
  String get editorSectionSystem => 'System';

  @override
  String get editorSystemName => 'Operating System';

  @override
  String get editorSystemKernel => 'Kernel';

  @override
  String get editorSystemArch => 'Architecture';

  @override
  String editorSystemFromSsh(String date) {
    return 'Checked over SSH on $date';
  }

  @override
  String get editorSystemFromHint =>
      'Going by what the server says about itself. A saved SSH host for this machine gives the full details.';

  @override
  String get editorVncUsernameHelper =>
      'For a Mac, or a server that signs in with an account. Leave it empty for others; they use the password alone.';

  @override
  String get updateErrorNotAppImage =>
      'This copy of Periscope isn\'t running as an AppImage, so it can\'t replace itself. Download the new version from the release page.';

  @override
  String get updateErrorChecksum =>
      'The download didn\'t match the release\'s checksum, so it wasn\'t installed. Your current version was kept.';

  @override
  String get updateErrorWrongFile =>
      'The download isn\'t a Periscope build for this computer. Your current version was kept.';

  @override
  String get updateErrorQuiet => 'nothing arrived for a minute';

  @override
  String updateErrorCantWrite(String path) {
    return 'Couldn\'t write next to the app ($path), so it can\'t update itself here. Your current version was kept. Download the new version from the release page, or move Periscope to a folder you can write to.';
  }

  @override
  String get updateErrorFailed =>
      'The update couldn\'t be installed. Your current version was kept. Download the new version from the release page.';

  @override
  String get updateWinInUse =>
      'The last update couldn\'t replace Periscope\'s folder (something was still using a file in it), so this version was started again. Try Install again, or download the new version from the release page.';

  @override
  String get updateWinStillRunning =>
      'The last update didn\'t install because Periscope didn\'t close in time. Try Install again.';

  @override
  String get updateWinLost =>
      'The last update couldn\'t finish, so this copy was started from Periscope\'s old folder (its name ends in .old). Download the new version from the release page and install it.';

  @override
  String get updateWinCrashed =>
      'The new version closed as soon as it started, so the version you had was put back. Download the new version from the release page to try it again.';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle => 'Detailed logs for troubleshooting';

  @override
  String get diagnosticsOn => 'On';

  @override
  String get diagnosticsIntro =>
      'When something goes wrong, such as a connection that gets stuck, turn on Diagnostic Logging and make it happen again. Each session gets its own log: open it to copy or save it for a bug report.';

  @override
  String get diagnosticsLogging => 'Diagnostic Logging';

  @override
  String get diagnosticsLoggingBody =>
      'Records each step of every connection in detail';

  @override
  String get diagnosticsPrivacy =>
      'The logs hold host addresses and what happened, never passwords or keys. They stay on this device (the newest 20 sessions, a few MB at most) unless you copy, share or save one.';

  @override
  String get diagnosticsLogs => 'Logs';

  @override
  String get diagnosticsClear => 'Clear Logs';

  @override
  String get diagnosticsClearTitle => 'Clear Every Log?';

  @override
  String get diagnosticsClearBody =>
      'Every diagnostic log kept on this device is deleted.';

  @override
  String get diagnosticsClearAction => 'Clear';

  @override
  String get diagnosticsCleared => 'Logs cleared.';

  @override
  String get diagnosticsEmpty =>
      'Nothing recorded yet. Turn on Diagnostic Logging and try again.';

  @override
  String get diagnosticsFileType => 'Text File';

  @override
  String get fileClipSendFiles => 'Send Files';

  @override
  String fileClipCopiedOne(String name, String host) {
    return '$name copied on $host';
  }

  @override
  String fileClipCopiedMany(int count, String host) {
    return '$count items copied on $host';
  }

  @override
  String get fileClipSave => 'Save';

  @override
  String fileClipSaving(int current, int total) {
    return 'Saving $current of $total';
  }

  @override
  String fileClipSendingPercent(String host, int percent) {
    return 'Sending to $host: $percent%';
  }

  @override
  String fileClipSending(int current, int total, String host) {
    return 'Sending $current of $total to $host';
  }

  @override
  String fileClipBytes(String done, String total) {
    return '$done of $total';
  }

  @override
  String fileClipSaved(int count, String where) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Saved $count files to $where',
      one: 'Saved to $where',
    );
    return '$_temp0';
  }

  @override
  String get fileClipDownloads => 'Downloads';

  @override
  String fileClipSent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files sent',
      one: 'File sent',
    );
    return '$_temp0';
  }

  @override
  String fileClipReady(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files ready to paste on the remote',
      one: 'File ready to paste on the remote',
    );
    return '$_temp0';
  }

  @override
  String get fileClipPasteNow => 'Paste Now';

  @override
  String fileClipFailed(String reason) {
    return 'Files didn\'t transfer: $reason';
  }

  @override
  String get hostsTags => 'Tags';

  @override
  String hostsTagsCount(int count) {
    return '$count Tags';
  }

  @override
  String get hostsClearTags => 'Clear Tags';

  @override
  String get editorGroup => 'Group';

  @override
  String get editorGroupHint => 'Home, Work, Lab';

  @override
  String get editorGroupHelp =>
      'The host list shows each group as its own section.';

  @override
  String get hostsUngrouped => 'No Group';

  @override
  String hostsGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hosts',
      one: '1 host',
    );
    return '$_temp0';
  }

  @override
  String hostsGroupExpand(String group) {
    return 'Show $group';
  }

  @override
  String hostsGroupCollapse(String group) {
    return 'Hide $group';
  }

  @override
  String get hostsGroupRename => 'Rename Group';

  @override
  String hostsGroupRenameTitle(String group) {
    return 'Rename $group';
  }

  @override
  String get hostsGroupUngroup => 'Ungroup Hosts';

  @override
  String get hostsGroupName => 'Group Name';

  @override
  String get hostMoveToGroup => 'Move to Group';

  @override
  String hostMoveToGroupTitle(String host) {
    return 'Move $host to a Group';
  }

  @override
  String get hostNoGroup => 'No Group';

  @override
  String get hostNewGroup => 'New Group';

  @override
  String get commonRename => 'Rename';

  @override
  String get commonMove => 'Move';

  @override
  String get powerMenu => 'Power';

  @override
  String powerTitle(String host) {
    return 'Power: $host';
  }

  @override
  String get powerOverSsh => 'Over SSH';

  @override
  String powerThrough(String host) {
    return 'Over SSH, through $host';
  }

  @override
  String get powerSleep => 'Sleep';

  @override
  String get powerRestart => 'Restart';

  @override
  String get powerShutDown => 'Shut Down';

  @override
  String get powerSleepBody => 'Saves power until you wake it from Periscope.';

  @override
  String get powerSleepNoWakeBody =>
      'Set up Wake-on-LAN first if you want to wake it from here.';

  @override
  String get powerRestartBody => 'Back in a minute or two.';

  @override
  String get powerShutDownBody =>
      'Some machines can\'t be woken from off, only from sleep.';

  @override
  String get powerNeedsSsh =>
      'Power actions sign in over SSH. Add an SSH host for this machine to use them.';

  @override
  String get powerAddSsh => 'Add SSH Host';

  @override
  String get powerUnsupported =>
      'This device\'s SSH is its own command line, so Periscope can\'t run power actions on it.';

  @override
  String get powerClosesSessions =>
      'Open sessions to this machine close first.';

  @override
  String powerRestartTitle(String host) {
    return 'Restart $host?';
  }

  @override
  String powerShutDownTitle(String host) {
    return 'Shut Down $host?';
  }

  @override
  String get powerConfirmBody =>
      'Anything unsaved on it is lost, for anyone using it.';

  @override
  String powerWorking(String host) {
    return 'Asking $host…';
  }

  @override
  String powerUnreachable(String host) {
    return 'Couldn\'t sign in to $host over SSH.';
  }

  @override
  String get powerPasswordTitle => 'Administrator Password';

  @override
  String powerPasswordBody(String user, String host) {
    return '$user on $host needs a password for this (sudo). It\'s used once and not saved.';
  }

  @override
  String get powerPasswordWrong => 'That password didn\'t work. Try again.';

  @override
  String powerSleeping(String host) {
    return '$host is going to sleep.';
  }

  @override
  String powerRestarting(String host) {
    return '$host is restarting.';
  }

  @override
  String powerShuttingDown(String host) {
    return '$host is shutting down.';
  }

  @override
  String powerSleepAsked(String host) {
    return 'Sleep was asked; $host went offline before answering.';
  }

  @override
  String powerRestartAsked(String host) {
    return 'Restart was asked; $host went offline before answering.';
  }

  @override
  String powerShutDownAsked(String host) {
    return 'Shut Down was asked; $host went offline before answering.';
  }

  @override
  String powerFailed(String host) {
    return '$host didn\'t accept the request.';
  }

  @override
  String get settingsScalingAuto => 'Automatic';

  @override
  String get settingsScalingAutoBody =>
      'Fits the window, or fills an upright phone with a wide desktop; pan to see the rest.';

  @override
  String get settingsMagnifier => 'Magnifier';

  @override
  String get settingsMagnifierBody =>
      'A close-up under your finger when you press and hold, for small buttons and text.';

  @override
  String get sessionMinimap => 'Desktop overview; drag to move around';

  @override
  String get statsTitle => 'Performance';

  @override
  String get statsShow => 'Show Performance';

  @override
  String get statsHide => 'Hide Performance';

  @override
  String get statsFps => 'FPS';

  @override
  String get statsBandwidth => 'Bandwidth';

  @override
  String get statsLatency => 'Round Trip';

  @override
  String get commonShare => 'Share';

  @override
  String get linkUnreadable => 'Periscope couldn\'t read that link.';

  @override
  String get widgetEmpty => 'Add a host in Periscope to see it here.';

  @override
  String get settingsWakeSummary =>
      'Your router, waking before connecting, tile and widget';

  @override
  String get settingsWakeRouterFooter =>
      'Each machine wakes through the router on its network, VLANs included, unless its own Wake Through says otherwise. Machines on none of the listed networks use the first router.';

  @override
  String get settingsWaking => 'Waking';

  @override
  String get settingsWakeShortcuts => 'From Outside the App';

  @override
  String get settingsWidgetHint =>
      'There\'s also a home screen widget: long-press your home screen, choose Widgets, then Periscope.';

  @override
  String get diagnosticsTools => 'Tools';

  @override
  String get settingsStatsBody =>
      'Frame rate, bandwidth, round trip and codec over every remote desktop.';

  @override
  String get settingsFollowCursorBody =>
      'On a computer with several monitors, show the one its pointer moves to.';

  @override
  String get settingsFollowFocusBody =>
      'On a computer with several monitors, show the one with the window in use.';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get settingsSearchNone => 'No settings match.';

  @override
  String get settingsKeywordsAppearance =>
      'theme dark light mode night oled amoled black color colour accent font zoom size density spacing grid list compact cards thumbnails previews groups folders sections view sidebar navigation recent animation motion';

  @override
  String get settingsKeywordsConnections =>
      'ping reachable online check probe reconnect background notification disconnect';

  @override
  String get settingsKeywordsWake =>
      'wol magic packet router routers relay vlan network networks subnet tile quick settings widget home screen sleep';

  @override
  String get settingsKeywordsDesktop =>
      'rdp vnc scale fit fill resolution quality bandwidth codec fps latency performance stats sound audio clipboard copy paste folder drive files send save downloads destination drag drop microphone full screen immersive screen on';

  @override
  String get settingsKeywordsInput =>
      'touch trackpad mouse pointer cursor speed magnifier loupe scroll keys keyboard esc ctrl layout language azerty qwertz shortcuts hotkeys';

  @override
  String get settingsKeywordsTerminal =>
      'ssh snippets commands colors theme font size';

  @override
  String get settingsKeywordsSecurity =>
      'pin lock password fingerprint face biometric keys ssh trusted certificates fingerprints keychain secrets';

  @override
  String get settingsKeywordsBackup =>
      'export import restore move phone migrate rdp remmina ardp';

  @override
  String get settingsKeywordsAbout =>
      'version update channel dev stable beta github token automatic logs diagnostics licenses open source engine rust input log traceapps';

  @override
  String get settingsKeywordsSupport =>
      'support donate donation ko-fi sponsor github sponsors fund star bug report translate';

  @override
  String get hostsType => 'Kind';

  @override
  String get settingsHardwareDecode => 'Hardware Video Decoding';

  @override
  String get settingsHardwareDecodeBody =>
      'Decode video on this device\'s hardware (the graphics card on a computer) for less CPU, battery and heat, falling back if it misbehaves.';

  @override
  String get settingsAccentIndigo => 'Indigo';

  @override
  String get settingsAccentMint => 'Mint';

  @override
  String get settingsAccentBlue => 'Blue';

  @override
  String get settingsAccentRed => 'Red';

  @override
  String get settingsAccentPurple => 'Purple';

  @override
  String get settingsAccentOrange => 'Orange';

  @override
  String get settingsAccentTeal => 'Teal';

  @override
  String get settingsAccentPink => 'Pink';

  @override
  String get settingsAccentYellow => 'Yellow';

  @override
  String get settingsAccentLime => 'Lime';

  @override
  String get settingsAccentRose => 'Rose';

  @override
  String get settingsAccentCyan => 'Cyan';

  @override
  String get settingsHex => 'Hex';

  @override
  String get settingsRgb => 'RGB';

  @override
  String get settingsAccentGraphite => 'Graphite';

  @override
  String get terminalFind => 'Find in Terminal';

  @override
  String get terminalFindHint => 'Find';

  @override
  String terminalFindCount(int current, int total) {
    return '$current of $total';
  }

  @override
  String get terminalFindNone => 'No Matches';

  @override
  String get terminalFindMatchCase => 'Match Case';

  @override
  String get terminalFindOlder => 'Older Match';

  @override
  String get terminalFindNewer => 'Newer Match';

  @override
  String get terminalFindClose => 'Close Find';

  @override
  String sshAgentUsed(String host, String key) {
    return '$host signed in onward with your key $key.';
  }

  @override
  String get editorForwardAgent => 'Forward SSH Agent';

  @override
  String get editorForwardAgentBody =>
      'Lets programs on this machine (git, ssh to the next one) sign in with your Periscope keys without the keys being copied there. Only for machines you trust: while you\'re connected, anyone with admin rights there can use them.';

  @override
  String get importSshConfig => 'Import from SSH Config';

  @override
  String get importSshConfigBody =>
      'The hosts in ~/.ssh/config on this computer, with the keys they sign in with.';

  @override
  String importKey(String files) {
    return 'Key: $files';
  }

  @override
  String importForwards(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count port forwards',
      one: '1 port forward',
    );
    return '$_temp0';
  }

  @override
  String get importAgent => 'Forwards the SSH agent';

  @override
  String importUnsupported(String what) {
    return 'Not carried over: $what';
  }

  @override
  String get importKeys => 'Import Their Keys Too';

  @override
  String get importKeysElsewhere =>
      'Their keys are on the computer the config came from. Import them under Settings > Security > SSH Keys.';

  @override
  String importKeyUnlock(String name) {
    return '$name has a passphrase. Enter it once and the keychain keeps the key from then on.';
  }

  @override
  String sessionSystemKeysTaken(String host) {
    return 'Alt+Tab and the Windows key now go to $host. Ctrl+Alt+Home gives them back to this computer.';
  }

  @override
  String get sessionSystemKeysReturned =>
      'System keys stay on this computer. Click the remote desktop, or press Esc on the toolbar, to send them there again.';

  @override
  String get settingsSystemKeys => 'System Keys';

  @override
  String get settingsSystemKeysBody =>
      'Where Alt+Tab and the Windows key go. Ctrl+Alt+Home gives them back; Ctrl+Alt+End sends Ctrl+Alt+Del.';

  @override
  String get settingsSystemKeysFullScreen => 'Remote in Full Screen';

  @override
  String get settingsSystemKeysAlways => 'Always Remote';

  @override
  String get settingsSystemKeysNever => 'This Computer';

  @override
  String get windowMinimize => 'Minimize';

  @override
  String get windowMaximize => 'Maximize';

  @override
  String get windowRestore => 'Restore';

  @override
  String get windowClose => 'Close';

  @override
  String fileDropSend(String host) {
    return 'Drop to send to $host';
  }

  @override
  String get fileDropHint =>
      'They\'re pasted where you drop them, in the folder or on the desktop';

  @override
  String get fileDropToDownloads => 'They go to its Downloads folder';

  @override
  String fileClipTooBig(String host) {
    return 'Those files are too big to copy to $host. Drag them onto it, or use Send Files.';
  }

  @override
  String fileClipSendingTo(int count, String host) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sending $count files to $host…',
      one: 'Sending 1 file to $host…',
    );
    return '$_temp0';
  }

  @override
  String get fileDropUnsupported => 'This server can\'t take files';

  @override
  String get settingsSupport => 'Support';

  @override
  String get settingsSupportSubtitle =>
      'Ko-fi, GitHub Sponsors, and free ways to help';

  @override
  String get settingsSponsor => 'GitHub Sponsors';

  @override
  String get supportLead =>
      'Periscope is free and always will be. Support is optional and never unlocks anything.';

  @override
  String get supportOtherWays => 'Other Ways to Help';

  @override
  String get supportStar => 'Star on GitHub';

  @override
  String get supportStarSubtitle =>
      'Stars are how open source projects get found.';

  @override
  String get supportReportBug => 'Report a Bug';

  @override
  String get supportReportBugSubtitle =>
      'A clear report fixes it for everyone who hits the same thing.';

  @override
  String get supportTranslate => 'Help Translate';

  @override
  String get supportTranslateSubtitle =>
      'Make Periscope usable in your language.';

  @override
  String get settingsWakeRouters => 'Wake Routers';

  @override
  String get settingsWakeRoutersInAccount =>
      'Kept with your account, under Account > Your Data.';

  @override
  String get wakeRouterAdd => 'Add Router';

  @override
  String get wakeRouterAddTitle => 'Add a Router';

  @override
  String get wakeRouterAddNew => 'A New SSH Host';

  @override
  String wakeRouterDefault(String name) {
    return '$name (default)';
  }

  @override
  String wakeRouterGuessed(String networks) {
    return '$networks, from its address. Detect Networks reads them from the router.';
  }

  @override
  String get wakeRouterDetect => 'Detect Networks';

  @override
  String get wakeRouterEditNetworks => 'Edit Networks';

  @override
  String get wakeRouterMakeDefault => 'Make Default';

  @override
  String wakeRouterNetworksTitle(String name) {
    return 'Networks $name Serves';
  }

  @override
  String get wakeRouterNetworksHelp =>
      'One per line, like 192.168.1.0/24. Leave it empty to read them from the router again.';

  @override
  String get wakeRouterNetworksInvalid =>
      'Each line needs a network like 192.168.1.0/24.';

  @override
  String wakeRouterNetworksFound(String name, String networks) {
    return '$name serves $networks';
  }

  @override
  String wakeRouterNoNetworks(String name) {
    return 'Couldn\'t read $name\'s networks. It keeps the ones it had.';
  }

  @override
  String wakeRouterReading(String name) {
    return 'Reading $name\'s networks…';
  }

  @override
  String get sessionDetails => 'Details';

  @override
  String get sessionHideDetails => 'Hide Details';

  @override
  String sessionCouldNotConnectTitle(String host) {
    return 'Couldn\'t Connect to $host';
  }

  @override
  String get commonTryAgain => 'Try Again';

  @override
  String get editorOverridesNone => 'It follows Settings in everything.';

  @override
  String get editorCustomizeForHost => 'Customize for This Host';

  @override
  String get editorOverrideReset => 'Use the App Default';

  @override
  String get shortcutsTitle => 'Keyboard Shortcuts';

  @override
  String get shortcutsApp => 'Periscope';

  @override
  String get shortcutsSearch => 'Search hosts, or type an address';

  @override
  String get shortcutsCommandBar =>
      'Find a computer, a page or something to do';

  @override
  String get commandBarHint =>
      'A name or an address, or wake, files, page, share';

  @override
  String get commandBarNothing =>
      'Nothing matches that. Try a name, an address or a tag.';

  @override
  String get commandBarRecent => 'Recent';

  @override
  String get commandBarComputers => 'Computers';

  @override
  String get commandBarGoTo => 'Go To';

  @override
  String get commandBarKeys => 'Arrows to choose, Enter to go, Esc to close';

  @override
  String commandConnect(String name) {
    return 'Connect to $name';
  }

  @override
  String commandWake(String name) {
    return 'Wake $name';
  }

  @override
  String commandFiles(String name) {
    return 'Files on $name';
  }

  @override
  String commandPage(String name) {
    return 'Open $name\'s Page';
  }

  @override
  String commandShare(String name) {
    return 'Share $name';
  }

  @override
  String commandAddHost(String address) {
    return 'Add $address as a Host';
  }

  @override
  String get shortcutsConnectFirst =>
      'In the search, connect to the first match';

  @override
  String get shortcutsAddHost => 'Add a host';

  @override
  String get shortcutsSections => 'Computers, Sessions, Files';

  @override
  String get shortcutsSettings => 'Settings';

  @override
  String get shortcutsThisList => 'This list';

  @override
  String get shortcutsRemoteDesktop => 'Remote Desktop';

  @override
  String get shortcutsFullScreen => 'Full screen';

  @override
  String get shortcutsGiveBackKeys => 'Give Alt+Tab and the Windows key back';

  @override
  String get shortcutsCtrlAltDel => 'Send Ctrl+Alt+Del';

  @override
  String get shortcutsTerminal => 'Terminal';

  @override
  String get shortcutsFind => 'Find';

  @override
  String get shortcutsFindNext => 'Older / newer match';

  @override
  String get settingsShortcutsBody =>
      'Ctrl+K to search and connect, Ctrl+N to add a host, and more. Ctrl+/ shows them anywhere.';

  @override
  String sshJumpLoop(String host) {
    return 'Connecting through $host comes back around to where it started. Check the hosts\' Connect Through.';
  }

  @override
  String get sshJumpFailed =>
      'Couldn\'t reach the host this one connects through.';

  @override
  String importThrough(String host) {
    return 'Connects through $host';
  }

  @override
  String get sshSignIn => 'Sign In';

  @override
  String sshSignInTo(String host) {
    return 'Sign In to $host';
  }

  @override
  String get fileDropRefused => 'the remote didn\'t take them';

  @override
  String get settingsListDense => 'Compact';

  @override
  String get settingsShowGroups => 'Show Groups';

  @override
  String get settingsShowGroupsBody =>
      'Hosts in their groups, one section each. Off, one list.';

  @override
  String get hostsView => 'View';

  @override
  String get settingsKeyboard => 'Keyboard';

  @override
  String get navCollapse => 'Collapse Sidebar';

  @override
  String get navExpand => 'Expand Sidebar';

  @override
  String get navSkipToContent => 'Skip to Content';

  @override
  String get navFavorites => 'Favorites';

  @override
  String get navRecent => 'Recent';

  @override
  String get shortcutsSidebar => 'Open or close the sidebar';

  @override
  String get statusWaking => 'Waking…';

  @override
  String hostsAwake(String host) {
    return '$host is awake';
  }

  @override
  String hostsNotAwake(String host) {
    return '$host hasn\'t answered yet. It may still be starting, or the wake didn\'t reach it.';
  }

  @override
  String get hostsWakeAgain => 'Wake Again';

  @override
  String get settingsSidebarRecent => 'Recent Hosts';

  @override
  String get settingsSidebarRecentBody =>
      'The open sidebar lists the last few hosts you connected to.';

  @override
  String get settingsNavigation => 'Navigation';

  @override
  String get settingsSidebar => 'Sidebar';

  @override
  String get settingsSidebarBody =>
      'On a computer or an unfolded foldable. Its button, or Ctrl+B, switches it too.';

  @override
  String get settingsSidebarSlim => 'Slim';

  @override
  String get settingsSidebarOpen => 'Open';

  @override
  String get editorVncPasswordHelper =>
      'The server\'s VNC password. On KDE, the unattended access password in Desktop Sharing.';

  @override
  String get editorVncUsername => 'Username (Optional)';

  @override
  String get sessionInfoVncAnonymousTls =>
      'Encrypted (TLS). The server has no certificate, so its identity isn\'t checked.';

  @override
  String get sessionViewOnly => 'View Only';

  @override
  String get sessionTakeControl => 'Take Control';

  @override
  String get sessionMute => 'Mute';

  @override
  String get sessionGameMode => 'Game Mode';

  @override
  String get sessionBlockInput => 'Block Keyboard and Mouse';

  @override
  String get sessionLockOnLeave => 'Lock on Disconnect';

  @override
  String get sessionLockOnLeaveOn => 'This computer locks when you disconnect.';

  @override
  String get sessionLockOnLeaveOff =>
      'This computer won\'t lock when you disconnect.';

  @override
  String get computerLockOnLeaveBody =>
      'Locks the computer when the last person controlling it disconnects, so nobody at it finds their session open. Each session can change it from its menu.';

  @override
  String evLockOnDisconnectOn(String who, String pc) {
    return '$who turned on Lock on Disconnect for $pc';
  }

  @override
  String evLockOnDisconnectOff(String who, String pc) {
    return '$who turned off Lock on Disconnect for $pc';
  }

  @override
  String evComputerLocked(String pc, String viewer) {
    return '$pc was locked as $viewer disconnected';
  }

  @override
  String evComputerLockedDropped(String pc, String viewer) {
    return '$pc was locked: $viewer\'s connection dropped and didn\'t come back';
  }

  @override
  String evComputerLockedEnded(String pc, String viewer) {
    return '$pc was locked as $viewer\'s session was ended';
  }

  @override
  String evComputerLockFailed(String pc, String viewer, String why) {
    return '$pc couldn\'t be locked as $viewer disconnected: $why';
  }

  @override
  String get evDryRun => ' (a trial: nothing was locked)';

  @override
  String get sessionUnblockInput => 'Unblock Keyboard and Mouse';

  @override
  String get sessionInputBlocked =>
      'The computer\'s keyboard and mouse are blocked. Ctrl+Alt+Del there takes them back.';

  @override
  String get sessionInputUnblocked =>
      'The computer\'s keyboard and mouse work again.';

  @override
  String get sessionInputTakenBack =>
      'Someone at the computer took back its keyboard and mouse with Ctrl+Alt+Del.';

  @override
  String get sessionPrivacyMode => 'Privacy Mode';

  @override
  String get privacyChip => 'Private';

  @override
  String privacyChipTip(String host) {
    return 'Privacy Mode is on: $host\'s screens are hidden while you work. Turn it off here.';
  }

  @override
  String get sessionPortForwarding => 'Port Forwarding';

  @override
  String forwardIntro(String host) {
    return 'Reach a service on $host from this device: a web page on its localhost, a database, another computer\'s remote desktop. Each port here is on this device only.';
  }

  @override
  String get forwardEmpty => 'No ports forwarded yet.';

  @override
  String get forwardAdd => 'Add Forward';

  @override
  String get forwardStart => 'Start Forwarding';

  @override
  String get forwardRemoteHost => 'Remote Host';

  @override
  String get forwardThisComputer => 'This Computer';

  @override
  String get forwardOtherComputer => 'Another Computer';

  @override
  String forwardOtherHint(String host) {
    return 'A name or address, as $host reaches it';
  }

  @override
  String get forwardRemotePort => 'Remote Port';

  @override
  String get forwardLocalPort => 'Local Port';

  @override
  String get forwardLocalPortHint =>
      'The same as the remote port, or the next free one';

  @override
  String get forwardPortInvalid => 'A port from 1 to 65535.';

  @override
  String get forwardListening => 'Listening';

  @override
  String get forwardStop => 'Stop';

  @override
  String get forwardDismiss => 'Dismiss';

  @override
  String get forwardOpenInBrowser => 'Open in Browser';

  @override
  String get forwardCopied => 'Address copied.';

  @override
  String get forwardRecent => 'Recent';

  @override
  String forwardWhyOff(String host) {
    return 'Port Forwarding is turned off on $host. Someone there can turn on Allow Port Forwarding in Periscope Agent\'s settings.';
  }

  @override
  String get forwardWhyRights =>
      'Only the computer\'s owner or an admin can forward ports.';

  @override
  String get forwardWhyHelp =>
      'Port Forwarding isn\'t available while helping someone.';

  @override
  String forwardWhyOthers(String host) {
    return 'Forwarding to other computers is off on $host. Someone there can turn on Allow Forwarding to Other Computers in Periscope Agent\'s settings.';
  }

  @override
  String get forwardWhyBlocked => 'That address can\'t be forwarded to.';

  @override
  String forwardWhyUnknown(String host) {
    return '$host couldn\'t find that name.';
  }

  @override
  String get forwardWhyRefused => 'Nothing answered there.';

  @override
  String forwardWhyUpdate(String host) {
    return 'Update the agent on $host for port forwarding.';
  }

  @override
  String get forwardWhyEnded => 'The session ended.';

  @override
  String forwardWhyInUse(int port) {
    return 'Port $port is in use on this device. Choose another.';
  }

  @override
  String forwardWhyUnanswered(String host) {
    return '$host didn\'t answer.';
  }

  @override
  String forwardWhyLimit(String host) {
    return 'That\'s as much as $host forwards for you at once. Stop a forward, or wait a minute, and try again.';
  }

  @override
  String get forwardAppOnly =>
      'Port Forwarding is in the Periscope app: a browser can\'t open a port on this device.';

  @override
  String get privacyConfirmTitle => 'Turn On Privacy Mode?';

  @override
  String privacyConfirmBody(String host, String name) {
    return '$host\'s screens will say \"$name is working on this computer\" while you see the desktop as usual, and its keyboard, mouse and sound are held. If you leave with it on, $host locks first. Ctrl+Alt+Del at the computer ends it at once, and locks.';
  }

  @override
  String get privacyConfirmOk => 'Turn On';

  @override
  String privacyOn(String host) {
    return 'Privacy Mode is on. $host\'s screens are hidden, and its keyboard, mouse and sound are held.';
  }

  @override
  String privacyOff(String host) {
    return 'Privacy Mode is off. $host\'s screens show what you do again.';
  }

  @override
  String get privacyEndedThere => 'They ended Privacy Mode at the computer.';

  @override
  String privacyEndedAway(String host) {
    return 'Privacy Mode ended while you were away, and $host locked.';
  }

  @override
  String get privacyShowing => 'Their screen shows while Windows asks.';

  @override
  String get privacyWhyWindows =>
      'Privacy Mode needs Windows 10 (version 2004) or later.';

  @override
  String privacyWhyService(String host) {
    return 'Privacy Mode needs Periscope Agent installed for everyone (as a service) on $host.';
  }

  @override
  String get privacyWhyLinux =>
      'Privacy Mode isn\'t available on Linux: X11 can\'t leave a window out of the picture.';

  @override
  String privacyWhyOther(String host) {
    return 'Privacy Mode isn\'t available on $host.';
  }

  @override
  String get privacyWhyOff =>
      'An admin turned off Privacy Mode on this server.';

  @override
  String get privacyWhyRights =>
      'Only the computer\'s owner or an admin can use Privacy Mode.';

  @override
  String privacyWhyLayer(String host) {
    return 'Privacy Mode couldn\'t cover $host\'s screens.';
  }

  @override
  String privacyWhyInput(String host) {
    return 'Privacy Mode couldn\'t hold $host\'s keyboard and mouse.';
  }

  @override
  String privacyWhyUpdate(String host) {
    return 'Update the agent on $host for Privacy Mode.';
  }

  @override
  String get privacyWhyControl =>
      'Only whoever\'s in control can turn on Privacy Mode.';

  @override
  String get noteLeave => 'Leave a Note';

  @override
  String noteDialogBody(String host) {
    return 'Whoever uses $host sees it on a card once nobody\'s connected, and dismisses it with Got It.';
  }

  @override
  String get noteHint =>
      'Your printer driver is updated. Restart when convenient.';

  @override
  String get noteSend => 'Leave Note';

  @override
  String noteCounter(int count, int most) {
    return '$count / $most';
  }

  @override
  String noteTooLong(int most) {
    return 'A note can be up to $most characters.';
  }

  @override
  String noteLeft(String host) {
    return 'Note left for $host. It shows once nobody\'s connected.';
  }

  @override
  String noteLeftOffline(String host) {
    return 'Note left for $host. It shows when $host is back online.';
  }

  @override
  String get noteFailed => 'Couldn\'t leave the note.';

  @override
  String noteUpdateAgent(String host) {
    return 'Update the agent on $host for notes.';
  }

  @override
  String noteCantShow(String host) {
    return '$host can\'t show notes: its agent has no desktop to show them on.';
  }

  @override
  String get notesLeftTitle => 'Notes Left';

  @override
  String get notesLeftFailed => 'Couldn\'t load the notes.';

  @override
  String noteWaiting(String host) {
    return 'Waiting for $host';
  }

  @override
  String noteDelivered(String when) {
    return 'Delivered, $when';
  }

  @override
  String noteRead(String when) {
    return 'Read, $when';
  }

  @override
  String noteFromYou(String when) {
    return 'You, $when';
  }

  @override
  String noteFrom(String name, String when) {
    return '$name, $when';
  }

  @override
  String get noteDeleteTitle => 'Delete Note?';

  @override
  String noteDeleteBody(String host) {
    return 'It\'s taken off $host too, even if it\'s showing there now.';
  }

  @override
  String get noteDeleted => 'Note deleted.';

  @override
  String get noteDeleteFailed => 'Couldn\'t delete the note.';

  @override
  String evNoteLeft(String who, String pc) {
    return '$who left a note for $pc';
  }

  @override
  String evNoteRead(String pc) {
    return '$pc: note read';
  }

  @override
  String get sessionGameModeOn =>
      'Game Mode: smooth motion first, and the least delay.';

  @override
  String get sessionGameModeOff => 'Game Mode off.';

  @override
  String get sessionPenPressure => 'Pen Pressure';

  @override
  String get sessionPenPressureOn =>
      'Pen Pressure on: your pen draws with pressure and tilt.';

  @override
  String get sessionPenPressureOff =>
      'Pen Pressure off: your pen works as a mouse.';

  @override
  String penWhyUpdate(String host) {
    return 'Update the agent on $host for Pen Pressure.';
  }

  @override
  String penWhyUinput(String host) {
    return 'Pen Pressure on $host needs the agent installed for everyone, or access to /dev/uinput.';
  }

  @override
  String get penWhyWindows =>
      'Pen Pressure needs Windows 10 (version 1809) or later.';

  @override
  String penWhyOther(String host) {
    return 'Pen Pressure isn\'t available on $host.';
  }

  @override
  String get sessionRemotePrinting => 'Remote Printing';

  @override
  String sessionRemotePrintingOn(String host) {
    return 'Remote Printing on: what\'s printed to the Periscope printer on $host comes here.';
  }

  @override
  String sessionRemotePrintingOff(String host) {
    return 'Remote Printing off: printouts on $host don\'t come here.';
  }

  @override
  String printWhyUpdate(String host) {
    return 'Update the agent on $host for Remote Printing.';
  }

  @override
  String printWhyOff(String host) {
    return 'Allow Remote Printing is off at $host. It\'s turned on in its agent\'s settings.';
  }

  @override
  String printWhySetup(String host) {
    return 'The Periscope printer isn\'t set up on $host. Someone there can set it up in Periscope Agent\'s settings.';
  }

  @override
  String printWhyCups(String host) {
    return 'Remote Printing needs CUPS, the printing system, on $host.';
  }

  @override
  String printWhyService(String host) {
    return 'Remote Printing needs the agent on $host installed as a service.';
  }

  @override
  String printWhyOther(String host) {
    return 'Remote Printing isn\'t available on $host.';
  }

  @override
  String printedTitle(String host, String name) {
    return '$host printed $name';
  }

  @override
  String printedPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String printedMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more printouts',
      one: '1 more printout',
    );
    return '$_temp0';
  }

  @override
  String get printedPrint => 'Print';

  @override
  String get printedOpen => 'Open';

  @override
  String get printedSave => 'Save';

  @override
  String get printedPrintOpensTip => 'Opens it in your PDF app, to print it.';

  @override
  String printedTooMany(String name) {
    return '$name wasn\'t kept: too many printouts are waiting. Print, save or close the ones here first.';
  }

  @override
  String printedCouldntPrint(String name, String error) {
    return 'Couldn\'t print $name: $error';
  }

  @override
  String printedCouldntOpen(String name, String error) {
    return 'Couldn\'t open $name: $error';
  }

  @override
  String printedCouldntSave(String name, String error) {
    return 'Couldn\'t save $name: $error';
  }

  @override
  String get sessionChat => 'Chat';

  @override
  String get sessionDraw => 'Draw';

  @override
  String get sessionDrawStop => 'Stop Drawing';

  @override
  String get drawHint => 'Drawing. Your clicks don\'t reach the computer.';

  @override
  String get drawHintTouch => 'Drawing. Your taps don\'t reach the computer.';

  @override
  String get drawHintEsc => 'Esc to stop';

  @override
  String get drawLaser => 'Laser';

  @override
  String get drawPen => 'Pen';

  @override
  String get drawHighlighter => 'Highlighter';

  @override
  String get drawArrow => 'Arrow';

  @override
  String get drawBox => 'Box';

  @override
  String get drawColor => 'Your Color';

  @override
  String get drawColorPick => 'Pick a Color';

  @override
  String get drawUndo => 'Undo';

  @override
  String get drawClear => 'Clear';

  @override
  String get drawKeep => 'Keep';

  @override
  String get drawKeepHint => 'Drawings stay until you turn Keep off.';

  @override
  String drawIsDrawing(String name) {
    return '$name is drawing';
  }

  @override
  String drawPageOnly(String name) {
    return '$name can draw on this page. It shows here only, not over other windows: a browser limit.';
  }

  @override
  String sessionChatWith(String name) {
    return 'Chat with $name';
  }

  @override
  String sessionChatEmpty(String name) {
    return 'Messages go to whoever\'s at $name.';
  }

  @override
  String get sessionChatHint => 'Message';

  @override
  String get sessionChatSend => 'Send';

  @override
  String get sessionChatSending => 'Sending';

  @override
  String get chatSent => 'Sent';

  @override
  String get chatSeen => 'Seen';

  @override
  String chatWaitingFor(String name) {
    return 'Waiting for $name';
  }

  @override
  String get chatWaitingSomeone => 'Waiting for someone to join';

  @override
  String chatTyping(String name) {
    return '$name is typing';
  }

  @override
  String chatMessageTo(String name) {
    return 'Message $name';
  }

  @override
  String chatReplyTo(String name) {
    return 'Reply to $name';
  }

  @override
  String chatNewMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
    );
    return '$_temp0';
  }

  @override
  String get chatCopy => 'Copy Text';

  @override
  String get chatCopied => 'Copied.';

  @override
  String chatPreview(String name) {
    return 'Message from $name';
  }

  @override
  String get sessionChatYou => 'You';

  @override
  String get sessionChatClose => 'Close Chat';

  @override
  String get sessionChatOpen => 'Open';

  @override
  String sessionChatMessage(String name, String text) {
    return '$name: $text';
  }

  @override
  String get sessionCaptureMouse => 'Capture Mouse';

  @override
  String get sessionReleaseMouse => 'Release Mouse';

  @override
  String get sessionMouseCaptured =>
      'Mouse captured. Press Ctrl+Alt+Shift+Z to let it go.';

  @override
  String get sessionNoMouse => 'Connect a mouse to capture it.';

  @override
  String sessionControllerConnected(String computer) {
    return 'Controller connected: it plays on $computer';
  }

  @override
  String sessionControllerNeedsDriver(String computer) {
    return '$computer can\'t take controllers until controller support (the ViGEmBus driver) is installed there: its page on the server has Install Controller Support';
  }

  @override
  String sessionControllerUnsupported(String computer) {
    return '$computer can\'t take controllers: its agent can\'t make them there';
  }

  @override
  String sessionControllerViewOnly(String computer) {
    return 'Controller connected: it doesn\'t play on $computer while you only watch';
  }

  @override
  String get sessionMouseWayland =>
      'This desktop doesn\'t let apps capture the mouse (it has no Wayland pointer lock).';

  @override
  String get sessionMouseRefused =>
      'Couldn\'t capture the mouse. Another app may be holding it.';

  @override
  String get sessionUnmute => 'Unmute';

  @override
  String agentAuthTitle(String host) {
    return 'Connect to $host';
  }

  @override
  String get agentAuthPair => 'Pair This Device';

  @override
  String get agentAuthPairBody =>
      'Type the code the computer shows. After that, this device connects on its own.';

  @override
  String get agentAuthPairCode => 'Code';

  @override
  String get agentAuthPairEnter =>
      'Type the code shown on the computer. It works for a minute.';

  @override
  String get agentAuthWrongPairCode =>
      'That doesn\'t match the code on the computer.';

  @override
  String get agentAuthOnce => 'Just This Once';

  @override
  String get agentAuthOnceBody =>
      'Someone at the computer allows this connection only.';

  @override
  String get agentAuthPassword => 'Password';

  @override
  String get agentAuthPasswordBody =>
      'The password set on the computer. Nobody needs to be there.';

  @override
  String get agentAuthCode => 'One-Time Code';

  @override
  String get agentAuthCodeBody =>
      'A code shown on the computer, good for one connection.';

  @override
  String get agentAuthRemember => 'Pair This Device';

  @override
  String get agentAuthRememberBody =>
      'Connect without the password from now on.';

  @override
  String get agentAuthConnect => 'Connect';

  @override
  String get agentAuthWaiting =>
      'Waiting for someone at the computer to allow it.';

  @override
  String get agentAuthCheckCode =>
      'Allow it only if the computer shows this code:';

  @override
  String get agentAuthWrongPassword => 'That password isn\'t right.';

  @override
  String get agentAuthWrongCode => 'That code isn\'t right, or it has run out.';

  @override
  String agentAuthDenied(String host) {
    return '$host didn\'t let this device in. Someone there said no, or didn\'t answer in time.';
  }

  @override
  String agentReplaced(String host) {
    return 'Another device connected to $host.';
  }

  @override
  String sessionInUseTitle(String host) {
    return '$host Is In Use';
  }

  @override
  String sessionInUseBody(String who, String host) {
    return '$who is connected to $host. Connecting here ends their session.';
  }

  @override
  String sessionOpenHereTitle(String host) {
    return '$host Is Already Open';
  }

  @override
  String sessionOpenHereBody(String host) {
    return '$host is already open in another session on this device. Connecting here ends that session.';
  }

  @override
  String get sessionConnectAnyway => 'Connect Anyway';

  @override
  String sessionInUseNow(String who, String host) {
    return '$who is connected to $host.';
  }

  @override
  String sessionOpenHereNow(String host) {
    return '$host is open in another session on this device.';
  }

  @override
  String sessionInUseWait(String who, String host) {
    return '$who is connected to $host, and can do more there than you can, so you can\'t take over. You\'re connected once they leave.';
  }

  @override
  String get sessionUnanswered =>
      'Nobody answered in time, so you weren\'t connected.';

  @override
  String get sessionConnectHere => 'Connect Here';

  @override
  String agentNoScreen(String host) {
    return '$host couldn\'t share its screen.';
  }

  @override
  String get sessionViewOnlyOn =>
      'View only: your mouse, keyboard and clipboard stay on this device.';

  @override
  String get sessionViewOnlyOff =>
      'Your mouse, keyboard and clipboard reach the remote again.';

  @override
  String get sessionViewOnlyBadge => 'View Only (Select to Take Control)';

  @override
  String get editorViewOnly => 'View Only';

  @override
  String get editorViewOnlyBody =>
      'Watch the screen without sending your mouse, keyboard or clipboard. Switch it any time from the session\'s menu.';

  @override
  String get editorResolutionServer => 'Server\'s Own Size';

  @override
  String get editorResolutionServerBody =>
      'The desktop stays the size the server has; the window scales it to fit.';

  @override
  String get editorResolutionMatchVncBody =>
      'Where the server allows it (a virtual desktop, such as TigerVNC\'s), the desktop is sized to this window and follows it. A real screen keeps its own size.';

  @override
  String get editorResolutionFixedVncBody =>
      'Asked for this size where the server allows it (a virtual desktop); the window scales it to fit.';

  @override
  String get editorWallpaper => 'Wallpaper';

  @override
  String get editorAnimations => 'Animations';

  @override
  String get editorVisualStyles => 'Visual Styles';

  @override
  String get editorFontSmoothing => 'Font Smoothing';

  @override
  String get editorDesktopEffects => 'Desktop Effects';

  @override
  String get editorEffectByQuality => 'Set by Quality';

  @override
  String get sessionInfoDesktopName => 'Desktop';

  @override
  String get editorAllMonitors => 'Use All Monitors';

  @override
  String get editorAllMonitorsBody =>
      'Spread the session across every monitor here, one remote screen each, as Windows\' own Remote Desktop client does. F11 gives the window back.';

  @override
  String get sessionPictureInPicture => 'Picture-in-Picture';

  @override
  String get sessionBackToFullSize => 'Back to Full Size';

  @override
  String get settingsPictureInPicture => 'Picture-in-Picture';

  @override
  String get settingsPictureInPictureBody =>
      'Leaving the app during a session shrinks it into a small window that stays on screen, to watch while you do something else.';

  @override
  String serverAnswered(int code) {
    return 'The server answered $code.';
  }

  @override
  String get serverNoAnswer => 'The server didn\'t answer.';

  @override
  String serverUnreachable(String error) {
    return 'Couldn\'t reach the server: $error';
  }

  @override
  String get serverBadAddress => 'That isn\'t a server address.';

  @override
  String get serverPlainHttp =>
      'Not encrypted: your password and everything after it can be read on the way to this server. Use https:// unless it\'s on your own network.';

  @override
  String get serverCertUntrusted =>
      'This device doesn\'t trust the server\'s certificate (it\'s self-signed, expired, or for another name). Give the server a certificate from a public authority (Caddy and most reverse proxies get one from Let\'s Encrypt by themselves), or use its http:// address on your own network.';

  @override
  String get serverNotHttps =>
      'The server didn\'t answer over HTTPS. If it isn\'t set up for HTTPS, start its address with http://.';

  @override
  String get serverNotPeriscope =>
      'That doesn\'t look like a Periscope Server.';

  @override
  String get serverTooOld =>
      'The server doesn\'t have this yet. Update Periscope Server, then try again.';

  @override
  String get serverSignedOut =>
      'Signed out on the server. Sign in again in Settings.';

  @override
  String serverInUseBy(String name) {
    return 'In use by $name';
  }

  @override
  String get serverFooter =>
      'A Periscope Server keeps your computers in one place, and connects you to them from anywhere, even when you\'re not on the same network.';

  @override
  String get serverNotSignedIn => 'Not Signed In';

  @override
  String get serverNotSignedInBody =>
      'Sign in to your Periscope Server to see its computers here, connect from anywhere and keep your hosts and settings in step on every device.';

  @override
  String get serverSignIn => 'Sign In';

  @override
  String get serverSignOut => 'Sign Out';

  @override
  String get serverSignOutTitle => 'Sign Out?';

  @override
  String serverSignOutBody(String server) {
    return 'Its computers leave your list here until you sign in again. Nothing changes on $server.';
  }

  @override
  String serverAccountOn(String username, String server) {
    return '$username on $server';
  }

  @override
  String get serverOpenInBrowser => 'Open Web Console';

  @override
  String get serverOpenInBrowserBody =>
      'Add computers and choose who can reach them, in your browser';

  @override
  String get serverSignInTitle => 'Sign In to a Server';

  @override
  String get serverTwoStepTitle => 'Two-Step Verification';

  @override
  String get serverTwoStepBody =>
      'Enter the 6-digit code from your authenticator app.';

  @override
  String get serverTwoStepRecoveryBody =>
      'Enter one of the recovery codes you kept when you turned this on. Each works once.';

  @override
  String get serverTwoStepCode => 'Code';

  @override
  String get serverRecoveryCode => 'Recovery Code';

  @override
  String get serverUseRecoveryCode => 'Use a Recovery Code';

  @override
  String get serverUseAuthenticator => 'Use the Authenticator App';

  @override
  String get serverVerify => 'Verify';

  @override
  String get serverSignInBody =>
      'Your Periscope Server\'s address, and your account there.';

  @override
  String serverSsoContinue(String provider) {
    return 'Continue with $provider';
  }

  @override
  String get serverSsoWaiting =>
      'Finish signing in in your browser, then come back here.';

  @override
  String get serverSsoOr => 'or';

  @override
  String get serverSsoNoBrowser => 'Couldn\'t open the browser.';

  @override
  String get serverSsoTimedOut => 'Single sign-on ran out of time. Try again.';

  @override
  String get serverSsoFailed => 'Single sign-on didn\'t finish. Try again.';

  @override
  String get serverSsoCanceled => 'Single sign-on was canceled.';

  @override
  String get serverSsoPageDone => 'You\'re signed in';

  @override
  String get serverSsoPageDoneBody =>
      'You can close this tab and go back to Periscope.';

  @override
  String get serverSsoPageFailed => 'Couldn\'t sign you in';

  @override
  String get serverSsoPageFailedBody => 'Go back to Periscope to see why.';

  @override
  String get serverForgotPassword => 'Forgot Password?';

  @override
  String get serverForgotTitle => 'Reset Your Password';

  @override
  String get serverForgotBody =>
      'Enter your username or email address. If there\'s an account with an email address, the server sends a link.';

  @override
  String get serverForgotWho => 'Username or Email';

  @override
  String get serverForgotSend => 'Send Link';

  @override
  String get serverResetSent =>
      'If there\'s an account with an email address, a link is on its way.';

  @override
  String get serverAddress => 'Server Address';

  @override
  String get serverUsername => 'Username';

  @override
  String get serverHelpSession => 'Help Session';

  @override
  String get serverHelpSomeone => 'Help Someone';

  @override
  String get serverHelpSomeoneBody =>
      'A link for someone who isn\'t on your server';

  @override
  String get helpTitle => 'Help Someone';

  @override
  String get helpGetCode => 'Get a Code';

  @override
  String helpCodeAsk(String page) {
    return 'Ask them to open $page and type this code:';
  }

  @override
  String get helpCodeHint =>
      'It works once, within the hour. Nothing is installed, and it ends when they close it.';

  @override
  String get helpQrHint =>
      'Or they point their phone\'s camera at this code: it opens the link, with nothing to type.';

  @override
  String get helpOrLink => 'Or Send a Link';

  @override
  String get helpLinkLabel => 'Help Link';

  @override
  String get helpCommandLabel => 'Or the Command';

  @override
  String get helpWaitingOpen => 'Waiting for them to open the page…';

  @override
  String get helpWaitingRun =>
      'They\'ve opened the page. Waiting for them to run it…';

  @override
  String get helpIntro =>
      'For someone who isn\'t on this server: a friend, or a relative. You read them a code to type at this server\'s help page (or send a link), they run what it shows, allow you in when their computer asks, and it\'s over when they close it.';

  @override
  String get helpShare => 'Share';

  @override
  String get helpCopy => 'Copy';

  @override
  String get helpCopied => 'Help link copied';

  @override
  String get helpClose => 'Close';

  @override
  String helpWorksUntil(String until) {
    return 'The code works $until.';
  }

  @override
  String get helpCodeRanOut =>
      'This code has run out. Get a new one to read out.';

  @override
  String get helpNewCode => 'Get a New Code';

  @override
  String get helpCancelCode => 'Cancel Code';

  @override
  String get helpLater => 'Later';

  @override
  String helpReadyTitle(String name) {
    return '$name Is Ready';
  }

  @override
  String helpReadyBody(String name) {
    return '$name is waiting for you. When you connect, their computer asks them to allow you. It\'s in your computers until they close it.';
  }

  @override
  String get helpShareSubject => 'Help with your computer';

  @override
  String helpShareText(String url) {
    return 'Open this on the computer you need help with, and follow the steps: $url';
  }

  @override
  String get manageAccount => 'Account';

  @override
  String get managePeople => 'People';

  @override
  String get manageDeploy => 'Deploy';

  @override
  String get manageActivity => 'Activity';

  @override
  String get manageServerSettings => 'Server';

  @override
  String get manageSaved => 'Saved.';

  @override
  String get manageSave => 'Save';

  @override
  String get manageDone => 'Done';

  @override
  String get manageCopy => 'Copy';

  @override
  String get manageCopied => 'Copied.';

  @override
  String get manageRemove => 'Remove';

  @override
  String get manageChange => 'Change';

  @override
  String get manageAdd => 'Add';

  @override
  String get manageTurnOn => 'Turn On';

  @override
  String get manageTurnOff => 'Turn Off';

  @override
  String get manageNotSet => 'Not set';

  @override
  String manageLoadFailed(String error) {
    return 'Couldn\'t load this: $error';
  }

  @override
  String get manageTryAgain => 'Try Again';

  @override
  String get manageNever => 'Never';

  @override
  String manageNeedsNewerServer(String server) {
    return '$server doesn\'t have this yet: it needs a newer Periscope Server. Update the server, then Try Again.';
  }

  @override
  String get accountName => 'Name';

  @override
  String get accountNameTitle => 'Your Name';

  @override
  String get accountEmail => 'Email';

  @override
  String get accountEmailTitle => 'Your Email';

  @override
  String get accountEmailBody =>
      'Used to reset a forgotten password and to match you to a single sign-on account.';

  @override
  String get accountEmailLabel => 'Email Address';

  @override
  String get accountPassword => 'Password';

  @override
  String get accountPasswordChange => 'Change Password';

  @override
  String get accountPasswordBody =>
      'Changing it signs you out everywhere else.';

  @override
  String get accountPasswordCurrent => 'Current Password';

  @override
  String get accountPasswordNew => 'New Password';

  @override
  String get strengthVeryWeak => 'Very Weak';

  @override
  String get strengthWeak => 'Weak';

  @override
  String get strengthFair => 'Fair';

  @override
  String get strengthStrong => 'Strong';

  @override
  String get strengthVeryStrong => 'Very Strong';

  @override
  String get strengthChecking => 'Checking…';

  @override
  String get strengthRequired => 'This server asks for Strong or better.';

  @override
  String get accountPasswordChanged =>
      'Password changed. Other devices were signed out.';

  @override
  String get accountPasswordNone => 'No password. You sign in with a provider.';

  @override
  String get accountTwoStep => 'Two-Step Verification';

  @override
  String accountTwoStepOn(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'On. $left recovery codes left.',
      one: 'On. 1 recovery code left.',
    );
    return '$_temp0';
  }

  @override
  String get accountTwoStepOff =>
      'Off. Ask for a code from an authenticator app when you sign in.';

  @override
  String get accountTwoStepSetup => 'Set Up Two-Step Verification';

  @override
  String get accountTwoStepScan =>
      'Scan this with an authenticator app, or type the key in. Then enter the 6-digit code it shows.';

  @override
  String get accountTwoStepKey => 'Key';

  @override
  String get accountTwoStepConfirm => 'Turn On';

  @override
  String get accountRecoveryTitle => 'Recovery Codes';

  @override
  String get accountRecoveryBody =>
      'Keep these somewhere safe. Each works once if you lose your authenticator app. They are shown only now.';

  @override
  String get accountRecoveryNew => 'New Recovery Codes';

  @override
  String get accountRecoveryAsk =>
      'Enter your password to make new codes. The old ones stop working.';

  @override
  String get accountTurnOffAsk =>
      'Enter your password to turn off two-step verification.';

  @override
  String get accountPasswordSetTitle => 'Set a Password';

  @override
  String get accountPasswordSetBody =>
      'A password lets you sign in here without your provider too. To keep it yours, it can be set within 10 minutes of signing in with your provider.';

  @override
  String accountPasswordSetAgain(String provider) {
    return 'Sign In Again with $provider';
  }

  @override
  String get accountPasswordSetSave => 'Set Password';

  @override
  String get accountPasswordSetDone => 'Password set.';

  @override
  String get accountPasswordSetOff =>
      'Password sign-in is turned off on this server, so a password can\'t be used to sign in. An admin can turn it on in Server > Sign-In.';

  @override
  String get accountTwoStepNoPassword =>
      'Asked for at password sign-in. You sign in with a provider, which asks for its own: set a password to turn this on.';

  @override
  String get accountTwoStepOffNoPassword =>
      'Turn off two-step verification? You sign in with a provider, so it isn\'t asked for.';

  @override
  String evPasswordSet(String who) {
    return '$who set a password';
  }

  @override
  String evResetLinkOnServer(String person) {
    return 'A password reset link for $person was made on the server itself';
  }

  @override
  String evTwoStepResetOnServer(String person) {
    return 'Two-step verification for $person was turned off on the server itself';
  }

  @override
  String get evPasswordLoginOnServer =>
      'Password sign-in was turned on again on the server itself';

  @override
  String get serverForgotNoEmail =>
      'This server can\'t send email, so ask an admin for a reset link: they make one from your page in People.';

  @override
  String get serverForgotOwner =>
      'The only admin? Whoever runs the server can make one on it with: periscope-server reset-password <username>';

  @override
  String get accountSignIn => 'Sign-In Methods';

  @override
  String accountSignInAdd(String provider) {
    return 'Add $provider';
  }

  @override
  String accountSignInAdded(String provider) {
    return '$provider added.';
  }

  @override
  String get accountSignInRemoved => 'Removed.';

  @override
  String accountSignInRemoveTitle(String provider) {
    return 'Remove $provider?';
  }

  @override
  String get accountSignInRemoveBody =>
      'You won\'t be able to sign in with it any more.';

  @override
  String get accountDevices => 'Signed-In Devices';

  @override
  String get accountSectionData => 'Your Data';

  @override
  String get accountDevicesBody =>
      'Everywhere your account is signed in. Ending one signs that device out the next time it\'s used.';

  @override
  String accountDeviceOn(String client, String system) {
    return '$client on $system';
  }

  @override
  String get accountDeviceUnknown => 'Unknown device';

  @override
  String get accountDeviceThis => 'This Device';

  @override
  String accountDeviceUsed(String when) {
    return 'Last used: $when';
  }

  @override
  String accountDeviceUsedFrom(String when, String address) {
    return 'Last used: $when, from $address';
  }

  @override
  String accountDeviceMade(String when) {
    return 'Signed in: $when';
  }

  @override
  String get accountDeviceEnd => 'End';

  @override
  String get accountDeviceEndAll => 'End All Others';

  @override
  String get accountDeviceEndTitle => 'End This Sign-In?';

  @override
  String accountDeviceEndBody(String device) {
    return '$device is signed out the next time it\'s used, and what it has open ends now: a session to a computer, a web terminal or remote desktop.';
  }

  @override
  String get accountDeviceEndAllTitle => 'End All Other Sign-Ins?';

  @override
  String get accountDeviceEndAllBody =>
      'Every device but this one is signed out the next time it\'s used, and what they have open ends now: sessions to computers, web terminals and remote desktops.';

  @override
  String accountDeviceEnded(String device) {
    return 'Signed out $device.';
  }

  @override
  String accountDevicesEnded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count other devices signed out.',
      one: '1 other device signed out.',
    );
    return '$_temp0';
  }

  @override
  String evDeviceSignedOut(String who, String device) {
    return '$who signed out $device';
  }

  @override
  String evDeviceSignedOutAt(String who, String device, String address) {
    return '$who signed out $device ($address)';
  }

  @override
  String evDevicesSignedOut(String who, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$who signed out $count other devices',
      one: '$who signed out 1 other device',
    );
    return '$_temp0';
  }

  @override
  String evConnect(String from, String pc) {
    return '$from connected to $pc';
  }

  @override
  String evConnectRelay(String from, String pc) {
    return '$from connected to $pc, through the server';
  }

  @override
  String evConnectFailed(String from, String pc, String reason) {
    return '$from couldn\'t connect to $pc: $reason';
  }

  @override
  String evSessionStart(String pc, String viewer) {
    return '$pc in use by $viewer';
  }

  @override
  String evSessionEnd(String viewer, String pc, String time) {
    return '$viewer stopped using $pc, after $time';
  }

  @override
  String evSignIn(String who, String extra) {
    return '$who signed in$extra';
  }

  @override
  String evSignInWith(String sso) {
    return ' with $sso';
  }

  @override
  String get evSignInApp => ' from the app';

  @override
  String get evSignInRecovery => ' with a recovery code';

  @override
  String get evSignInNew => ', a new person';

  @override
  String get evSignInEmail => ', found by email';

  @override
  String evSignInFailedSso(String sso, String username) {
    return '$sso sign-in for “$username” wasn\'t let in: nobody here is linked to it';
  }

  @override
  String evWrongCode(String username) {
    return 'Wrong two-step code for “$username”';
  }

  @override
  String evWrongPassword(String username) {
    return 'Wrong password for “$username”';
  }

  @override
  String evTwoStepOn(String who) {
    return '$who turned on two-step verification';
  }

  @override
  String evTwoStepOff(String who) {
    return '$who turned off two-step verification';
  }

  @override
  String evTwoStepReset(String who, String person) {
    return '$who turned off two-step verification for $person';
  }

  @override
  String evRecoveryCodes(String who) {
    return '$who made new recovery codes';
  }

  @override
  String evSignOut(String who) {
    return '$who signed out';
  }

  @override
  String evPasswordChanged(String who) {
    return '$who changed their password';
  }

  @override
  String evPasswordReset(String who) {
    return '$who set a new password with a reset link';
  }

  @override
  String evResetLinkMade(String who, String person) {
    return '$who made a password reset link for $person';
  }

  @override
  String evDeviceLeft(String pc) {
    return '$pc uninstalled Periscope Agent, and left';
  }

  @override
  String evDeviceKept(String pc, String who) {
    return '$pc kept Periscope Agent after being helped, for $who';
  }

  @override
  String evDeviceAdded(String pc, String who, String extra) {
    return '$pc joined, for $who$extra';
  }

  @override
  String evInGroup(String group) {
    return ', in $group';
  }

  @override
  String evWithKey(String key) {
    return ', with the deploy key “$key”';
  }

  @override
  String evDeployKeyMade(String who, String name, String extra) {
    return '$who made the deploy key “$name”$extra';
  }

  @override
  String evForGroup(String group) {
    return ' for $group';
  }

  @override
  String evDeployKeyRevoked(String who, String name) {
    return '$who turned off the deploy key “$name”';
  }

  @override
  String evAgentUpdate(String who, String pc) {
    return '$who told $pc to update its agent';
  }

  @override
  String evRejoined(String pc, String who) {
    return '$pc joined again, for $who';
  }

  @override
  String evRemoved(String who, String pc, String extra) {
    return '$who removed $pc$extra';
  }

  @override
  String get evUninstalling => ', uninstalling its agent';

  @override
  String evChanged(String who, String pc, String what) {
    return '$who changed $pc: $what';
  }

  @override
  String evChgName(String name) {
    return 'named it “$name”';
  }

  @override
  String evChgGroup(String group) {
    return 'put it in $group';
  }

  @override
  String get evChgAsk => 'set it to ask every time';

  @override
  String get evChgNow => 'set it to connect right away';

  @override
  String get evChgNotes => 'changed its notes';

  @override
  String evChgTags(String tags) {
    return 'tagged it $tags';
  }

  @override
  String get evChgNoTags => 'took off its tags';

  @override
  String get evChgNone => 'no change';

  @override
  String evSsoAdded(String who, String sso) {
    return '$who added $sso as a way to sign in';
  }

  @override
  String evSsoChanged(String who, String sso) {
    return '$who changed the $sso sign-in';
  }

  @override
  String evSsoRemoved(String who, String sso) {
    return '$who removed the $sso sign-in';
  }

  @override
  String evSsoLinked(String who, String sso) {
    return '$who added $sso to their sign-ins';
  }

  @override
  String evSsoUnlinked(String who) {
    return '$who took a provider off their sign-ins';
  }

  @override
  String evPasswordLoginOff(String who) {
    return '$who turned off password sign-in';
  }

  @override
  String evPasswordLoginOn(String who) {
    return '$who turned password sign-in back on';
  }

  @override
  String evEmailChanged(String who) {
    return '$who changed the email settings';
  }

  @override
  String evEmailTest(String who) {
    return '$who sent a test email';
  }

  @override
  String evAddressChanged(String who, String email) {
    return '$who changed their email address to $email';
  }

  @override
  String evAddressRemoved(String who) {
    return '$who removed their email address';
  }

  @override
  String evResetEmailed(String who) {
    return '$who asked for a password reset link by email';
  }

  @override
  String evWake(String who, String pc, String extra) {
    return '$who woke $pc$extra';
  }

  @override
  String get evWakeRelayed => ', through a computer on its network';

  @override
  String get evWakeDirect => ', from the server';

  @override
  String get evWakeUnicast => ', straight to its address';

  @override
  String get evWakeAcross => ', to its network and straight to its address';

  @override
  String evWakeThrough(String via) {
    return ', through $via';
  }

  @override
  String evWakeThroughFailed(String via) {
    return ', through $via, but it couldn\'t send it';
  }

  @override
  String get evWakeNotSent => ', but nothing on its network could send it';

  @override
  String evDiagOn(String who, String pc) {
    return '$who turned on detailed logging on $pc, for an hour';
  }

  @override
  String evDiagKeep(String who, String pc) {
    return '$who turned on detailed logging on $pc, until turned off';
  }

  @override
  String evDiagOff(String who, String pc) {
    return '$who turned off detailed logging on $pc';
  }

  @override
  String evLogs(String who, String pc) {
    return '$who fetched the log of $pc';
  }

  @override
  String evShared(String who, String pc, String people, String extra) {
    return '$who shared $pc with $people$extra';
  }

  @override
  String evSharedLimited(String people) {
    return ' ($people with limits)';
  }

  @override
  String evUnshared(String who, String pc) {
    return '$who stopped sharing $pc';
  }

  @override
  String evInstallLink(String who, String extra) {
    return '$who made an install link$extra';
  }

  @override
  String evPolicy(String who, String policy) {
    return '$who set the password policy to $policy';
  }

  @override
  String get evPolicyStrong => 'Strong';

  @override
  String get evPolicyStandard => 'Standard';

  @override
  String evServerNamed(String who, String name) {
    return '$who named this server “$name”';
  }

  @override
  String evServerUnnamed(String who) {
    return '$who took this server\'s name off';
  }

  @override
  String evHelpLink(String who) {
    return '$who made a help link';
  }

  @override
  String evHelpLinkCanceled(String who) {
    return '$who canceled a help code';
  }

  @override
  String evHelpStarted(String pc, String who, String extra) {
    return '$pc is ready for $who to help$extra';
  }

  @override
  String evHelpSystem(String system) {
    return ' ($system)';
  }

  @override
  String evHelpEnded(String pc, String time) {
    return 'The help session with $pc ended, after $time';
  }

  @override
  String evSetup(String who) {
    return '$who set up this server';
  }

  @override
  String evInviteMade(String who, String role) {
    return '$who made an invite for $role';
  }

  @override
  String evInviteCanceled(String who) {
    return '$who canceled an invite';
  }

  @override
  String evJoined(String who, String role) {
    return '$who joined, as $role';
  }

  @override
  String evPersonRemoved(String who, String person, String extra) {
    return '$who removed $person$extra';
  }

  @override
  String evMovedOne(String who) {
    return '; their computer is $who\'s now';
  }

  @override
  String evMovedMany(int count, String who) {
    return '; their $count computers are $who\'s now';
  }

  @override
  String evRoleChanged(String who, String person, String role) {
    return '$who made $person $role';
  }

  @override
  String evRenamed(String who, String name) {
    return '$who is $name now';
  }

  @override
  String evOther(String who, String kind) {
    return '$who: $kind';
  }

  @override
  String get evSomeone => 'Someone';

  @override
  String get evAComputer => 'a computer';

  @override
  String get evRoleAdmin => 'an admin';

  @override
  String get evRoleMember => 'a member';

  @override
  String evSeconds(int n) {
    return '$n s';
  }

  @override
  String evMinutes(int n) {
    return '$n min';
  }

  @override
  String evHours(int h) {
    return '$h h';
  }

  @override
  String evHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String get computersSearch => 'Search computers, tags, people';

  @override
  String get computersNone => 'No computers yet';

  @override
  String get computersNoMatch => 'No Computers Match';

  @override
  String get computersAdd => 'Add Computer';

  @override
  String get computerOnline => 'Online';

  @override
  String get computerOffline => 'Offline';

  @override
  String computerInUse(String who) {
    return 'In Use by $who';
  }

  @override
  String computerStatusSeen(String status, String when) {
    return '$status, last seen $when';
  }

  @override
  String get computerAbout => 'About This Computer';

  @override
  String get computerNotKnown => 'Not known yet';

  @override
  String get deviceComputerName => 'Computer Name';

  @override
  String get deviceArchitecture => 'Architecture';

  @override
  String get deviceConnectsFrom => 'Connects From';

  @override
  String get deviceLastSeen => 'Last Seen';

  @override
  String get computerNow => 'Now';

  @override
  String get deviceAccessAskBody =>
      'Someone at the computer lets each connection in.';

  @override
  String get deviceAccessNowBody => 'Nobody needs to be there.';

  @override
  String get computerRemoveTitle => 'Remove This Computer';

  @override
  String get computerEndHelpTitle => 'End This Help Session';

  @override
  String get computerEndHelpBody =>
      'It goes from the list, and nobody can connect to it again.';

  @override
  String computerEndHelpAsk(String name) {
    return 'End the Help Session with $name?';
  }

  @override
  String get computerEndHelpAskBody =>
      'You\'re disconnected, and Periscope closes on their computer. They\'d need a new help link to get help again.';

  @override
  String get computerHelpSession => 'Help Session';

  @override
  String computersSelected(int count) {
    return '$count selected';
  }

  @override
  String get computersClearSelection => 'Clear Selection';

  @override
  String get bulkWake => 'Wake';

  @override
  String get bulkMove => 'Move';

  @override
  String get bulkTag => 'Add Tag';

  @override
  String get bulkUntag => 'Remove Tag';

  @override
  String get bulkUpdate => 'Update Agent';

  @override
  String get bulkRemove => 'Remove';

  @override
  String get bulkTagTitle => 'Add a Tag';

  @override
  String get bulkUntagTitle => 'Remove a Tag';

  @override
  String bulkRemoveTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $count Computers?',
      one: 'Remove 1 Computer?',
    );
    return '$_temp0';
  }

  @override
  String get bulkRemoveBody =>
      'They leave the server and everyone they\'re shared with. Their agents stop connecting.';

  @override
  String get bulkUninstall => 'Also uninstall Periscope Agent from them';

  @override
  String bulkResultTitle(int ok, int total, int failed) {
    return 'Done: $ok of $total. $failed failed.';
  }

  @override
  String bulkAllDone(int count) {
    return 'Done: $count of $count.';
  }

  @override
  String bulkMovePickedTitle(String what) {
    return 'Move $what to a Group';
  }

  @override
  String bulkMovedTo(String group) {
    return 'Moved to $group.';
  }

  @override
  String get bulkMovedOut => 'Moved out of their group.';

  @override
  String get bulkDelete => 'Delete';

  @override
  String bulkDeleteTitle(String what) {
    return 'Delete $what?';
  }

  @override
  String get bulkDeleteBody =>
      'Their trusted keys, notes and tags go with them. This can\'t be undone.';

  @override
  String get bulkDeleteBodySynced =>
      'Their trusted keys, notes and tags go with them, and they\'re deleted from the Periscope app too, the next time it syncs. This can\'t be undone.';

  @override
  String get bulkDeleteBodyApp =>
      'Their saved passwords, previews and port forwards go with them, and they\'re deleted from the web console too. This can\'t be undone.';

  @override
  String get bulkDeleteBodyLocal =>
      'Their saved passwords, previews and port forwards go with them. This can\'t be undone.';

  @override
  String get bulkMixedRemove =>
      'Select only computers, or only hosts, to remove them.';

  @override
  String bulkAndMore(int count) {
    return 'and $count more';
  }

  @override
  String pickedComputers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Computers',
      one: '1 Computer',
    );
    return '$_temp0';
  }

  @override
  String pickedHosts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hosts',
      one: '1 Host',
    );
    return '$_temp0';
  }

  @override
  String pickedBoth(String computers, String hosts) {
    return '$computers and $hosts';
  }

  @override
  String get hostsSynced => 'Synced Hosts';

  @override
  String hostsSyncedBody(String when) {
    return 'Your saved hosts are kept in step with the Periscope app (last synced $when), so changes made here go back to it. Change this in the app, under Account > Synced Connections.';
  }

  @override
  String hostsSyncedBodyApp(String server) {
    return 'Hosts with the sync mark are kept in step with the web console on $server, so changes made there come back here. Change this in Account > Synced Connections.';
  }

  @override
  String get hostSyncedTip => 'Kept in step with the Periscope app';

  @override
  String get hostSyncedTipApp => 'Kept in step with the web console';

  @override
  String get hostsMoveAll => 'Move All to a Group';

  @override
  String get addComputerBody =>
      'Run the command on the computer, and it joins your list.';

  @override
  String get addComputerGroup => 'Group';

  @override
  String get addComputerMake => 'Make Link';

  @override
  String get installWindows => 'Windows';

  @override
  String get installLinux => 'Linux';

  @override
  String get installComputer => 'Whole Computer';

  @override
  String get installMe => 'Just Me';

  @override
  String get installRecommended => 'Recommended.';

  @override
  String get installCommand => 'Install Command';

  @override
  String get installWindowsComputer =>
      'From startup, at the sign-in and lock screens and admin prompts. Windows asks for an administrator’s approval once; without it, it installs for you only.';

  @override
  String get installWindowsMe =>
      'Only while you’re signed in, with no sign-in screen, lock screen or admin prompts. No administrator needed; upgrade it later from its page.';

  @override
  String get installLinuxComputer =>
      'From startup, at the sign-in screen and for every account. Asks for your password (sudo). The clipboard isn\'t shared this way, and Wayland is read from the graphics card.';

  @override
  String get installLinuxMe =>
      'Starts with your desktop and shares it (your desktop asks once). No sign-in or lock screen; upgrade later at the computer.';

  @override
  String get installWhereWindows => 'Paste it into Windows PowerShell.';

  @override
  String get installWhereLinux => 'Paste it into a terminal.';

  @override
  String get addComputerLink => 'Link';

  @override
  String get addComputerWaiting => 'Waiting for it to join…';

  @override
  String addComputerJoined(String name) {
    return '$name joined.';
  }

  @override
  String get addComputerExpires => 'The link works for 24 hours.';

  @override
  String get addComputerExpired =>
      'This link has expired. Make a new one to add a computer.';

  @override
  String get addComputerMakeNew => 'Make a New Link';

  @override
  String get deviceName => 'Name';

  @override
  String get deviceNameTitle => 'Computer Name';

  @override
  String get deviceGroup => 'Group';

  @override
  String get deviceGroupTitle => 'Group';

  @override
  String get deviceTags => 'Tags';

  @override
  String get deviceTagsNone => 'No tags';

  @override
  String get deviceTagAdd => 'Add a Tag';

  @override
  String get deviceTagHint => 'office, laptop';

  @override
  String get deviceTagLabel => 'Tag';

  @override
  String get deviceConnecting => 'Connecting';

  @override
  String get deviceAccessNow => 'Connect Right Away';

  @override
  String get deviceAccessAsk => 'Ask Every Time';

  @override
  String get deviceConnectionNotices => 'Connection Notices';

  @override
  String get deviceConnectionNoticesOn =>
      'Whoever\'s at the computer gets a notification when someone connects and leaves.';

  @override
  String get deviceConnectionNoticesOff =>
      'No notification. Its tray icon still shows who\'s connected.';

  @override
  String get deviceConnectionNoticesOffline =>
      'It can be changed when it\'s online.';

  @override
  String evConnectionNoticesOn(String who, String pc) {
    return '$who turned on connection notices on $pc';
  }

  @override
  String evConnectionNoticesOff(String who, String pc) {
    return '$who turned off connection notices on $pc';
  }

  @override
  String get deviceNotes => 'Notes';

  @override
  String get deviceNotesEdit => 'Edit Notes';

  @override
  String get deviceNotesNone =>
      'Where it is, what it\'s for, what to know before connecting.';

  @override
  String get deviceSystem => 'System';

  @override
  String get deviceKernel => 'Kernel';

  @override
  String get deviceDesktop => 'Desktop';

  @override
  String get deviceGraphics => 'Graphics';

  @override
  String get deviceModel => 'Model';

  @override
  String get deviceProcessor => 'Processor';

  @override
  String deviceCores(int count) {
    return '$count cores';
  }

  @override
  String get deviceMemory => 'Memory';

  @override
  String deviceMemoryUsed(String free, String total) {
    return '$free free of $total';
  }

  @override
  String get deviceDiskSystem => 'System Disk';

  @override
  String get deviceDiskHome => 'Home Disk';

  @override
  String get deviceUptime => 'Up For';

  @override
  String get deviceSignedInUser => 'Signed In';

  @override
  String get deviceBattery => 'Battery';

  @override
  String deviceBatteryCharging(String level) {
    return '$level%, charging';
  }

  @override
  String deviceBatteryLevel(String level) {
    return '$level%';
  }

  @override
  String get computerSectionSoftware => 'Software';

  @override
  String get computerSectionHardware => 'Hardware';

  @override
  String get computerSectionStorage => 'Storage';

  @override
  String get computerSectionNetwork => 'Network';

  @override
  String get computerSectionStreaming => 'Streaming';

  @override
  String get deviceBuild => 'Build';

  @override
  String get deviceSignedInNobody => 'No One';

  @override
  String get deviceVideoEncoder => 'Video Encoder';

  @override
  String deviceEncoderHardware(String codecs, String via) {
    return '$codecs on the graphics card ($via)';
  }

  @override
  String deviceEncoderSoftware(String codecs, String via) {
    return '$codecs in software ($via)';
  }

  @override
  String get devicePublicAddress => 'Public Address';

  @override
  String get deviceDiskSystemBadge => 'System';

  @override
  String get deviceNetWired => 'Wired';

  @override
  String get deviceNetWifi => 'Wi-Fi';

  @override
  String get deviceNetVpn => 'VPN';

  @override
  String get deviceNetVirtual => 'Virtual';

  @override
  String deviceUptimeDays(int days, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0, $hours h';
  }

  @override
  String deviceUptimeHours(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String deviceUptimeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get deviceResponseTime => 'Response Time';

  @override
  String deviceResponseMs(String ms) {
    return '$ms ms';
  }

  @override
  String get deviceResponseNone => 'No answer';

  @override
  String get deviceResponseHint =>
      'How long it takes to answer the server, the last hour';

  @override
  String get pingAction => 'Ping';

  @override
  String pingTitle(String name) {
    return 'Ping $name';
  }

  @override
  String get pingBody =>
      'Ten pings through its connection to the server, a moment apart.';

  @override
  String get pingRunning => 'Pinging';

  @override
  String pingSummary(String low, String average, String high) {
    return 'Lowest $low, average $average, highest $high';
  }

  @override
  String pingLost(int count, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count of $total lost',
      zero: 'None lost',
    );
    return '$_temp0';
  }

  @override
  String get pingNoAnswers => 'None of them were answered.';

  @override
  String get pingAgain => 'Ping Again';

  @override
  String get deviceResponseOffline => 'Not connected';

  @override
  String get probeAction => 'Check From the Network';

  @override
  String probeTitle(String name) {
    return 'Check $name From Its Network';
  }

  @override
  String probeBody(String address) {
    return 'Something on its network pings its address ($address): its Wake Through, one of your computers there, or your Wake Router.';
  }

  @override
  String get probeRunning => 'Checking';

  @override
  String probeAnswered(String via, String address) {
    return '$via reached it at $address.';
  }

  @override
  String get probeAnsweredHint =>
      'It\'s on, but its agent isn\'t connected to the server. Restart the agent, or check the computer\'s network.';

  @override
  String probeSilent(String via, String address) {
    return '$via got no answer from $address.';
  }

  @override
  String get probeSilentHint =>
      'It\'s asleep, turned off, or not at that address any more.';

  @override
  String probeSignInNote(String via) {
    return '$via checks it from its own network. Sign in to it; this isn\'t saved.';
  }

  @override
  String get probeCheck => 'Check';

  @override
  String get probeTrust => 'Trust and Check';

  @override
  String get probeAgain => 'Check Again';

  @override
  String get accountPhoto => 'Photo';

  @override
  String get accountPhotoBody =>
      'Shown beside your name to everyone here, in the app and the web console.';

  @override
  String get accountChangePhoto => 'Change Photo';

  @override
  String get accountRemovePhoto => 'Remove Photo';

  @override
  String get accountPhotoSaved => 'Photo saved.';

  @override
  String get accountPhotoRemoved => 'Photo removed.';

  @override
  String get accountPhotoUnreadable =>
      'That file isn\'t a picture this can read.';

  @override
  String get accountPhotoFileType => 'Images';

  @override
  String get probeSignInFirst => 'Sign in to check it.';

  @override
  String probeRouterNoPing(String router) {
    return '$router couldn\'t run ping.';
  }

  @override
  String probeRouterNotHere(String router) {
    return 'It\'s checked through $router, which isn\'t saved on this device. Check it from the web console, or save $router here too.';
  }

  @override
  String probeRouterUnreachable(String router) {
    return 'Couldn\'t sign in to $router to check it.';
  }

  @override
  String get deviceAgent => 'Periscope Agent';

  @override
  String get deviceAgentVersion => 'Version';

  @override
  String get deviceAgentBuild => 'Build';

  @override
  String get deviceRunsAs => 'Runs As';

  @override
  String get deviceRunsAsService =>
      'Service: from startup, including the sign-in and lock screens and admin prompts.';

  @override
  String sessionSignInOutOfReach(String host) {
    return 'The sign-in screen, lock screen or an admin prompt is up on $host, and its agent can\'t show it: it runs for one person. An admin can upgrade it to full access on its page.';
  }

  @override
  String get deviceUpgrade => 'Upgrade to Full Access';

  @override
  String get deviceUpgradeWaiting => 'Waiting for Approval…';

  @override
  String get deviceUpgradeAsked => 'Asked it to upgrade to full access.';

  @override
  String deviceUpgradeApproval(String name) {
    return 'Someone at $name approves it in Windows\' prompt. The computer then reconnects as the service.';
  }

  @override
  String deviceUpgradeFailed(String why) {
    return 'Couldn\'t upgrade: $why.';
  }

  @override
  String get deviceUpgradeFailedPlain => 'Couldn\'t upgrade.';

  @override
  String get deviceUpgradeLinux =>
      'To upgrade, run this in a terminal at the computer';

  @override
  String evUpgradeAsked(String who, String pc) {
    return '$who asked $pc to upgrade to full access';
  }

  @override
  String evRestartAsked(String who, String pc) {
    return '$who asked $pc to restart';
  }

  @override
  String evUpgradeDone(String pc) {
    return '$pc upgraded to full access: its agent runs as the service now';
  }

  @override
  String evUpgradeFailedPlain(String pc) {
    return 'Upgrading $pc to full access failed.';
  }

  @override
  String evUpgradeFailed(String pc, String why) {
    return 'Upgrading $pc to full access failed: $why';
  }

  @override
  String get deviceRunsAsPerson =>
      'This Person: limited, only while someone is signed in, with no sign-in screen, lock screen or admin prompts.';

  @override
  String get agentCurrent => 'Up to Date';

  @override
  String get agentBehind => 'Out of Date';

  @override
  String get agentUnknown => 'Not Known Yet';

  @override
  String get agentNoBuild => 'No Build on This Server';

  @override
  String get deviceUpdateAgent => 'Update Agent';

  @override
  String get deviceUpdateSent => 'Told to update when nobody\'s connected.';

  @override
  String get deviceCanFiles => 'Files';

  @override
  String get deviceCanGamepads => 'Game Controllers';

  @override
  String get deviceCanVirtualDisplay => 'Virtual Display';

  @override
  String get deviceAccess => 'Access';

  @override
  String get deviceOwner => 'Owner';

  @override
  String get deviceSharedWith => 'Shared With';

  @override
  String get deviceNobody => 'Nobody';

  @override
  String shareTitle(String name) {
    return 'Share $name';
  }

  @override
  String get shareBody =>
      'They see it in their computers and can connect to it. They can\'t share it on or remove it. Choose what each may do: it\'s held to at the computer, whatever their page or app says.';

  @override
  String get shareBodyAsk => 'Someone at it says yes to each connection.';

  @override
  String get shareFullAccess => 'Full access';

  @override
  String shareRightsOnly(String rights) {
    return '$rights only';
  }

  @override
  String get shareSearch => 'Search people';

  @override
  String get shareNobody =>
      'There\'s nobody else on this server to share with.';

  @override
  String get shareNobodyInvite => 'Invite people from People first.';

  @override
  String get rightControl => 'Control';

  @override
  String get rightFiles => 'Files';

  @override
  String get rightClipboard => 'Clipboard';

  @override
  String get shareViewOnly => 'View Only';

  @override
  String get deviceWakeThroughAutomatic => 'Automatic';

  @override
  String get deviceWakeThroughGone => 'A host that is no longer here';

  @override
  String get deviceDiag => 'Detailed Logging';

  @override
  String get deviceDiagOff => 'Off';

  @override
  String get deviceDiagOn => 'For an Hour';

  @override
  String get deviceDiagKeep => 'Keep On';

  @override
  String get deviceDiagKept => 'On until turned off. Kept to the last 10 MB.';

  @override
  String get deviceDiagKeptJournal =>
      'On until turned off. The system journal limits its size.';

  @override
  String deviceDiagUntil(String when) {
    return 'On until $when, then off by itself.';
  }

  @override
  String get deviceDiagBody =>
      'Each second\'s numbers (picture, input, sound, network) in its log, for working out a problem.';

  @override
  String get deviceLog => 'Get Logs';

  @override
  String get deviceLogBody =>
      'Its logs, one for each session, to read, copy or save.';

  @override
  String get deviceLogOffline => 'They can be fetched when it\'s online.';

  @override
  String get deviceLogFileType => 'Log';

  @override
  String deviceRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get deviceRemoveBody =>
      'It leaves the server and everyone it\'s shared with. Its agent stops connecting. To add it again, make a new install link.';

  @override
  String get deviceRemoveUninstall => 'Also uninstall Periscope Agent from it';

  @override
  String get deviceHistory => 'History';

  @override
  String get deviceHistoryEmpty =>
      'Nothing yet: connections, updates and changes show here.';

  @override
  String deviceShowAll(int count) {
    return 'Show All ($count)';
  }

  @override
  String get peopleInvite => 'Invite Person';

  @override
  String get peopleInvites => 'Invites Waiting';

  @override
  String get peopleInviteBody =>
      'They open the link, choose a name and a password, and join. It works for 7 days.';

  @override
  String get peopleRole => 'Role';

  @override
  String get peopleRoleAdmin => 'Admin';

  @override
  String get peopleRoleMember => 'Member';

  @override
  String get peopleRoleAdminBody => 'Manages people, computers and settings.';

  @override
  String get peopleRoleMemberBody =>
      'Their own computers, and what\'s shared with them.';

  @override
  String get peopleInviteEmail => 'Email (Optional)';

  @override
  String get peopleInviteEmailHint =>
      'Emails them the link if the server can send email';

  @override
  String get peopleInviteMake => 'Make Invite Link';

  @override
  String get peopleInviteEmailed => 'The link was emailed too.';

  @override
  String get peopleInviteLink => 'Invite Link';

  @override
  String get peopleCopyLink => 'Copy Link';

  @override
  String peopleInviteFor(String role) {
    return 'Invite for $role';
  }

  @override
  String peopleInviteExpires(String by, String when) {
    return 'Made by $by, works $when.';
  }

  @override
  String get peopleInviteCancel => 'Cancel Invite';

  @override
  String get peopleYou => 'You';

  @override
  String peopleLastActive(String when) {
    return 'Last active $when';
  }

  @override
  String get peopleTwoStep => 'Two-step on';

  @override
  String get peopleMakeAdmin => 'Make Admin';

  @override
  String peopleMakeAdminTitle(String name) {
    return 'Make $name an Admin?';
  }

  @override
  String get peopleMakeAdminBody =>
      'Admins manage people, every computer, deploy keys, agent updates, Activity and the server\'s settings.';

  @override
  String get peopleMakeMember => 'Make Member';

  @override
  String get peopleRoleChanged => 'Role changed.';

  @override
  String get peopleResetLink => 'Make Reset Link';

  @override
  String get peopleResetTitle => 'Password Reset Link';

  @override
  String peopleResetBody(String name) {
    return 'Give $name this link to set a new password. It works for 24 hours, and replaces any older one.';
  }

  @override
  String get peopleResetEmailed => 'It was also emailed to them.';

  @override
  String get peopleTwoStepOff => 'Turn Off Two-Step';

  @override
  String peopleTwoStepOffTitle(String name) {
    return 'Turn Off Two-Step for $name?';
  }

  @override
  String get peopleTwoStepOffBody =>
      'They sign in with just their password until they set it up again. Use this when they\'ve lost their authenticator app and recovery codes.';

  @override
  String get peopleTwoStepTurnedOff => 'Two-step verification turned off.';

  @override
  String get peopleRemove => 'Remove Person';

  @override
  String peopleRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get peopleRemoveBody =>
      'They\'re signed out and deleted. Their computers become yours.';

  @override
  String peopleRemoved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed. $count computers are yours now.',
      one: 'Removed. 1 computer is yours now.',
      zero: 'Removed.',
    );
    return '$_temp0';
  }

  @override
  String get peopleRemoveSignedOut =>
      'They\'re signed out and their account is deleted.';

  @override
  String peopleRemoveComputers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Their $count computers become yours.',
      one: 'Their computer becomes yours.',
    );
    return '$_temp0';
  }

  @override
  String peopleRemoveKeys(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Their $count deploy keys are revoked, so install links made with them stop working.',
      one: 'Their deploy key is revoked, so install links made with it stop working.',
    );
    return '$_temp0';
  }

  @override
  String peopleRemoveInvites(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The $count invites they sent that haven\'t been taken up stop working.',
      one: 'The invite they sent that hasn\'t been taken up stops working.',
    );
    return '$_temp0';
  }

  @override
  String peopleRemoveResets(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The $count reset links they made for others stop working.',
      one: 'The reset link they made for someone else stops working.',
    );
    return '$_temp0';
  }

  @override
  String peopleRemoveLinks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Their $count share links stop working, and whoever is connected through one is disconnected.',
      one: 'Their share link stops working, and whoever is connected through it is disconnected.',
    );
    return '$_temp0';
  }

  @override
  String get peopleInviteCanceled => 'Invite canceled.';

  @override
  String get peopleJoined => 'Joined';

  @override
  String get peopleLastActiveLabel => 'Last Active';

  @override
  String get peopleTwoStepLabel => 'Two-Step Verification';

  @override
  String get peopleOn => 'On';

  @override
  String get peopleOff => 'Off';

  @override
  String get peopleComputersLabel => 'Computers';

  @override
  String get personComputers => 'Their Computers';

  @override
  String get personNoComputers => 'No computers of their own.';

  @override
  String get personActivity => 'Recent Activity';

  @override
  String get personNoActivity => 'Nothing yet.';

  @override
  String get personGone => 'This person isn\'t on the server any more.';

  @override
  String get peopleOnlyAdmin =>
      'The only admin. Make someone else an admin first.';

  @override
  String peopleMadeMember(String name) {
    return '$name is a member now.';
  }

  @override
  String get deployNoBuild => 'No build on this server';

  @override
  String deployBuildInfo(String size, String when) {
    return '$size, built $when';
  }

  @override
  String get deployUpdates => 'Agent Updates';

  @override
  String deployUpdateAll(int count) {
    return 'Update All ($count)';
  }

  @override
  String get deployUpdateNone => 'Every computer is up to date.';

  @override
  String deployUpdateSent(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count computers told to update when nobody\'s connected.',
      one: '1 computer told to update when nobody\'s connected.',
      zero: 'Nothing to update.',
    );
    return '$_temp0';
  }

  @override
  String deployComputerInfo(String label, String version) {
    return '$label, version $version';
  }

  @override
  String get deployKeys => 'Deploy Keys';

  @override
  String get deployKeysBody =>
      'A key lets a script add computers without a person at each one.';

  @override
  String get deployKeyNew => 'New Deploy Key';

  @override
  String get deployKeyName => 'Name';

  @override
  String get deployKeyGroup => 'Group';

  @override
  String get deployKeyMaxUses => 'Uses (blank for no limit)';

  @override
  String get deployKeyMake => 'Make Deploy Key';

  @override
  String get deployKeyReady => 'Deploy Key';

  @override
  String deployKeyUsesOf(int uses, int max) {
    return '$uses of $max computers added';
  }

  @override
  String deployKeyUses(int uses) {
    String _temp0 = intl.Intl.pluralLogic(
      uses,
      locale: localeName,
      other: '$uses computers added',
      one: '1 computer added',
    );
    return '$_temp0';
  }

  @override
  String deployKeyExpires(String when) {
    return 'Works $when';
  }

  @override
  String get deployKeyRanOut => 'Ran out';

  @override
  String get deployKeyNoEnd => 'No end date';

  @override
  String get deployKeyOff => 'Turned off';

  @override
  String get deployKeyRunBody =>
      'Run it on each computer: it installs the agent and joins it here. A management tool runs it as SYSTEM or root, which installs for the whole computer without asking.';

  @override
  String get deployKeyRevoke => 'Turn Off';

  @override
  String deployKeyRevokeTitle(String name) {
    return 'Turn Off $name?';
  }

  @override
  String get deployKeyRevokeBody =>
      'It stops working. Computers already added stay.';

  @override
  String get activitySearch => 'Search names, computers, addresses';

  @override
  String get activityAll => 'All';

  @override
  String get activityConnections => 'Connections';

  @override
  String get activitySignIns => 'Sign-Ins';

  @override
  String get activityComputers => 'Computers';

  @override
  String get activityPeople => 'People';

  @override
  String get activityIntro =>
      'Sign-ins, connections, computers and people, for the last 90 days.';

  @override
  String get activityEmptyTitle => 'Nothing Here Yet';

  @override
  String get activityEmptyBody =>
      'Sign-ins, connections and changes show up here as they happen.';

  @override
  String get activityNoMatchTitle => 'Nothing Matches';

  @override
  String get activityNoMatchBody => 'Try other words, or show everything.';

  @override
  String activityTimes(int count) {
    return '$count times';
  }

  @override
  String get activityMore => 'Load More';

  @override
  String activityFrom(String ip) {
    return 'from $ip';
  }

  @override
  String get adminServerName => 'Server Name';

  @override
  String get adminServerNameBody =>
      'Shown when people sign in, on invites and install pages, and in the Periscope app.';

  @override
  String get adminServerNameLabel => 'Name';

  @override
  String get adminServerNameEmpty =>
      'Leave it empty to show its address instead.';

  @override
  String get adminPolicy => 'Password Policy';

  @override
  String get adminPolicyStandard => 'Standard';

  @override
  String get adminPolicyStrong => 'Strong';

  @override
  String get adminPolicyStandardBody => 'At least 10 characters.';

  @override
  String get adminPolicyStrongBody =>
      'At least 10 characters and hard to guess (the strength meter has to say Strong). New passwords only; the ones people have keep working.';

  @override
  String get adminAbout => 'This Server';

  @override
  String get adminAboutVersion => 'Version';

  @override
  String get adminAboutAddress => 'Address';

  @override
  String get adminAboutRelay => 'Relay';

  @override
  String adminAboutRelayAt(String address, int port) {
    return '$address, port $port';
  }

  @override
  String get adminAboutRelayOff => 'Off';

  @override
  String get adminAboutPeople => 'People';

  @override
  String get adminAboutComputers => 'Computers';

  @override
  String get adminEmail => 'Email';

  @override
  String get adminEmailBody =>
      'Lets people reset a forgotten password themselves, and emails invites.';

  @override
  String get adminEmailLocked =>
      'Set by the server\'s environment (PERISCOPE_SMTP_...), so it can\'t be changed here.';

  @override
  String get adminEmailHost => 'SMTP Server';

  @override
  String get adminEmailPort => 'Port';

  @override
  String get adminEmailSecure => 'Use TLS from the start (port 465)';

  @override
  String get adminEmailUser => 'Username';

  @override
  String get adminEmailPass => 'Password';

  @override
  String get adminEmailPassChange => 'Change';

  @override
  String get adminEmailPassAgain =>
      'The server, port, TLS or username changed, so type its password: a saved one only goes to the server it was saved for.';

  @override
  String get adminEmailFrom => 'From Address';

  @override
  String get adminEmailFromHint => 'Periscope <noreply@example.com>';

  @override
  String get adminEmailTest => 'Send Test';

  @override
  String get adminEmailTestTo => 'Send the test to';

  @override
  String get adminEmailTestSent => 'Test sent.';

  @override
  String get adminEmailSaved => 'Email settings saved.';

  @override
  String adminEmailOn(String from) {
    return 'On, sending from $from';
  }

  @override
  String get adminEmailOff => 'Not set up';

  @override
  String get adminSso => 'Single Sign-On';

  @override
  String adminSsoBody(String redirect) {
    return 'Let people sign in with an account they already have. Register $redirect with the provider.';
  }

  @override
  String get adminSsoNone => 'No providers yet.';

  @override
  String get adminSsoAdd => 'Add Provider';

  @override
  String get adminSsoEdit => 'Edit Provider';

  @override
  String get adminSsoName => 'Name (on the Button)';

  @override
  String get adminSsoIssuer => 'Issuer Address';

  @override
  String get adminSsoClientId => 'Client ID';

  @override
  String get adminSsoClientSecret => 'Client Secret';

  @override
  String get adminSsoSecretKeep => 'Leave blank to keep the saved secret';

  @override
  String get adminSsoScopes => 'Scopes';

  @override
  String get adminSsoLinkByEmail => 'Link People by Verified Email';

  @override
  String get adminSsoAutoRegister => 'Add New People';

  @override
  String get adminSsoAdminClaim => 'Admin Claim';

  @override
  String get adminSsoAdminValue => 'Admin Value';

  @override
  String get adminSsoAdminHint =>
      'Make people admins when this claim has this value (promotions only). Both or neither.';

  @override
  String get adminSsoEnabled => 'On';

  @override
  String get adminSsoLocked => 'Set by the environment';

  @override
  String get adminSsoSaved => 'Provider saved.';

  @override
  String adminSsoRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get adminSsoRemoveBody =>
      'People who sign in with it can\'t any more. Their accounts stay.';

  @override
  String get adminSsoRemoved => 'Provider removed.';

  @override
  String get adminSsoChecking => 'Checking the provider…';

  @override
  String get adminPasswordLogin => 'Password Sign-In';

  @override
  String get adminPasswordLoginBody =>
      'Off: a provider is the only way in. An admin has to have signed in with one first; if the provider is ever down, start the server with PERISCOPE_PASSWORD_LOGIN=on.';

  @override
  String get adminPasswordLoginLocked =>
      'Set by PERISCOPE_PASSWORD_LOGIN in the server\'s environment.';

  @override
  String get statsLoss => 'Loss';

  @override
  String get statsPath => 'Path';

  @override
  String statsAllowed(String kbps, String full) {
    return 'The network allows $kbps of $full';
  }

  @override
  String get statsGood => 'Looks good.';

  @override
  String get statsWhyLoss =>
      'The network is dropping packets: a closer or wired connection helps.';

  @override
  String get statsWhyHeld =>
      'The network can\'t carry the full picture, so it\'s held back to fit.';

  @override
  String get statsWhyRtt =>
      'High round trip: the picture is fine, but every click waits for it.';

  @override
  String get statsWhyRelay =>
      'Going through the relay: a direct path would be faster.';

  @override
  String get statsWhyRelayWeb =>
      'Going through the relay over HTTPS, as this network blocks the usual faster way: a direct path would be quicker.';

  @override
  String evSessionEnded(String who, String viewer, String pc) {
    return '$who ended the session of $viewer on $pc';
  }

  @override
  String sessionsOn(String device) {
    return 'on $device';
  }

  @override
  String get sessionsEnd => 'End Session';

  @override
  String get sessionsEndTitle => 'End This Session?';

  @override
  String sessionsEndBody(String viewer, String device) {
    return '$viewer is let go from $device. They can connect again; this doesn\'t block them.';
  }

  @override
  String get sessionsEnded => 'Session ended.';

  @override
  String get adminAlerts => 'Alerts';

  @override
  String get adminAlertsBody =>
      'A message when a computer you watch has been offline a while, when backups fail or are overdue, and when the server\'s disk runs low, and again when each recovers. Turn on Offline Alerts on a computer\'s page.';

  @override
  String get adminAlertsLocked =>
      'Set by the server\'s environment (PERISCOPE_ALERT_...), so it can\'t be changed here.';

  @override
  String get adminAlertsWebhook => 'Webhook';

  @override
  String get adminAlertsWebhookNone => 'Not set';

  @override
  String get adminAlertsFormat => 'Format';

  @override
  String get adminAlertsServerNtfy => 'ntfy Server';

  @override
  String get adminAlertsServerGotify => 'Gotify Server';

  @override
  String get adminAlertsServerApprise => 'Apprise Server';

  @override
  String get adminAlertsEmail => 'Email the Admins';

  @override
  String get adminAlertsEmailNeeds => 'Set up Email first.';

  @override
  String get adminAlertsGrace => 'Wait Before Alerting (Minutes)';

  @override
  String get adminAlertsTest => 'Send Test';

  @override
  String get adminAlertsTestSent => 'Test sent.';

  @override
  String adminAlertsTestFailed(String why) {
    return 'Webhook: $why';
  }

  @override
  String adminAlertsTestEmailFailed(String why) {
    return 'Email: $why';
  }

  @override
  String get deviceWatch => 'Offline Alerts';

  @override
  String get deviceWatchBody =>
      'A message goes out if it stays offline for a while, and when it\'s back.';

  @override
  String evAlertOffline(String pc) {
    return 'An alert went out: $pc has been offline a while';
  }

  @override
  String evAlertOnline(String pc) {
    return 'An alert went out: $pc is back online';
  }

  @override
  String get evAlertBackups => 'An alert went out: backups aren\'t being made';

  @override
  String get evAlertBackupsOk =>
      'An alert went out: backups are being made again';

  @override
  String get evAlertDisk =>
      'An alert went out: the server\'s disk is nearly full';

  @override
  String get evAlertDiskOk =>
      'An alert went out: the server\'s disk has room again';

  @override
  String evAlertSettings(String who) {
    return '$who changed the alert settings';
  }

  @override
  String evAlertTest(String who) {
    return '$who sent a test alert';
  }

  @override
  String get adminAlertsTopic => 'Topic';

  @override
  String get adminAlertsTag => 'Tag (Optional)';

  @override
  String get adminAlertsAppToken => 'Application Token';

  @override
  String get adminAlertsAccessToken => 'Access Token (Optional)';

  @override
  String get updSent => 'Update sent, waiting for it to start…';

  @override
  String updDownloading(int percent) {
    return 'Downloading the update $percent%';
  }

  @override
  String get updDownloadingNow => 'Downloading the update…';

  @override
  String get updVerifying => 'Checking the download…';

  @override
  String get updWaiting => 'Update ready; waiting until nobody is connected';

  @override
  String get updInstalling => 'Installing, then restarting…';

  @override
  String get updFailed => 'Update failed';

  @override
  String get deviceUpdateTitle => 'Update';

  @override
  String evUpdateFailedPlain(String pc) {
    return 'The update of $pc failed.';
  }

  @override
  String evUpdateFailed(String pc, String why) {
    return 'The update of $pc failed: $why';
  }

  @override
  String evControllerSupport(String who, String pc) {
    return '$who asked $pc to install controller support';
  }

  @override
  String evControllerSupportUpdate(String who, String pc) {
    return '$who asked $pc to update controller support';
  }

  @override
  String evControllerSupportDone(String pc) {
    return '$pc installed controller support';
  }

  @override
  String evControllerSupportFailedPlain(String pc) {
    return 'Installing controller support on $pc failed.';
  }

  @override
  String evControllerSupportFailed(String pc, String why) {
    return 'Installing controller support on $pc failed: $why';
  }

  @override
  String get deviceControllerSupport => 'Controller Support';

  @override
  String get deviceControllerSupportNone => 'Not installed';

  @override
  String get deviceControllerSupportInstalled => 'Installed';

  @override
  String deviceControllerSupportVersion(String version) {
    return 'ViGEmBus $version';
  }

  @override
  String get deviceControllerSupportInstall => 'Install Controller Support';

  @override
  String get deviceControllerSupportUpdate => 'Update Controller Support';

  @override
  String get deviceControllerSupportAsked =>
      'Asked it to install controller support.';

  @override
  String get csSent => 'Sent, waiting for it to start…';

  @override
  String get csDownloading => 'Downloading the driver…';

  @override
  String csApproval(String pc) {
    return 'Waiting for an administrator to approve it on $pc…';
  }

  @override
  String get csInstalling => 'Installing the driver…';

  @override
  String get csDone => 'Controller support installed';

  @override
  String get csFailed => 'Couldn\'t install controller support';

  @override
  String evDisplaySupport(String who, String pc) {
    return '$who asked $pc to install its virtual display';
  }

  @override
  String evDisplaySupportUpdate(String who, String pc) {
    return '$who asked $pc to update its virtual display';
  }

  @override
  String evDisplaySupportDone(String pc) {
    return '$pc installed its virtual display';
  }

  @override
  String evDisplaySupportFailedPlain(String pc) {
    return 'Installing the virtual display on $pc failed.';
  }

  @override
  String evDisplaySupportFailed(String pc, String why) {
    return 'Installing the virtual display on $pc failed: $why';
  }

  @override
  String get deviceVirtualDisplay => 'Virtual Display';

  @override
  String get deviceVirtualDisplayNone => 'Not installed';

  @override
  String get deviceVirtualDisplayNeedsFullAccess => 'Needs Full Access';

  @override
  String deviceVirtualDisplayVersion(String version) {
    return 'Virtual Display Driver $version';
  }

  @override
  String get deviceVirtualDisplayInstall => 'Install Virtual Display';

  @override
  String get deviceVirtualDisplayUpdate => 'Update Virtual Display';

  @override
  String get deviceVirtualDisplayAsked =>
      'Asked it to install the virtual display.';

  @override
  String get vdDone => 'Virtual display installed';

  @override
  String get vdFailed => 'Couldn\'t install the virtual display';

  @override
  String get activityUndo => 'Undo';

  @override
  String get activityUndone => 'Undone';

  @override
  String get activityUndoneToast => 'Undone.';

  @override
  String get activityUndoTitle => 'Undo This Change?';

  @override
  String get activityUndoBody =>
      'It puts things back as they were, if nothing has changed them since.';

  @override
  String evUndid(String who) {
    return '$who undid a change';
  }

  @override
  String evUndidDevice(String who, String pc) {
    return '$who undid a change to $pc';
  }

  @override
  String get updSentSilent =>
      'Update sent. This agent is too old to report progress; it restarts by itself when done.';

  @override
  String get settingsVideoCodec => 'Video Codec';

  @override
  String get settingsVideoCodecBody =>
      'For Periscope computers. H.265 sends the same picture in less bandwidth where this device and the computer both support it; if it won\'t decode here, H.264 takes over by itself.';

  @override
  String get settingsVideoCodecH264 => 'H.264';

  @override
  String get settingsVideoCodecAuto => 'Automatic (H.265 where possible)';

  @override
  String evAgentUpdated(String computer, String build) {
    return '$computer updated its agent (build $build)';
  }

  @override
  String sessionSlowHint(String computer) {
    return 'Taking longer than usual. $computer might be asleep or offline, or a network between you is blocking direct connections.';
  }

  @override
  String get serverHaveLink => 'I Have an Invite or Reset Link';

  @override
  String get serverSetupThis => 'Set Up This New Server';

  @override
  String get serverSetupTitle => 'Set Up This Server';

  @override
  String get serverSetupBody =>
      'This server has no accounts yet. The setup code is in its log; the account you make is its first admin.';

  @override
  String get serverSetupCode => 'Setup Code';

  @override
  String get serverLinkTitle => 'Use an Invite or Reset Link';

  @override
  String get serverLinkResetTitle => 'Choose a New Password';

  @override
  String get serverLinkBody =>
      'Paste the link you were sent. It looks like https://your-server/invite/… or https://your-server/reset/…, or https://your-server/connect/… for a helper invite.';

  @override
  String get serverLinkField => 'Link';

  @override
  String get serverLinkBad =>
      'That isn\'t an invite or reset link from a Periscope server. Paste the whole link.';

  @override
  String get serverLinkResetSignIn =>
      'Your new password is set. Sign in with it and your authenticator code.';

  @override
  String get serverLinkResetDoneTitle => 'Password Set';

  @override
  String serverLinkUsed(String by) {
    return 'This link was used already. Ask $by for a new one.';
  }

  @override
  String serverLinkExpired(String by) {
    return 'This link has run out. Ask $by for a new one.';
  }

  @override
  String serverLinkInvitedBody(String by) {
    return '$by invited you. Choose how you\'ll sign in.';
  }

  @override
  String serverLinkResetBody(String person) {
    return 'For $person. You\'re signed out everywhere else once it\'s set.';
  }

  @override
  String get serverLinkCreateAccount => 'Create Account';

  @override
  String get serverLinkSetPassword => 'Set Password';

  @override
  String get serverYourName => 'Your Name';

  @override
  String get serverNewPassword => 'New Password';

  @override
  String get serverPasswordLabel => 'Password';

  @override
  String get serverPasswordHint => 'At least 10 characters.';

  @override
  String get commonContinue => 'Continue';

  @override
  String get adminWebTerminal => 'Web Terminal and Remote Desktops';

  @override
  String get adminWebTerminalBody =>
      'Lets people open an SSH terminal, or a VNC or RDP desktop, to their saved hosts from the web console (under Computers). The server makes the connection, so it can reach anything the server can: turn it on only if everyone who signs in may do that.';

  @override
  String get adminWebTerminalLocked =>
      'Set by PERISCOPE_WEB_TERMINAL on the server.';

  @override
  String get adminBlockInput => 'Block Keyboard and Mouse';

  @override
  String get adminBlockInputBody =>
      'Lets a computer\'s owner and admins block its keyboard and mouse while they help. Ctrl+Alt+Del at the computer always takes them back. Never on a computer someone is being helped on.';

  @override
  String get adminPrivacyMode => 'Privacy Mode';

  @override
  String get adminPrivacyModeBody =>
      'Lets a computer\'s owner and admins hide its screens while they work on it, holding its keyboard, mouse and sound. It locks when they leave, and Ctrl+Alt+Del at the computer always ends it. Windows 10 (2004) and later, with the agent as a service. Never on a computer someone is being helped on.';

  @override
  String get adminPictures => 'Computer Pictures';

  @override
  String get adminPicturesBody =>
      'Keep each computer\'s last picture, from the browser viewer and the app, and show it on the Computers page. Only people who can connect to a computer see its picture. Turning this off deletes them all.';

  @override
  String get adminAboutData => 'Data';

  @override
  String adminAboutDataValue(String folder, String size) {
    return '$folder ($size)';
  }

  @override
  String get adminAboutBuilds => 'Agent Builds';

  @override
  String get adminServerLog => 'Server Log';

  @override
  String get adminServerLogBody =>
      'What the server wrote lately, every wake included';

  @override
  String get serverLogIntro =>
      'The latest lines the server wrote, newest at the bottom: every wake (who asked, the MAC and address it went to, the route and what came of it), web terminals and desktops, and errors. Kept in memory only, so a restart clears it. Share it when asking for help with something that doesn\'t work.';

  @override
  String get serverLogFilter => 'Filter';

  @override
  String get serverLogWakeOnly => 'Wake Only';

  @override
  String get serverLogRefresh => 'Refresh';

  @override
  String get serverLogCopy => 'Copy';

  @override
  String get serverLogShare => 'Share';

  @override
  String get serverLogSave => 'Save';

  @override
  String get serverLogCopied => 'Copied.';

  @override
  String get serverLogCopiedPart =>
      'Copied the newest part. The whole log is too big for this device\'s clipboard: use Share or Save for all of it.';

  @override
  String get serverLogCopyFailed =>
      'Couldn\'t copy the log. Use Share or Save instead.';

  @override
  String get serverLogShareFailed => 'Couldn\'t share the log.';

  @override
  String serverLogSaved(String name) {
    return 'Saved: $name';
  }

  @override
  String get serverLogSaveFailed => 'Couldn\'t save the log.';

  @override
  String get serverLogNone => 'Nothing logged since the server started.';

  @override
  String get serverLogNoWakes => 'No wakes since the server started.';

  @override
  String get serverLogNoMatch => 'No lines match.';

  @override
  String serverLogLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0';
  }

  @override
  String get agentLogTitle => 'Agent Log';

  @override
  String get agentLogNone => 'Nothing logged yet.';

  @override
  String get agentLogsTitle => 'Agent Logs';

  @override
  String agentLogsIntro(String name) {
    return 'What the agent on $name logged: one log for each session, and one for the time between them. Pick one to read it.';
  }

  @override
  String get agentLogsNone => 'No logs yet.';

  @override
  String agentLogReadIntro(String detail) {
    return '$detail. Newest at the bottom. Share it with whoever\'s helping you.';
  }

  @override
  String get agentLogSession => 'Session';

  @override
  String agentLogSessionWith(String names) {
    return 'Session with $names';
  }

  @override
  String get agentLogBetween => 'Between Sessions';

  @override
  String get agentLogOutput => 'Other Output';

  @override
  String agentLogToday(String time) {
    return 'Today $time';
  }

  @override
  String agentLogYesterday(String time) {
    return 'Yesterday $time';
  }

  @override
  String get agentLogUnderMinute => 'Under 1 min';

  @override
  String agentLogMinutes(int n) {
    return '$n min';
  }

  @override
  String agentLogHours(int h) {
    return '$h h';
  }

  @override
  String agentLogHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String agentLogSoFar(String length) {
    return '$length so far';
  }

  @override
  String agentLogKb(int n) {
    return '$n KB';
  }

  @override
  String get agentLogDetailed => 'Detailed';

  @override
  String get agentLogNow => 'Now';

  @override
  String evSyncDeleted(String who) {
    return '$who deleted their synced connections';
  }

  @override
  String get syncTitle => 'Synced Connections';

  @override
  String get syncFooter =>
      'Your connections are encrypted here with a sync passphrase before they leave this device. The server and its admins can\'t read them. A forgotten passphrase can\'t be recovered.';

  @override
  String get syncBackUp => 'Sync to the Server';

  @override
  String get syncBackUpBody =>
      'Keep an encrypted copy of your connections on the server.';

  @override
  String get syncBackUpNow => 'Sync Now';

  @override
  String get syncPassphrase => 'Sync Passphrase';

  @override
  String syncBackedUp(int version) {
    return 'Synced to the server (version $version).';
  }

  @override
  String get syncRestore => 'Restore from the Server';

  @override
  String get syncRestoreBody =>
      'Bring your connections back from the server, the latest or an earlier version.';

  @override
  String get syncNewest => 'Newest';

  @override
  String get syncNothingTitle => 'Nothing on the Server';

  @override
  String get syncNothingBody =>
      'No copy of your connections is kept on this server yet. Use Sync to the Server first.';

  @override
  String get syncConflictTitle => 'Another Device Backed Up Since';

  @override
  String syncConflictBody(String device, String when) {
    return '$device backed up to the server on $when. Restoring that first keeps what it has. Overwriting replaces it with this device\'s copy (it stays among the earlier versions).';
  }

  @override
  String get syncOverwrite => 'Overwrite';

  @override
  String get syncDelete => 'Delete from the Server';

  @override
  String get syncDeleteBody =>
      'Remove every version kept for you and stop syncing on every device. Each device keeps its own connections; your hosts in the web console and copies in server backups aren\'t touched.';

  @override
  String get syncDeleteSure =>
      'Every version of your connections kept on the server is deleted. Syncing stops on this device now and on your other devices at their next sync, so nothing puts it back. The connections on your devices stay. Not deleted: your hosts in the web console (Show My Hosts in the Web Console keeps those; delete them there), and the copies inside the server\'s own backups, until an admin removes those backups.';

  @override
  String get syncDeleted =>
      'Deleted from the server. Syncing is off on this device; your other devices turn it off at their next sync.';

  @override
  String get syncDeletedElsewhere =>
      'Your synced connections were deleted from the server on another device, so syncing was turned off here. This device keeps its connections. Turn it on again to start a new synced copy.';

  @override
  String syncPassphraseChanged(String device, String when) {
    return 'The sync passphrase was changed on $device on $when. Turn syncing off and on again here with the new one.';
  }

  @override
  String syncHeld(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Hosts Kept',
      one: '1 Host Kept',
    );
    return '$_temp0';
  }

  @override
  String syncHeldBody(String names) {
    return 'Gone from the server all at once without being deleted on another device (a server restored from an older backup does this), so they stay here and went back to the server: $names. Delete any you don\'t want.';
  }

  @override
  String get syncChangePassphrase => 'Change Sync Passphrase';

  @override
  String get syncChangePassphraseBody =>
      'Encrypt what the server keeps with a new passphrase. Your other devices ask for it at their next sync. Earlier versions on the server are deleted, since the old passphrase opens them.';

  @override
  String get syncCurrentPassphrase => 'Current Sync Passphrase';

  @override
  String get syncNewPassphrase => 'New Sync Passphrase';

  @override
  String get syncPassphraseChangedHere =>
      'Sync passphrase changed. Enter the new one on your other devices.';

  @override
  String get syncCurrentWrong =>
      'That isn\'t the passphrase of what the server keeps.';

  @override
  String get syncBackUpUsesPassphrase =>
      'Uses this device\'s sync passphrase. To change it for every device, use Change Sync Passphrase.';

  @override
  String get syncBackUpNotOpened =>
      'That passphrase doesn\'t open the copy on the server, which your other devices use. Enter the one they use, or use Change Sync Passphrase to replace it.';

  @override
  String get syncWrongPassphrase =>
      'The sync passphrase doesn\'t open what\'s on the server. Enter it again in Account > Synced Connections.';

  @override
  String get syncDamaged => 'What the server keeps couldn\'t be read.';

  @override
  String get syncNeedsPassphrase =>
      'Enter the sync passphrase again in Account > Synced Connections.';

  @override
  String get syncOff => 'This server doesn\'t keep synced connections.';

  @override
  String get syncAuto => 'Keep in Sync Automatically';

  @override
  String get syncAutoBody =>
      'Merge changes with the server after you make them, when the app opens and every few minutes. A host changed on two devices keeps the server\'s version until you choose.';

  @override
  String syncStatusAt(String when) {
    return 'Synced $when';
  }

  @override
  String get syncStatusBusy => 'Syncing…';

  @override
  String syncStatusFailed(String why) {
    return 'Not synced: $why';
  }

  @override
  String get syncTurnOn => 'Turn On';

  @override
  String get syncOfferTitle => 'Your Connections Are on This Server';

  @override
  String syncOfferBody(String device, String when) {
    return '$device backed them up on $when. Turn on sync to bring them to this device with your sync passphrase, and keep them in step.';
  }

  @override
  String get syncOfferYes => 'Turn On Sync';

  @override
  String get syncOfferNo => 'Not Now';

  @override
  String get shareLinkTitle => 'Share Link';

  @override
  String shareLinkBody(String name) {
    return 'A link to watch $name, for someone with no account. They see the screen, hear its sound and can\'t touch it. It stops working when time is up, and a session made through it ends then.';
  }

  @override
  String get shareLinkMake => 'Make a Link';

  @override
  String get shareLinkMakeBody =>
      'Watch only, for a while. It\'s copied for you to send.';

  @override
  String get shareLinkMakeCopy => 'Make and Copy';

  @override
  String get shareLinkCopied => 'Link copied. Send it to whoever should watch.';

  @override
  String get shareLinkDialogBody =>
      'Anyone with the link can watch this computer\'s screen and hear its sound until it runs out, one viewer at a time: while they\'re connected nobody else can be, you included. They can\'t use the mouse, keyboard, files or clipboard.';

  @override
  String get shareLinkWorksFor => 'Works For';

  @override
  String get shareLinkAsk => 'Ask at the computer first';

  @override
  String get shareLinkAskBody =>
      'Someone there allows each viewer. Turn it off for a computer nobody sits at.';

  @override
  String shareLinkUntil(String when) {
    return 'Until $when';
  }

  @override
  String shareLinkUsesLeft(String n) {
    return '$n opens left';
  }

  @override
  String get shareLinkNoUsesLeft => 'no opens left';

  @override
  String get shareLinkInUse => 'someone is connected now';

  @override
  String get shareLinkNoAsk => 'no asking';

  @override
  String get shareLinkOff => 'Turn Off';

  @override
  String get shareFor15 => '15 minutes';

  @override
  String get shareFor1h => '1 hour';

  @override
  String get shareFor8h => '8 hours';

  @override
  String get shareFor1d => '1 day';

  @override
  String get shareFor7d => '7 days';

  @override
  String evShareLinkMade(String who, String pc) {
    return '$who made a link to watch $pc';
  }

  @override
  String evShareLinkOff(String who, String pc) {
    return '$who turned off a link to $pc';
  }

  @override
  String evFileDownloaded(String who, String path, String pc) {
    return '$who downloaded $path from $pc';
  }

  @override
  String evFileUploaded(String who, String path, String pc) {
    return '$who sent a file to $path on $pc';
  }

  @override
  String evFolderMade(String who, String path, String pc) {
    return '$who made the folder $path on $pc';
  }

  @override
  String evFileRenamed(String who, String from, String to, String pc) {
    return '$who renamed $from to $to on $pc';
  }

  @override
  String evFileDeleted(String who, String path, String pc) {
    return '$who deleted $path on $pc';
  }

  @override
  String evTerminalOpened(String who, String host, String as, String address) {
    return '$who opened a terminal to $host ($as@$address)';
  }

  @override
  String evFilesOpened(String who, String host, String as, String address) {
    return '$who opened the files on $host ($as@$address)';
  }

  @override
  String evWebTerminalOn(String who) {
    return '$who turned on the web terminal';
  }

  @override
  String evWebTerminalOff(String who) {
    return '$who turned off the web terminal';
  }

  @override
  String evInputBlocked(String viewer, String pc) {
    return '$viewer blocked the keyboard and mouse at $pc';
  }

  @override
  String evInputUnblocked(String viewer, String pc) {
    return '$viewer unblocked the keyboard and mouse at $pc';
  }

  @override
  String evInputTakenBack(String pc) {
    return 'Someone at $pc took back its keyboard and mouse';
  }

  @override
  String evInputUnblockedLeft(String viewer, String pc) {
    return 'The keyboard and mouse at $pc work again: $viewer left';
  }

  @override
  String evInputUnblockedEnded(String pc) {
    return 'The keyboard and mouse at $pc work again';
  }

  @override
  String evBlockInputOn(String who) {
    return '$who let owners and admins block keyboards and mice';
  }

  @override
  String evBlockInputOff(String who) {
    return '$who turned off blocking keyboards and mice';
  }

  @override
  String evPrivacyStarted(String viewer, String pc) {
    return '$viewer turned on Privacy Mode at $pc';
  }

  @override
  String evPrivacyEnded(String viewer, String pc) {
    return '$viewer turned off Privacy Mode at $pc';
  }

  @override
  String evPrivacyEndedThere(String pc) {
    return 'Privacy Mode ended at $pc with Ctrl+Alt+Del there, and it locked';
  }

  @override
  String evPrivacyEndedLeft(String viewer, String pc) {
    return 'Privacy Mode ended as $viewer left $pc, which locked first';
  }

  @override
  String evPrivacyEndedDropped(String viewer, String pc) {
    return 'Privacy Mode ended as $viewer\'s connection to $pc dropped and didn\'t come back; it locked first';
  }

  @override
  String evPrivacyEndedStopped(String pc) {
    return 'Privacy Mode ended as the agent on $pc stopped; it locked first';
  }

  @override
  String evForwardStarted(
    String viewer,
    String local,
    String target,
    String pc,
  ) {
    return '$viewer forwarded port $local to $target on $pc';
  }

  @override
  String evForwardStartedAt(
    String viewer,
    String local,
    String target,
    String addresses,
    String pc,
  ) {
    return '$viewer forwarded port $local to $target ($addresses) on $pc';
  }

  @override
  String evForwardStopped(
    String viewer,
    String local,
    String target,
    String pc,
  ) {
    return '$viewer stopped forwarding port $local to $target on $pc';
  }

  @override
  String evPrinted(String viewer, String name, String pc) {
    return '$viewer printed $name from $pc';
  }

  @override
  String evPrintedPages(String viewer, String name, int count, String pc) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$viewer printed $name ($_temp0) from $pc';
  }

  @override
  String evSessionJoined(String viewer, String pc) {
    return '$viewer joined the session on $pc';
  }

  @override
  String evControlAsked(String viewer, String pc) {
    return '$viewer asked for control of $pc';
  }

  @override
  String evControlGiven(String by, String pc, String viewer) {
    return '$by gave control of $pc to $viewer';
  }

  @override
  String evControlTaken(String viewer, String pc) {
    return '$viewer took control of $pc';
  }

  @override
  String evControlReleased(String viewer, String pc) {
    return '$viewer stopped controlling $pc';
  }

  @override
  String evViewerRemoved(String by, String viewer, String pc) {
    return '$by removed $viewer from $pc';
  }

  @override
  String evPrivacyModeOn(String who) {
    return '$who let owners and admins use Privacy Mode';
  }

  @override
  String evPrivacyModeOff(String who) {
    return '$who turned off Privacy Mode';
  }

  @override
  String evPicturesOn(String who) {
    return '$who turned on computer pictures';
  }

  @override
  String evPicturesOff(String who) {
    return '$who turned off computer pictures and deleted them';
  }

  @override
  String evRemoteDesktopOpened(String who, String host) {
    return '$who opened the remote desktop $host';
  }

  @override
  String get syncWeb => 'Show My Hosts in the Web Console';

  @override
  String get syncWebBody =>
      'Keeps your SSH, VNC and RDP hosts and the ones saved in the server\'s web console the same list, both ways. The server sees where each host is and its user name, never passwords or keys.';

  @override
  String get statsDropped => 'Dropped';

  @override
  String get statsGaps => 'Gaps';

  @override
  String get statsDecode => 'Decode';

  @override
  String get statsWhyDecode =>
      'This device can\'t decode as fast as pictures arrive: a lower frame rate or a smaller picture helps.';

  @override
  String syncConflicts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Changes to Review',
      one: '1 Change to Review',
    );
    return '$_temp0';
  }

  @override
  String get syncConflictsBody =>
      'A host was changed here and on the server. The server\'s version is in place until you choose.';

  @override
  String get syncConflictsTitle => 'Changes to Review';

  @override
  String get syncConflictsNone => 'Nothing to review.';

  @override
  String get syncConflictsIntro =>
      'These hosts were changed here and on the server since they last matched. The server\'s version is in place now. Choose what to keep.';

  @override
  String get syncConflictThis => 'this device';

  @override
  String get syncConflictServer => 'server';

  @override
  String get syncKeepMine => 'Use This Device\'s';

  @override
  String get syncKeepServer => 'Use the Server\'s';

  @override
  String get syncKeepBoth => 'Keep Both';

  @override
  String get syncAppSettings => 'Sync App Settings';

  @override
  String get syncAppSettingsBody =>
      'Keeps your look, wake, session and terminal choices the same on every device you sync, the newest choice winning. Things that depend on a device (text and terminal font size, touch aids, folders, the app lock, the account signed in) stay per device.';

  @override
  String get hostsGroupShare => 'Share Hosts in Group';

  @override
  String shareFolderTitle(String name) {
    return 'Share $name';
  }

  @override
  String get shareFolderBody =>
      'Everyone you share this group with can open every host in it in the web console, including ones you add later, with their own password.';

  @override
  String get shareFolderEveryone => 'Everyone on this server';

  @override
  String get shareHostBody =>
      'People you share this host with can open it, in the web console and in the app. Each types their own password.';

  @override
  String get hostsSharedWithYou => 'Shared With You';

  @override
  String hostSharedBy(String owner) {
    return 'Shared by $owner';
  }

  @override
  String hostBelongsTo(String owner) {
    return 'Belongs to $owner';
  }

  @override
  String get hostsSelect => 'Select';

  @override
  String get hostEndHelpSession => 'End Help Session';

  @override
  String get hostsSelectAll => 'Select All';

  @override
  String get hostsHelpSessions => 'Help Sessions';

  @override
  String hostsOwnersComputers(String owner) {
    return '$owner\'s Computers';
  }

  @override
  String get hostsAddChoose => 'Add';

  @override
  String get hostsAddComputerBody =>
      'Install Periscope on it: the best picture, from anywhere.';

  @override
  String get hostsAddHostBody =>
      'An RDP, VNC or SSH machine, with nothing to install.';

  @override
  String get hostsImportBody =>
      'Exported from this app or another, or a Periscope backup.';

  @override
  String get hostsFindOnNetwork => 'Find on This Network';

  @override
  String get hostsFindOnNetworkBody =>
      'Machines answering on this network, to add.';

  @override
  String get statusAll => 'All';

  @override
  String get statusInUse => 'In Use';

  @override
  String get hostsStatus => 'Status';

  @override
  String get hostShared => 'Shared';

  @override
  String hostSharedReadOnly(String owner) {
    return '$owner shared this host with you. Save a copy to change it.';
  }

  @override
  String get hostSaveCopy => 'Save a Copy';

  @override
  String hostSavedCopy(String name) {
    return 'Saved a copy of $name to your hosts.';
  }

  @override
  String get deviceFeatures => 'Features';

  @override
  String get serverAddressesTitle => 'Server Addresses';

  @override
  String get serverAddressHomeLabel => 'Home Address';

  @override
  String get serverAddressRemoteLabel => 'Remote Address';

  @override
  String get serverAddressHomeHint => 'http://192.168.1.10:8080';

  @override
  String get serverAddressRemoteHint => 'https://periscope.example.com';

  @override
  String get serverAddressHelp =>
      'Periscope uses the Home address on your home network and the Remote address everywhere else, switching by itself. Leave Home blank to always use the Remote address.';

  @override
  String get serverAddressHome => 'Home';

  @override
  String get serverAddressRemote => 'Remote';

  @override
  String serverSignedOutAt(String address) {
    return '$address says this device is signed out.';
  }

  @override
  String get serverSignedOutTitle => 'Signed Out';

  @override
  String serverSignedOutBody(String address) {
    return '$address no longer accepts this device\'s sign-in. Sign in again; your hosts and settings stay as they are.';
  }

  @override
  String get serverSignInAgain => 'Sign In Again';

  @override
  String get serverGroup => 'Server';

  @override
  String serverBannerSignedOut(String server) {
    return '$server has signed this device out.';
  }

  @override
  String serverBannerOffline(String server) {
    return 'Couldn\'t reach $server.';
  }

  @override
  String get hostComputerPage => 'Computer Page';

  @override
  String filesHomeServer(String server) {
    return 'On $server';
  }

  @override
  String get hostAlsoSaved => 'Also Saved on This Device';

  @override
  String hostViaServer(String server) {
    return 'Connect Through $server';
  }

  @override
  String hostViaServerBody(String name) {
    return '$name is on, and reachable from anywhere';
  }

  @override
  String get editorWebPrivate => 'Keep Off the Web Console';

  @override
  String get editorWebPrivateBody =>
      'Don\'t show this host in the server\'s web console, for one only this device can reach or one you\'d rather the server not list.';

  @override
  String get syncWebOfferTitle => 'Show Your Hosts in the Web Console?';

  @override
  String get syncWebOfferBody =>
      'Open your SSH, VNC and RDP hosts from the browser too. The server sees where each host is and its user name, never passwords or keys, and it makes the connection itself, so it has to be able to reach them. Keep any host off with Keep Off the Web Console in its settings. You can change this in Account > Synced Connections.';

  @override
  String get syncWebOfferNo => 'Not Now';

  @override
  String get syncWebOfferYes => 'Show My Hosts';

  @override
  String get evBackupScheduled => 'The server made a scheduled backup';

  @override
  String evBackupMade(String who) {
    return '$who made a backup';
  }

  @override
  String evBackupOff(String who) {
    return '$who turned off scheduled backups';
  }

  @override
  String evBackupSchedule(
    String who,
    String schedule,
    String time,
    String zone,
    String keep,
  ) {
    return '$who set backups to $schedule at $time $zone, keeping $keep';
  }

  @override
  String evBackupDeleted(String who) {
    return '$who deleted a backup';
  }

  @override
  String evBackupRestored(String who, String name) {
    return '$who restored the server from a backup ($name)';
  }

  @override
  String evBackupTokenMade(String who) {
    return '$who made a token for copies elsewhere';
  }

  @override
  String evBackupTokenReplaced(String who) {
    return '$who made a new token for copies elsewhere (the old one stopped working)';
  }

  @override
  String evBackupTokenOff(String who) {
    return '$who turned off copies elsewhere';
  }

  @override
  String get evBackupPulled =>
      'A backup was fetched with the token for copies elsewhere';

  @override
  String evBackupDownloaded(String who, String name) {
    return '$who downloaded a backup ($name)';
  }

  @override
  String evBackupDownloadedLocked(String who, String name) {
    return '$who downloaded a backup, locked with a passphrase ($name)';
  }

  @override
  String evJoinedSso(String who, String role, String sso) {
    return '$who joined, as $role, added by $sso';
  }

  @override
  String evRoleBySso(String person, String role, String sso) {
    return '$person was made $role by a claim from $sso';
  }

  @override
  String get mhTitle => 'Host Sync History';

  @override
  String get mhLink => 'What Sync Changed';

  @override
  String get mhLinkBody =>
      'Edits that came in from the web console, went to it, or clashed, and which won';

  @override
  String get mhEmpty =>
      'Nothing yet. When a host changes on the web console or here, or is edited in both places, it shows here.';

  @override
  String mhIn(String host, String fields) {
    return '$host: $fields changed on the web console and came in';
  }

  @override
  String mhOut(String host, String fields) {
    return '$host: $fields changed here and went to the web console';
  }

  @override
  String mhAddedDevice(String host) {
    return '$host was added here and sent to the web console';
  }

  @override
  String mhAddedWeb(String host) {
    return '$host was added on the web console and came in';
  }

  @override
  String mhRemovedDevice(String host) {
    return '$host was deleted here, so it was removed from the web console';
  }

  @override
  String mhRemovedWeb(String host) {
    return '$host was deleted on the web console, so it was removed here';
  }

  @override
  String mhKeptDevice(String host) {
    return '$host was deleted on the web console but edited here, so it stays';
  }

  @override
  String mhKeptWeb(String host) {
    return '$host was deleted here but edited on the web console, so it stays';
  }

  @override
  String mhClash(String host, String field) {
    return '$host: $field';
  }

  @override
  String mhClashKept(String side, String kept, String other) {
    return 'Kept $side: “$kept”. Not kept: “$other”.';
  }

  @override
  String get mhSideDevice => 'this device\'s';

  @override
  String get mhSideWeb => 'the web console\'s';

  @override
  String mhWhyTime(String keptAt, String otherAt) {
    return 'Its edit was newer ($keptAt; the other $otherAt).';
  }

  @override
  String get mhWhyTie =>
      'The two edits can\'t be told apart by time, so the web console\'s was kept: it\'s the one copy every device shares.';

  @override
  String get mhUseDevice => 'Use This Device\'s';

  @override
  String get mhUseWeb => 'Use the Web Console\'s';

  @override
  String get mhUndone => 'Turned around';

  @override
  String get mhClear => 'Clear History';

  @override
  String get mhNone => 'none';

  @override
  String get mhOn => 'on';

  @override
  String get mhOff => 'off';

  @override
  String get mhFieldLabel => 'Name';

  @override
  String get mhFieldProtocol => 'Type';

  @override
  String get mhFieldAddress => 'Address';

  @override
  String get mhFieldPort => 'Port';

  @override
  String get mhFieldUsername => 'User';

  @override
  String get mhFieldGroup => 'Group';

  @override
  String get mhFieldAuth => 'Sign-In Security';

  @override
  String get mhFieldQuality => 'Quality';

  @override
  String get mhFieldLayout => 'Keyboard Layout';

  @override
  String get mhFieldSize => 'Desktop Size';

  @override
  String get mhFieldWallpaper => 'Wallpaper';

  @override
  String get mhFieldAnimations => 'Animations';

  @override
  String get mhFieldVisualStyles => 'Visual Styles';

  @override
  String get mhFieldFontSmoothing => 'Font Smoothing';

  @override
  String get mhFieldGateway => 'Gateway';

  @override
  String get mhFieldGatewayUser => 'Gateway User';

  @override
  String get mhFieldSound => 'Sound';

  @override
  String get mhFieldDrive => 'Shared Files';

  @override
  String get mhFieldViewOnly => 'View Only';

  @override
  String get mhFieldMac => 'MAC Address';

  @override
  String get mhFieldWakeVia => 'Wake Through';

  @override
  String get mhFieldFavorite => 'Favorite';

  @override
  String get mhFieldNotes => 'Notes';

  @override
  String get mhFieldTags => 'Tags';

  @override
  String get manageBackups => 'Server Backups';

  @override
  String get serverSectionGeneral => 'General';

  @override
  String get serverSectionGeneralBody => 'Its name';

  @override
  String get serverSectionSignIn => 'Sign-In';

  @override
  String get serverSectionSignInBody =>
      'Password policy, single sign-on and password sign-in';

  @override
  String get serverSectionNotifications => 'Notifications';

  @override
  String get serverSectionNotificationsBody =>
      'Email, and alerts when a computer goes offline';

  @override
  String get serverSectionFeatures => 'Features';

  @override
  String get serverSectionFeaturesBody =>
      'The web terminal, computer pictures, Privacy Mode, Run Command, recordings and more';

  @override
  String get serverSectionConnection => 'Connection';

  @override
  String get serverSectionConnectionBody => 'Its address and relay';

  @override
  String get serverSectionDiagnostics => 'Diagnostics';

  @override
  String get serverSectionDiagnosticsBody =>
      'The server log, and where it keeps its files';

  @override
  String get adminFolders => 'Where It Keeps Its Files';

  @override
  String get manageBackupsBody =>
      'A copy of everything the server keeps, on a schedule or now';

  @override
  String get bkIntro =>
      'A copy of everything this server keeps: people, computers, hosts, settings and Activity, and each person\'s encrypted synced connections. A backup holds password hashes and sign-in secrets, so treat the files like the server itself.';

  @override
  String get bkLocked =>
      'The schedule is set by the server\'s environment (PERISCOPE_BACKUP_...), so it can\'t be changed here.';

  @override
  String get bkSchedule => 'Schedule';

  @override
  String get bkOff => 'Off';

  @override
  String get bkDaily => 'Daily';

  @override
  String get bkWeekly => 'Weekly';

  @override
  String get bkMonthly => 'Monthly';

  @override
  String bkTime(String zone) {
    return 'Time ($zone)';
  }

  @override
  String bkTimeValue(String time, String zone, String local) {
    return '$time $zone ($local here)';
  }

  @override
  String get bkKeep => 'Keep the Last';

  @override
  String bkKeepValue(String n) {
    return '$n backups';
  }

  @override
  String get bkKeepAsk => 'Keep how many backups? (1 to 99)';

  @override
  String get bkKeepHint =>
      'Counts scheduled backups. Back Up Now and the copy each restore makes first keep their own last 5, so they never push these out.';

  @override
  String bkFailed(String why) {
    return 'The last backup failed: $why';
  }

  @override
  String get bkKept => 'Kept Backups';

  @override
  String get bkNone => 'No backups yet. Back up now, or turn on a schedule.';

  @override
  String get bkDownloadTitle => 'Download Backup';

  @override
  String get bkDownloadBody =>
      'Lock it with a passphrase to keep it safe wherever it\'s stored, or leave the passphrase empty to download it as it is. Nobody can recover a forgotten passphrase: without it, the file can\'t be restored.';

  @override
  String get bkPassphraseOptional => 'Passphrase (Optional)';

  @override
  String get bkPassphraseAgain => 'Passphrase Again';

  @override
  String get bkPassphraseMismatch => 'The passphrases don\'t match.';

  @override
  String bkPassphraseShort(int n) {
    return 'At least $n characters: this file holds every password hash and sign-in secret on the server.';
  }

  @override
  String get bkGeneratedNote =>
      'Keep it somewhere safe, such as a password manager. Nobody can recover it, and without it this backup can\'t be restored.';

  @override
  String get bkLockedTitle => 'Locked Backup';

  @override
  String get bkLockedBody =>
      'This backup is locked with a passphrase. Enter it to restore.';

  @override
  String get bkPassphrase => 'Passphrase';

  @override
  String get bkPull => 'Copies Elsewhere';

  @override
  String get bkPullIntro =>
      'A cron job or another computer can fetch a fresh backup with a token, to keep copies away from this server.';

  @override
  String bkPullUsed(String when, String ago) {
    return 'Token made $when, last used $ago.';
  }

  @override
  String bkPullUnused(String when) {
    return 'Token made $when, not used yet.';
  }

  @override
  String get bkPullMake => 'Make Token';

  @override
  String get bkPullRemake => 'Make a New Token';

  @override
  String get bkPullOff => 'Turn Off';

  @override
  String get bkPullMadeTitle => 'Token for Copies Elsewhere';

  @override
  String get bkPullMadeBody =>
      'Copy it now: it isn\'t shown again. Anything with it can fetch a backup of everything on this server, so keep it as safe as the backups. Fetch one with:';

  @override
  String get bkPullCommand => 'Fetch Command';

  @override
  String get bkPullRemakeTitle => 'Make a New Token?';

  @override
  String get bkPullRemakeBody =>
      'The current token stops working, so anything fetching with it needs the new one.';

  @override
  String get bkPullOffTitle => 'Turn Off Copies Elsewhere?';

  @override
  String get bkPullOffBody =>
      'The token stops working, so anything fetching with it stops too.';

  @override
  String get bkNow => 'Back Up Now';

  @override
  String get bkNowBody => 'Makes a copy right away';

  @override
  String get bkNowDone => 'Backed up.';

  @override
  String get bkFromFile => 'Restore from File';

  @override
  String get bkFromFileBody => 'A backup you downloaded earlier';

  @override
  String bkRowInfo(String ago, String size) {
    return '$ago, $size';
  }

  @override
  String get bkMadeManual => 'made with Back Up Now';

  @override
  String get bkMadeRestore => 'made before a restore';

  @override
  String get bkDownload => 'Download';

  @override
  String get bkRestore => 'Restore';

  @override
  String get bkDelete => 'Delete';

  @override
  String bkSaved(String name) {
    return 'Saved $name';
  }

  @override
  String get bkFileType => 'Periscope Server Backup';

  @override
  String get bkRestoreTitle => 'Restore This Backup?';

  @override
  String bkRestoreBody(String when) {
    return 'Everything on the server goes back to how it was on $when: people, computers, hosts and settings. Anything changed since is lost, and everyone is signed out (computers reconnect by themselves). What was ended since comes back as it was then: deploy keys, share links, invites and people removed since. Apps that sync merge their connections back in, so none are lost. The server backs itself up first, so this can be undone, and restarts for a few seconds: it needs to be set to restart on its own.';
  }

  @override
  String get bkRestoreFileTitle => 'Restore from This File?';

  @override
  String bkRestoreFileBody(String name, String size) {
    return 'Everything on the server is replaced with what\'s in $name ($size). Anything changed since it was made is lost, and everyone is signed out. What was ended since comes back as it was then: deploy keys, share links, invites and people removed since. Apps that sync merge their connections back in, so none are lost. The server backs itself up first, checks the file before it does anything, and restarts for a few seconds.';
  }

  @override
  String get bkDeleteTitle => 'Delete This Backup?';

  @override
  String bkDeleteBody(String when) {
    return 'The backup from $when is removed from the server for good.';
  }

  @override
  String get bkRestoring =>
      'Restoring. The server is backing itself up first, then restarting.';

  @override
  String get bkRestarting => 'Restarting the server. This takes a few seconds.';

  @override
  String get bkRestored =>
      'The server is back with the restored data. Sign in again to carry on.';

  @override
  String get bkNotBack =>
      'The server hasn\'t come back. Start it again if it doesn\'t restart by itself.';

  @override
  String get syncGenerate => 'Generate a Strong One';

  @override
  String get syncGeneratedNote =>
      'Write this down or keep it in a password manager. Nobody, including the server\'s admins, can reset it, and without it the synced connections can\'t be opened.';

  @override
  String get syncKeyLink => 'Sync Passphrase';

  @override
  String get syncKeyLinkBody =>
      'See it to keep it safe, or to type it on another device';

  @override
  String get syncKeyTitle => 'Your Sync Passphrase';

  @override
  String get syncKeyBody =>
      'This opens your synced connections on any device. Keep a copy somewhere safe: nobody, including the server\'s admins, can reset it.';

  @override
  String get syncKeyNone =>
      'This device doesn\'t have it saved. Turn on syncing or back up to set one.';

  @override
  String get syncKeySave => 'Save to File';

  @override
  String get syncKeyCopy => 'Copy';

  @override
  String get syncKeyCopied => 'Copied';

  @override
  String get syncKeyFileType => 'Text File';

  @override
  String mhTrustIn(String host) {
    return '$host: the key you trusted on the web console is now trusted here too';
  }

  @override
  String mhTrustOut(String host) {
    return '$host: the key you trusted here is now trusted on the web console too';
  }

  @override
  String mhTrustDiffers(String host) {
    return '$host: this device and the web console trust different keys. Each keeps its own, and asks if the host\'s key doesn\'t match it.';
  }

  @override
  String get mhFieldMicrophone => 'Microphone';

  @override
  String evPowerSleep(String who, String pc) {
    return '$who put $pc to sleep';
  }

  @override
  String evPowerRestart(String who, String pc) {
    return '$who restarted $pc';
  }

  @override
  String evPowerShutDown(String who, String pc) {
    return '$who shut down $pc';
  }

  @override
  String evPowerSleepAsked(String who, String pc) {
    return '$who asked $pc to go to sleep; it went offline before answering';
  }

  @override
  String evPowerRestartAsked(String who, String pc) {
    return '$who asked $pc to restart; it went offline before answering';
  }

  @override
  String evPowerShutDownAsked(String who, String pc) {
    return '$who asked $pc to shut down; it went offline before answering';
  }

  @override
  String mhBlocked(String count) {
    return '$count hosts are gone from the web console, which looks like a server that was reset or restored, not that many deletions. They stay here and go back to it.';
  }

  @override
  String get sessionRecordSession => 'Record Session';

  @override
  String get sessionStopRecording => 'Stop Recording';

  @override
  String get sessionRecordingAgent =>
      'Recording. The computer shows a notice that you are. Stop it from the More menu; the file is saved on this device.';

  @override
  String get sessionRecording =>
      'Recording. Stop it from the More menu; the file is saved on this device.';

  @override
  String sessionRecordingFailed(String error) {
    return 'Couldn\'t start recording ($error).';
  }

  @override
  String get sessionVideoWhileRecording =>
      'Stop recording first: a recording keeps one video format.';

  @override
  String sessionRecordingSaved(String where) {
    return 'Recording saved to $where';
  }

  @override
  String sessionRecordingNotSaved(String error) {
    return 'Couldn\'t save the recording: $error';
  }

  @override
  String sessionRecordingBadge(String time) {
    return 'Recording $time';
  }

  @override
  String sessionFramePacing(String mode) {
    return 'Frame Pacing: $mode';
  }

  @override
  String sessionFramePacingNotice(String mode, String about) {
    return 'Frame Pacing: $mode. $about';
  }

  @override
  String get pacingLowest => 'Lowest Latency';

  @override
  String get pacingLowestAbout => 'Each frame shows the moment it arrives.';

  @override
  String get pacingBalanced => 'Balanced';

  @override
  String get pacingBalancedAbout =>
      'A couple of frames of cushion against a bumpy network.';

  @override
  String get pacingSmooth => 'Smoothest';

  @override
  String get pacingSmoothAbout => 'Smooth motion first, at the cost of delay.';

  @override
  String sessionVideo(String codec) {
    return 'Video: $codec';
  }

  @override
  String sessionVideoNotice(String codec, String about) {
    return 'Video: $codec. $about';
  }

  @override
  String get videoAutomatic => 'Automatic';

  @override
  String get videoAutomaticAbout =>
      'H.265 where this device and the computer both do it, else H.264.';

  @override
  String get videoH264About => 'Works everywhere.';

  @override
  String get videoH265About =>
      'Less bandwidth for the same picture, where this device decodes it.';

  @override
  String get settingsVideoCodecH265 => 'H.265';

  @override
  String get sessionCopyRemoteClipboard => 'Copy the Computer\'s Clipboard';

  @override
  String get sessionCopied => 'Copied.';

  @override
  String get sessionMicOn => 'Send Microphone (On)';

  @override
  String get sessionMicMuted => 'Send Microphone (Muted)';

  @override
  String get sessionMicWaiting =>
      'Send Microphone (Waiting for the Computer to Ask)';

  @override
  String get terminalSmallerText => 'Smaller Text';

  @override
  String get terminalSmallerTextShort => 'A−';

  @override
  String get terminalLargerText => 'Larger Text';

  @override
  String get terminalLargerTextShort => 'A+';

  @override
  String get terminalColorScheme => 'Color Scheme';

  @override
  String get terminalCopySelection => 'Copy Selection';

  @override
  String get terminalPaste => 'Paste';

  @override
  String get terminalClearScreen => 'Clear Screen';

  @override
  String get terminalSelectFirst => 'Select some text first.';

  @override
  String get terminalCopied => 'Copied.';

  @override
  String get serverSectionOverview => 'Overview';

  @override
  String healthNeedsYou(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things need you',
      one: '1 thing needs you',
    );
    return '$_temp0';
  }

  @override
  String get healthAllSet => 'Nothing needs you.';

  @override
  String healthOnline(int online, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total computers',
      one: '1 computer',
    );
    return '$online of $_temp0 online';
  }

  @override
  String healthInUse(int count) {
    return '$count in use';
  }

  @override
  String healthPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
    );
    return '$_temp0';
  }

  @override
  String get healthAddress => 'Public Address';

  @override
  String get healthAddressUnset =>
      'Not set. Links go out with the address each page was opened at.';

  @override
  String get healthRelay => 'Relay';

  @override
  String healthRelayLast(String when) {
    return 'On. Last carried a connection $when.';
  }

  @override
  String get healthRelayUnused =>
      'On. No connection has gone through it since the server started.';

  @override
  String get healthRelayOff =>
      'Off. A computer away from home needs a direct path.';

  @override
  String get healthEmail => 'Email';

  @override
  String get healthEmailOn =>
      'Set up. Invites, reset links and alerts can be emailed.';

  @override
  String get healthEmailOff =>
      'Not set up. Invite and reset links are passed on by hand.';

  @override
  String get healthAlerts => 'Offline Alerts';

  @override
  String healthAlertsOn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'On, for $count computers.',
      one: 'On, for 1 computer.',
      zero: 'On. No computer is watched yet.',
    );
    return '$_temp0';
  }

  @override
  String healthAlertsNowhere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count computers are watched, but alerts go nowhere.',
      one: '1 computer is watched, but alerts go nowhere.',
    );
    return '$_temp0';
  }

  @override
  String get healthAlertsOff => 'Off. No computer is watched.';

  @override
  String get healthBackupsOff =>
      'No schedule. Nothing\'s backed up unless you make one.';

  @override
  String healthBackupsLast(String schedule, String when) {
    return '$schedule. Last made $when.';
  }

  @override
  String healthBackupsNone(String schedule) {
    return '$schedule. None made yet.';
  }

  @override
  String healthBackupsOverdue(String schedule) {
    return '$schedule, but the last one due wasn\'t made.';
  }

  @override
  String healthBackupsFailed(String error) {
    return 'The last backup failed: $error';
  }

  @override
  String get healthAgents => 'Agents';

  @override
  String get healthAgentsCurrent => 'Every computer\'s agent is up to date.';

  @override
  String healthAgentsBehind(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count computers have an out-of-date agent.',
      one: '1 computer has an out-of-date agent.',
    );
    return '$_temp0';
  }

  @override
  String get healthAgentsNone => 'No computers yet.';

  @override
  String healthAgentsUnchecked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count computers\' agents can\'t be checked: no download for their system here, or they haven\'t said which build they run.',
      one: '1 computer\'s agent can\'t be checked: no download for its system here, or it hasn\'t said which build it runs.',
    );
    return '$_temp0';
  }

  @override
  String get healthTwoStep => 'Two-Step for Admins';

  @override
  String get healthTwoStepAll =>
      'Every admin who signs in with a password has it on.';

  @override
  String healthTwoStepMissing(int count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$names sign in without it.',
      one: '$names signs in without it.',
    );
    return '$_temp0';
  }

  @override
  String get healthTwoStepNoPasswords =>
      'Password sign-in is off, so your provider\'s sign-in decides.';

  @override
  String get healthPasswords => 'Password Policy';

  @override
  String get healthPasswordsStrong =>
      'Strong. Easy-to-guess passwords are turned down.';

  @override
  String get healthPasswordsStandard =>
      'Standard. At least 10 characters, guessable or not.';

  @override
  String get healthBuilds => 'Agent Downloads';

  @override
  String get healthBuildsAll => 'Linux x86_64, Linux aarch64 and Windows x64.';

  @override
  String healthBuildsMissing(String platforms) {
    return 'None for $platforms. Those computers can\'t be added or updated.';
  }

  @override
  String get healthBuildsNone => 'None. No computer can be added or updated.';

  @override
  String get healthDisk => 'Disk Space';

  @override
  String healthDiskFree(String free, String total) {
    return '$free free of $total.';
  }

  @override
  String healthDiskLow(String free, String total) {
    return '$free free of $total. Backups and the database need room to grow.';
  }

  @override
  String get sessionAuthHint =>
      'Automatic tries the strongest first. If the host says it can\'t find the user, or refuses, try TLS Only. Save it on the host under Edit.';

  @override
  String get sessionBrowserRefused => 'The browser didn\'t allow that.';

  @override
  String get sessionCantRecord => 'This browser can\'t record.';

  @override
  String get sessionClipboardBlocked =>
      'The browser didn\'t allow reading your clipboard.';

  @override
  String get sessionClipboardEmpty => 'Your clipboard has no text.';

  @override
  String get sessionClipboardSent =>
      'Clipboard sent. Paste on the computer with Ctrl+V.';

  @override
  String get sessionConnectionLost => 'The connection was lost.';

  @override
  String get sessionConnectionLostReconnecting =>
      'Connection lost. Reconnecting';

  @override
  String get sessionDomainOptional => 'Domain (Optional)';

  @override
  String get sessionEndedDetail => 'The session ended.';

  @override
  String get sessionExitFullScreen => 'Exit Full Screen';

  @override
  String sessionFilesSentToDrive(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files sent to the Periscope drive on the computer.',
      one: 'Sent to the Periscope drive on the computer.',
    );
    return '$_temp0';
  }

  @override
  String get sessionFullScreen => 'Full Screen';

  @override
  String sessionFullScreenFailed(String error) {
    return 'Couldn\'t go full screen ($error).';
  }

  @override
  String get sessionHideToolbar => 'Hide Toolbar';

  @override
  String get sessionHostGone => 'That host isn\'t there.';

  @override
  String get sessionInfoComputer => 'Computer';

  @override
  String get sessionInfoPicture => 'Picture';

  @override
  String sessionInfoPictureRate(int fps, String rate) {
    return '$fps fps, $rate from the server';
  }

  @override
  String get sessionInfoThroughServer => 'Through the server';

  @override
  String get sessionInfoThroughServerTls =>
      'Through the server, encrypted (TLS)';

  @override
  String get sessionMicBlocked =>
      'The browser blocked the microphone, so the computer hears nothing.';

  @override
  String get sessionMicUnavailable => 'No microphone could be opened.';

  @override
  String get sessionMouseCapturedEsc =>
      'Mouse captured. Press Esc to let it go.';

  @override
  String get sessionMouseNotCaptured =>
      'The browser didn\'t capture the mouse.';

  @override
  String get sessionMuteMicrophone => 'Mute Microphone';

  @override
  String get sessionNothingKept =>
      'Nothing you type here is saved. It goes to the server only to sign in, and stays in this tab only to sign in again if the connection drops.';

  @override
  String sessionPipFailed(String error) {
    return 'Couldn\'t start picture-in-picture ($error).';
  }

  @override
  String get sessionReconnected => 'Reconnected.';

  @override
  String get sessionScreenshotDownloaded => 'Screenshot saved.';

  @override
  String get sessionSendMyClipboard => 'Send My Clipboard';

  @override
  String sessionClipboardTooLarge(String host) {
    return 'That\'s too much text to send to $host\'s clipboard (100,000 characters at most), so it keeps what it had.';
  }

  @override
  String sessionFullScreenKeys(String host) {
    return 'Your shortcuts (Alt+Tab, the Windows key) now go to $host. Hold Esc to leave full screen.';
  }

  @override
  String sessionPasteNotShared(String host) {
    return 'This browser didn\'t share what you copied, so $host pastes what it had. Type Clipboard Text (in More) types it instead.';
  }

  @override
  String get sessionSharedFilesBody =>
      'On the computer this is the drive \"Periscope\". It\'s deleted when you disconnect.';

  @override
  String get sessionSharedFilesEmpty =>
      'Nothing yet. Files the computer saves to the Periscope drive show up here.';

  @override
  String get sessionSharedFilesHint =>
      '(a drive named Periscope on the computer)';

  @override
  String get sessionTouchDirectHint => 'Direct: touch where you mean.';

  @override
  String get sessionTouchTrackpadHint =>
      'Trackpad: drag to move, tap to click, two fingers to right-click or scroll.';

  @override
  String get sessionTypeOnComputer => 'Type on the Computer';

  @override
  String get sessionUnmuteMicrophone => 'Unmute Microphone';

  @override
  String get sessionUploadBrokeOff => 'The upload broke off.';

  @override
  String get sessionUploadFailed => 'The upload failed.';

  @override
  String get sshChooseKeyFile => 'Choose Key File';

  @override
  String get sshNothingKept =>
      'Nothing you type here is saved. It goes to the server only to sign in.';

  @override
  String get sshPassphraseOptional => 'Passphrase (If It Has One)';

  @override
  String get sshPromptAnswer => 'Answer';

  @override
  String get sshSignInWith => 'Sign In With';

  @override
  String get sshThisHost => 'this host';

  @override
  String terminalAnotherSession(String name) {
    return 'Another Session on $name';
  }

  @override
  String terminalCloseTab(String name) {
    return 'Close $name';
  }

  @override
  String get terminalCopyBlocked =>
      'The browser wouldn\'t copy. Use Ctrl+Shift+C.';

  @override
  String get terminalFindShortcut => 'Find in Terminal (Ctrl+Shift+F)';

  @override
  String get terminalFullScreenFailed =>
      'This browser won\'t go full screen here.';

  @override
  String get terminalNewSession => 'New Session';

  @override
  String get terminalNothingKept =>
      'Nothing you type here is saved. It goes to the server only to sign in, and this page keeps it only to open more sessions to this host until you leave.';

  @override
  String get terminalPasteBlocked =>
      'The browser wouldn\'t paste. Use Ctrl+Shift+V.';

  @override
  String get terminalTextAndColors => 'Text and Colors';

  @override
  String get wakeFlowCopyFailed => 'Couldn\'t copy.';

  @override
  String wakeFlowLoginNote(String router) {
    return '$router wakes it from its own network. Sign in to it; this isn\'t saved.';
  }

  @override
  String wakeFlowLoginTitle(String host) {
    return 'Wake $host';
  }

  @override
  String get wakeFlowSignInToWake => 'Sign in to wake it.';

  @override
  String get wakeFlowTrustAndWake => 'Trust and Wake';

  @override
  String wakeFlowViaGone(String host) {
    return 'The host $host is woken through isn\'t there any more. Change Wake Through in Edit.';
  }

  @override
  String get addComputerAdded => 'Computer Added';

  @override
  String get addComputerAdminsOnly => 'Admins';

  @override
  String get addComputerGroupHint =>
      'Groups keep computers together: Home, Office, Family.';

  @override
  String get addComputerMaking => 'Making the install link…';

  @override
  String get addComputerManyBody =>
      'A deploy key adds any number of computers with one install command, for a script or everyone\'s laptops. Make one on the Deploy page, where you can also limit how many computers and for how long.';

  @override
  String get addComputerOpenDeploy => 'Open Deploy';

  @override
  String get addComputerOrOpenLink => 'Or Open This Link';

  @override
  String get addComputerOrRunThere => 'Or Run This There';

  @override
  String get addComputerRunHere =>
      'Run this on this computer: it downloads the agent and joins this server.';

  @override
  String get addComputerSendLink =>
      'Send this link to the other computer, or open it there. The page it opens walks through the rest.';

  @override
  String get addComputerThis => 'This Computer';

  @override
  String get addComputerWhenConnects => 'When Someone Connects';

  @override
  String get addComputerWhich => 'Which Computer';

  @override
  String addComputerWorksOnce(String until) {
    return 'Works once, for one computer, $until.';
  }

  @override
  String get bulkTagHint =>
      'Letters, digits, dashes and dots. Tags help you find computers and hosts and act on them together.';

  @override
  String get bulkUninstallHint =>
      'An offline one uninstalls itself when it\'s next on.';

  @override
  String bulkUpdateTitle(String what) {
    return 'Update Agent on $what';
  }

  @override
  String bulkWakeTitle(String what) {
    return 'Wake $what';
  }

  @override
  String bulkWorking(String what) {
    return 'Working on $what…';
  }

  @override
  String get commandBarTitle => 'Command Bar';

  @override
  String get computersAdminCanUpdate => 'An admin can update it.';

  @override
  String get computersDeleteHostBody =>
      'Its trusted key, notes and tags go with it, and it\'s deleted from the Periscope app too, the next time it syncs. This can\'t be undone.';

  @override
  String get computersDeleteHostBodyLocal =>
      'Its trusted key, notes and tags go with it. This can\'t be undone.';

  @override
  String computersDeleteHostShared(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'It\'s shared with $count people, who lose it too.',
      one: 'It\'s shared with 1 person, who loses it too.',
    );
    return '$_temp0';
  }

  @override
  String computersDuplicated(String name) {
    return 'Duplicated as $name.';
  }

  @override
  String get computersFavorite => 'Favorite';

  @override
  String computersGroupActions(String group) {
    return '$group Group Actions';
  }

  @override
  String computersGroupRenamed(String from, String to) {
    return 'Renamed $from to $to.';
  }

  @override
  String get computersGroupRenameHint =>
      'Renamed here and in the app, for its computers and saved hosts alike. Who it\'s shared with stays the same.';

  @override
  String get computersGroupSharedEveryone => 'Hosts Shared With Everyone';

  @override
  String computersGroupSharedWith(int count) {
    return 'Hosts Shared With $count';
  }

  @override
  String computersGroupUngrouped(String group) {
    return 'The hosts in $group are ungrouped.';
  }

  @override
  String computersHelpSessionFor(String owner) {
    return 'Help session for $owner';
  }

  @override
  String computersHostDeleted(String name) {
    return '$name deleted.';
  }

  @override
  String get computersHostsOff =>
      'An admin can turn on RDP, VNC and SSH machines here.';

  @override
  String get computersHostsOffAdmin =>
      'Turn on the web terminal in Server > Features to add RDP, VNC and SSH machines.';

  @override
  String computersMoreFor(String name) {
    return 'More for $name';
  }

  @override
  String get computersNotMoved => 'Not moved.';

  @override
  String get computersSearchTip =>
      'Words match name, address, system, person, group and tags. Narrow with tag:, group:, os:, owner:, status: (online, asleep, offline, in-use, shared, mine) or agent: (old, current). Put - before one to turn it around. Ctrl+K or / finds anything, anywhere.';

  @override
  String computersSectionActions(String name) {
    return '$name Actions';
  }

  @override
  String computersSelectedActions(int count) {
    return 'Actions for the $count Selected';
  }

  @override
  String computersSelectOne(String name) {
    return 'Select $name';
  }

  @override
  String get computersSharedWithEveryone => 'Shared with everyone';

  @override
  String computersSharedWithPeople(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shared with $count people',
      one: 'Shared with 1 person',
    );
    return '$_temp0';
  }

  @override
  String computersShowOnlyTag(String tag) {
    return 'Show Only $tag';
  }

  @override
  String get computersUnknownSystem => 'Unknown system';

  @override
  String computersUpdateAgentFrom(String version) {
    return 'Update Periscope Agent (Now $version)';
  }

  @override
  String get computersUpdateAgentTip => 'Update Periscope Agent';

  @override
  String get computersUpdateFailedRetry => 'Update Failed: Try Again';

  @override
  String computersUpdateRetryTip(String detail) {
    return '$detail Click to try again.';
  }

  @override
  String get computersUpdateWhenOnline =>
      'It can be updated when it\'s online.';

  @override
  String get computersUpdating => 'Updating…';

  @override
  String get computersUpdatingAfterSession => 'Updating after the session…';

  @override
  String computersWakeAndConnectTo(String name) {
    return 'Wake and Connect to $name';
  }

  @override
  String get hostEditorAddressHint =>
      'The server connects from where it runs, so use an address it can reach, not only one your browser can.';

  @override
  String get hostEditorAddressNeeded => 'Enter an address to connect to.';

  @override
  String get hostEditorAddressPlaceholder =>
      'server.example.com or 192.168.1.20';

  @override
  String get hostEditorComputersOwn => 'The Computer\'s Own';

  @override
  String get hostEditorConnectionOptions => 'Connection Options';

  @override
  String get hostEditorDisplayOptions => 'Display Options';

  @override
  String get hostEditorEffectsHint =>
      'Windows computers honor the effects; KDE\'s remote desktop streams its screen as it is.';

  @override
  String get hostEditorFavorite =>
      'Add to Favorites (kept at the top of its group)';

  @override
  String get hostEditorForgetAsk =>
      'Forget it? The next connection will ask you to check and trust it again. If the app trusts it too, forget it there as well (Settings > Security > Trusted Servers), or the app\'s next sync brings it back.';

  @override
  String get hostEditorForgetHint =>
      'Changed on purpose (a reinstall, say)? Forget it and the next connection asks again.';

  @override
  String get hostEditorKeyFileTooBig =>
      'That file is too big to be a private key (64 KB at most).';

  @override
  String get hostEditorKeyFileUnreadable => 'Couldn\'t read that file.';

  @override
  String hostEditorKeyForgotten(String name) {
    return 'Forgot the key trusted for $name. The next connection asks again.';
  }

  @override
  String hostEditorLastEdited(String when) {
    return 'Last edited $when, here or in the app. If it changes elsewhere while this is open, saving is refused so nothing is overwritten.';
  }

  @override
  String get hostEditorMicrophoneNote => '(when the computer asks for one)';

  @override
  String get hostEditorNameHint =>
      'Quick Connect opens it without saving, so a name is only needed to save it.';

  @override
  String get hostEditorNotesHelp => 'Never a place for passwords.';

  @override
  String get hostEditorPasswordsNote =>
      'Passwords, the gateway\'s included, are typed each time and never kept.';

  @override
  String get hostEditorTagsHint => 'lab, windows, nas';

  @override
  String get hostEditorTextSize => 'Text Size on the Computer';

  @override
  String get hostEditorTrustedCertificate => 'Trusted Certificate';

  @override
  String get hostEditorTrustedKey => 'Trusted Key';

  @override
  String get hostEditorViewOnlyNote =>
      '(your mouse, keyboard and clipboard are not sent)';

  @override
  String get hostEditorVncSizeHint =>
      'A virtual desktop takes the size chosen here; a real screen keeps its own.';

  @override
  String get hostEditorWakeThroughHelp =>
      'A router or another SSH host on its network wakes it (the same setting as in the app). You type that host\'s sign-in when you press Wake; it isn\'t saved.';

  @override
  String get hostImportChoose => 'Choose Files';

  @override
  String get hostImportChooseOther => 'Choose Other Files';

  @override
  String hostImportDuplicates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count are already in your hosts, so they aren\'t imported again.',
      one: 'One is already in your hosts, so it isn\'t imported again.',
    );
    return '$_temp0';
  }

  @override
  String get hostImportImported => 'Imported';

  @override
  String get hostImportImporting => 'Importing…';

  @override
  String get hostImportNoPasswords =>
      'Passwords and keys are never imported: you type them to sign in.';

  @override
  String get hostImportNothingBody =>
      'Periscope can import .rdp files, Remmina profiles (.remmina), SSH configs (~/.ssh/config) and Periscope host lists. These files weren\'t any of those, or held no hosts.';

  @override
  String get hostImportPickBody =>
      'From .rdp files, Remmina profiles (.remmina), an SSH config (~/.ssh/config), a Periscope host list or a Periscope backup. The files are read in this browser, and nothing is saved until you choose what to import.';

  @override
  String hostImportReadFailed(String name) {
    return 'Couldn\'t read $name.';
  }

  @override
  String get agentLogAllLogs => 'All Logs';

  @override
  String agentLogNotSent(String name) {
    return '$name didn\'t send its log.';
  }

  @override
  String get deviceGroupChange => 'Change Group';

  @override
  String get deviceHardwareLater =>
      'Its hardware shows once its agent is updated and online.';

  @override
  String get deviceLogsLabel => 'Logs';

  @override
  String get deviceRemoveUninstallOnline =>
      'It stops, and nobody can connect to it with Periscope any more.';

  @override
  String get deviceRemoveUninstallOffline =>
      'It\'s offline: it uninstalls itself when it\'s next on.';

  @override
  String deviceRenameNamed(String name) {
    return 'Rename $name';
  }

  @override
  String get deviceTagAddPlaceholder => 'Add a tag: office, laptop';

  @override
  String deviceTagRemoveNamed(String tag) {
    return 'Remove $tag';
  }

  @override
  String get deviceWakeThroughHint =>
      'Automatic wakes it through a Periscope agent computer on its network, this server, or your Wake Routers. A router or another SSH host on its network can wake it instead: you type that host\'s sign-in when you press Wake; it isn\'t saved.';

  @override
  String get deviceWatchBodyAdmin =>
      'A message goes out if it stays offline for a while, and when it\'s back (Server > Notifications).';

  @override
  String get deviceWatchOff => 'No message if it goes offline.';

  @override
  String get powerTrust => 'Trust and Continue';

  @override
  String get serverLogCopyFailedWeb =>
      'Couldn\'t copy the log. Use Save instead.';

  @override
  String get shareLinkAnyNumber => 'Any number';

  @override
  String shareLinkMadeBy(String name) {
    return 'made by $name';
  }

  @override
  String get shareLinkNew => 'New Link';

  @override
  String get shareLinkOpens => 'Opens (Optional)';

  @override
  String get shareLinkTurnedOff => 'The link is off.';

  @override
  String get shareLoadingPeople => 'Loading people…';

  @override
  String get shareRightControlHint =>
      'Move the pointer, type, and use game controllers';

  @override
  String get shareRightFilesHint => 'Send and fetch files';

  @override
  String get shareRightClipboardHint =>
      'Copy and paste between their device and it';

  @override
  String shareRightsOf(String name) {
    return 'What $name May Do';
  }

  @override
  String get accountEmailAndSignIn => 'Email and Sign-In Methods';

  @override
  String accountIntroAdmin(String username) {
    return 'You on this server: signed in as $username (admin). How Periscope looks is under Settings.';
  }

  @override
  String accountIntroMember(String username) {
    return 'You on this server: signed in as $username (member). How Periscope looks is under Settings.';
  }

  @override
  String get accountNameBody =>
      'How you show up to others here, and at a computer you connect to.';

  @override
  String get accountPasswordAgain => 'New Password Again';

  @override
  String get accountPasswordChangedAlone => 'Password changed.';

  @override
  String get accountPasswordHintStrong =>
      'At least 10 characters, and hard to guess.';

  @override
  String get accountRecoveryCopyFailed =>
      'Couldn\'t copy them. Download them instead.';

  @override
  String accountRecoveryFileTitle(String user) {
    return 'Recovery codes for $user';
  }

  @override
  String accountRecoveryFileTitleOn(String user, String server) {
    return 'Recovery codes for $user on $server';
  }

  @override
  String get accountRecoveryFileBody =>
      'Each signs you in once, in place of a code from your authenticator app.';

  @override
  String get accountSignInAddedPlain => 'Added.';

  @override
  String accountSsoConfirmTitle(String provider) {
    return 'Add $provider Account?';
  }

  @override
  String accountSsoConfirmBody(
    String provider,
    String account,
    String name,
    String username,
  ) {
    return 'Add the $provider account $account to the Periscope account $name ($username)? Whoever signs in to $account can then sign in here as $name. If you didn\'t just ask to add it, choose Cancel.';
  }

  @override
  String get accountSsoConfirmAdd => 'Add Account';

  @override
  String get accountSyncBody =>
      'The Periscope apps can keep your saved connections here, encrypted with a sync passphrase only you know, to restore on a new device or keep your devices in step. This server can\'t read them. Turn it on in the app, under Account.';

  @override
  String get accountSyncLast => 'Last Synced';

  @override
  String accountSyncFrom(String when, String device) {
    return '$when from $device';
  }

  @override
  String get accountSyncSomeDevice => 'a device';

  @override
  String get accountSyncSize => 'Size';

  @override
  String get accountSyncVersions => 'Versions Kept';

  @override
  String accountSyncVersionsValue(int count) {
    return '$count (the last few, for undoing a bad sync)';
  }

  @override
  String get accountSyncNothing => 'Nothing is kept for you yet.';

  @override
  String get accountTwoStepOpenApp => 'Open in Authenticator App';

  @override
  String get accountTwoStepTurnedOff => 'Two-step verification is off.';

  @override
  String get navMain => 'Main';

  @override
  String get navServerDown =>
      'The server isn\'t answering. Try again in a moment.';

  @override
  String navYouAdminOn(String server) {
    return 'Admin on $server';
  }

  @override
  String navYouMemberOn(String server) {
    return 'Member on $server';
  }

  @override
  String navYouMenu(String name) {
    return 'You, $name: Account, Settings, Sign Out';
  }

  @override
  String get settingsAppearanceFollowsWeb =>
      'Theme, accent and motion follow your account (the app\'s too); text size and spacing are for this browser.';

  @override
  String get settingsWebIntro =>
      'How Periscope looks and works in this browser.';

  @override
  String get settingsIntro => 'How Periscope looks and works on this device.';

  @override
  String settingsLicensesIntro(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Periscope is built on $count open source packages.',
      one: 'Periscope is built on 1 open source package.',
    );
    return '$_temp0 Each is listed with the license it comes under.';
  }

  @override
  String get settingsLicensesSearch => 'Search packages';

  @override
  String settingsLicensesNone(String query) {
    return 'No package called “$query”.';
  }

  @override
  String get shortcutsKeysCommandBar => '/ or Ctrl+K';

  @override
  String get wakeRouterNeedsTerminalAdmin =>
      'A router is one of your saved SSH hosts, which needs the web terminal on. Turn it on in Server > Features.';

  @override
  String get wakeRouterNeedsTerminalMember =>
      'A router is one of your saved SSH hosts, which needs the web terminal on. An admin can turn it on.';

  @override
  String get wakeRouterNoGuess => 'Detect Networks reads them from the router.';

  @override
  String wakeRouterMissing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count routers from the app are not among your saved hosts here, so they can\'t be used yet.',
      one: 'A router from the app is not among your saved hosts here, so it can\'t be used yet.',
    );
    return '$_temp0 In the app, turn on Account > Synced Connections > Show My Hosts in the Web Console, and check the router isn\'t set to Keep Off the Web Console.';
  }

  @override
  String get wakeRouterNetworksLabel => 'Networks';

  @override
  String get wakeRouterReadingShort => 'Reading…';

  @override
  String get wakeRouterTrust => 'Trust and Detect';

  @override
  String wakeRouterSignInNote(String name) {
    return 'Sign in to $name to read the networks it\'s on. This isn\'t saved.';
  }

  @override
  String get wakeRouterSignInNeeded => 'Sign in to read its networks.';

  @override
  String activityDiffLine(String label, String was, String now) {
    return '$label: $was to $now';
  }

  @override
  String get activityDiffNone => 'none';

  @override
  String get activityLoading => 'Loading';

  @override
  String get activitySearchLabel => 'Search Activity';

  @override
  String get activityShow => 'Show';

  @override
  String filesActionsFor(String name) {
    return 'Actions for $name';
  }

  @override
  String get filesAsksFirst =>
      'Asks someone at the computer first: connect to send files';

  @override
  String filesBrowseIntro(String name) {
    return 'Browse, download and send files on $name without opening its screen.';
  }

  @override
  String filesComputerOffline(String name) {
    return '$name is offline. Its files open once it\'s back.';
  }

  @override
  String get filesConnecting => 'Connecting…';

  @override
  String get filesDisconnected => 'Disconnected.';

  @override
  String get filesEmptyBody =>
      'A computer with Periscope\'s agent, or a saved SSH host, shows here.';

  @override
  String get filesEmptyTitle => 'No Files to Open Yet';

  @override
  String get filesFolder => 'Folder';

  @override
  String get filesFolderName => 'Folder Name';

  @override
  String get filesFolderNameHint => 'Folder name';

  @override
  String get filesHome => 'Home';

  @override
  String get filesIntro =>
      'Browse, download and send files, without opening the screen.';

  @override
  String get filesNewName => 'New Name';

  @override
  String filesSentTo(String file, String host) {
    return '$file sent to $host.';
  }

  @override
  String filesDropHere(String host) {
    return 'Drop to send to $host';
  }

  @override
  String get filesFoldersSkipped =>
      'Folders were left out: send the files in them instead.';

  @override
  String get filesWaiting => 'Waiting';

  @override
  String get filesNameNoSlash => 'A name can\'t have / or \\ in it.';

  @override
  String filesUploadTooBig(String size) {
    return 'Up to $size at a time.';
  }

  @override
  String get filesLeaveTitle => 'Stop Transfers?';

  @override
  String get filesLeaveBody =>
      'Files are still on their way. Leaving stops them, and nothing half sent is kept.';

  @override
  String get filesLeave => 'Stop and Leave';

  @override
  String fileClipGettingPercent(String host, int percent) {
    return 'Copying from $host: $percent%';
  }

  @override
  String get filesSignInNote =>
      'Nothing you type here is saved. It goes to the server only to sign in, and the server keeps the connection only while this page is open.';

  @override
  String peopleAdminsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count admins',
      one: '1 admin',
    );
    return '$_temp0';
  }

  @override
  String peopleLinkWorksOnce(String when) {
    return 'Works once, $when.';
  }

  @override
  String get peoplePerson => 'Person';

  @override
  String peopleSummary(String people, String admins) {
    return '$people, $admins';
  }

  @override
  String sessionsDisconnectedFrom(String host) {
    return 'Disconnected from $host.';
  }

  @override
  String get sessionsEndForGood =>
      'To stop someone for good, share the computer with fewer people or remove their account.';

  @override
  String get sessionsInAnotherTab => 'In another tab';

  @override
  String get sessionsInControl => 'in control';

  @override
  String get sessionsIntroAdmin =>
      'What\'s open now: yours, then everyone else\'s.';

  @override
  String get sessionsIntroMember =>
      'What\'s open now: yours, then who is on your computers.';

  @override
  String get adminAlertsEmailBody =>
      'Each admin with an address under Account.';

  @override
  String get adminEmailSaving => 'Saving…';

  @override
  String get adminEmailSecureBody =>
      'On for port 465. Off for 587, which upgrades by itself where the server offers it.';

  @override
  String get adminEmailSending => 'Sending…';

  @override
  String get adminEmailTestBody =>
      'Tries what\'s in the form now, without saving it.';

  @override
  String get adminEmailTestTitle => 'Send a Test Email';

  @override
  String get adminEmailTurnedOff => 'Email is off.';

  @override
  String get adminPasswords => 'Passwords';

  @override
  String get adminServerNameHint => 'Home';

  @override
  String get adminSsoAddsPeople => 'adds new people';

  @override
  String adminSsoAdminsBy(String claim) {
    return 'admins by $claim';
  }

  @override
  String get adminSsoAutoRegisterBody =>
      'Anyone the provider lets in gets a member account, with no password. Leave it off to add people yourself.';

  @override
  String adminSsoEditName(String name) {
    return 'Edit $name';
  }

  @override
  String get adminSsoEnabledBody =>
      'Off hides its button, and keeps everything else.';

  @override
  String get adminSsoIssuerHint =>
      'The provider\'s address, as it names itself. Periscope finds the rest at that address + /.well-known/openid-configuration.';

  @override
  String get adminSsoLinkByEmailBody =>
      'When the provider says an address is verified and another provider already proved it\'s one person\'s here, they\'re signed in as them. Someone with a password adds a provider from Account.';

  @override
  String get adminSsoLinkedByHand => 'Linked by hand only';

  @override
  String get adminSsoLinksByEmail => 'Links by verified email';

  @override
  String get adminSsoLockedTip =>
      'Set by PERISCOPE_OIDC_... in the server\'s environment';

  @override
  String adminSsoNameHint(String name) {
    return 'People see \"Sign in with $name\".';
  }

  @override
  String get adminSsoOff => 'Off';

  @override
  String get adminSsoPreset => 'Provider';

  @override
  String get adminSsoPresetOther => 'Another';

  @override
  String get adminSsoRedirect => 'Redirect Address';

  @override
  String get adminSsoRegisterFirst =>
      'Register Periscope with the provider first, with this as its redirect address:';

  @override
  String get backupServerBackingUp => 'Backing Up…';

  @override
  String backupServerEveryDay(String at) {
    return 'A backup every day at $at.';
  }

  @override
  String backupServerEveryMonth(String at) {
    return 'A backup on the 1st of every month at $at.';
  }

  @override
  String backupServerEverySunday(String at) {
    return 'A backup every Sunday at $at.';
  }

  @override
  String backupServerFolder(String folder) {
    return 'Kept in $folder.';
  }

  @override
  String backupServerFolderInData(String folder) {
    return 'Kept in $folder, inside the data folder: a copy somewhere else (another disk or machine) is what protects you from losing the disk. Point PERISCOPE_BACKUP_PATH at one, or download them.';
  }

  @override
  String backupServerNext(String when) {
    return 'Next: $when.';
  }

  @override
  String backupServerTimeIn(String time, String zone) {
    return '$time $zone';
  }

  @override
  String deployBuildHash(String sha) {
    return 'Build $sha';
  }

  @override
  String get deployIntro =>
      'Add many computers at once, and keep every agent up to date.';

  @override
  String deployKeyDaysOption(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get deployKeyLink => 'Or Open This Link There';

  @override
  String get deployKeyNameHint => 'Office laptops';

  @override
  String deployKeyRevoked(String name) {
    return 'The deploy key “$name” is off.';
  }

  @override
  String get deployKeyUntilOff => 'Until turned off';

  @override
  String get deployKeyWorksFor => 'Works For';

  @override
  String deployKeysHideOff(int count) {
    return 'Hide $count Turned Off';
  }

  @override
  String get deployKeysNoneBody =>
      'Make one to add many computers with a single install command.';

  @override
  String get deployKeysNoneTitle => 'No Deploy Keys Yet';

  @override
  String deployKeysShowOff(int count) {
    return 'Show $count Turned Off';
  }

  @override
  String deployNoBuildPut(String file) {
    return 'No build on this server. Put $file in its agents folder.';
  }

  @override
  String get deployNoteAfterSession => ', after the session';

  @override
  String get deployNoteOffline => ', offline';

  @override
  String get deployVersionUnknown => 'Version unknown';

  @override
  String deployOnBuild(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$current of $count computers are on this server\'s build.',
      one: '$current of 1 computer is on this server\'s build.',
    );
    return '$_temp0';
  }

  @override
  String get deployUpdateOne => 'Update';

  @override
  String get installFor => 'Install For';

  @override
  String get installPlatform => 'Platform';

  @override
  String get serverAddressFromPage =>
      'The one this page came from. Set PERISCOPE_PUBLIC_URL to fix it.';

  @override
  String get serverAddressSet => 'Set by PERISCOPE_PUBLIC_URL.';

  @override
  String get serverIntro =>
      'This server\'s name, who can sign in and how, and what it can do.';

  @override
  String serverRelayBody(int port) {
    return 'For computers and viewers that can\'t reach each other directly. UDP port $port has to be open to it.';
  }

  @override
  String get serverRelayOffBody =>
      'Off. Connections only work where the two ends can reach each other directly. To turn it on, forward a UDP port to this server and set PERISCOPE_RELAY_ADDRESS.';

  @override
  String get serverRelayOnly =>
      'Every connection is relayed, for testing (PERISCOPE_RELAY_ONLY).';

  @override
  String serverRelayPort(int port) {
    return 'Port $port';
  }

  @override
  String get toastDismiss => 'Dismiss';

  @override
  String get apiUnreachable =>
      'Couldn\'t reach the server. Check your connection and try again.';

  @override
  String get loginBackToSignIn => 'Back to Sign In';

  @override
  String get setupCodeFirst => 'Enter the setup code first.';

  @override
  String get setupRestoring => 'Restoring from the backup.';

  @override
  String get setupNotBack =>
      'The server hasn\'t come back. Start it again, then reload this page.';

  @override
  String setupCodeHint(String command) {
    return 'It\'s in the server\'s log, with a link that fills it in, so only whoever runs the server can set it up: $command.';
  }

  @override
  String get setupCodeFromLink => 'The setup code came with the link.';

  @override
  String get setupRestoreInstead => 'Restore from a Backup Instead';

  @override
  String get joinLinkBadTitle => 'This Link Doesn\'t Work';

  @override
  String get joinLinkBadBody =>
      'This server didn\'t make it. Check it was copied whole, or ask for a new one.';

  @override
  String get joinDoneTitle => 'It\'s In';

  @override
  String joinDoneBody(String inviter) {
    return 'The computer that ran the command is in $inviter\'s Periscope. You can close this page; its agent starts on its own from now on.';
  }

  @override
  String get joinUsedTitle => 'Already Used';

  @override
  String joinUsedBody(String inviter) {
    return 'This link has added a computer already, and each one works once. Ask $inviter for a new one.';
  }

  @override
  String get joinExpiredTitle => 'This Link Has Run Out';

  @override
  String joinExpiredDeployKey(String inviter) {
    return 'This deploy key is off, or has added all the computers it may. Ask $inviter for a new one.';
  }

  @override
  String joinExpiredLink(String inviter) {
    return 'Install links work for a day. Ask $inviter for a new one.';
  }

  @override
  String joinInvitedBody(String inviter) {
    return '$inviter invited this computer to their Periscope. Once it\'s in, they can reach it from anywhere.';
  }

  @override
  String get joinStepPaste =>
      'Pick who it\'s for, then paste the command. It downloads the agent and joins.';

  @override
  String get joinStepWindows =>
      'Its icon appears by the clock, and it\'s reachable from anywhere. That\'s all.';

  @override
  String get joinStepLinux =>
      'When your desktop asks to share the screen, allow it. That\'s all.';

  @override
  String get joinUnsupported =>
      'Periscope Agent runs on Windows and Linux; macOS is on the way. Open this link on the computer you\'re adding.';

  @override
  String get joinInstallLink => 'Install Link';

  @override
  String get joinManual => 'Rather Do It by Hand?';

  @override
  String get joinDownloadAgent => 'Download the agent:';

  @override
  String get joinDownloadWindows => 'Windows (x64)';

  @override
  String get joinWindowsService =>
      'Then, in the folder it\'s in, install it for the whole computer and join (PowerShell; Windows asks for an administrator):';

  @override
  String get joinWindowsUser => 'Or, without an administrator, for you only:';

  @override
  String get joinDownloadForCpu =>
      'Download the agent for the computer\'s processor:';

  @override
  String get joinDownloadIntel => 'Intel or AMD (x86_64)';

  @override
  String get joinDownloadArm => 'ARM (aarch64)';

  @override
  String get joinLinuxSteps =>
      'Then, in the folder it\'s in, make it runnable, join and install:';

  @override
  String get joinMany => 'This link adds computers.';

  @override
  String joinManyLeft(int count) {
    return 'This link adds computers, $count more.';
  }

  @override
  String joinManyUntil(String expires) {
    return 'This link adds computers, $expires.';
  }

  @override
  String joinManyLeftUntil(int count, String expires) {
    return 'This link adds computers, $count more, $expires.';
  }

  @override
  String joinWorksOnce(String expires) {
    return 'This link works once, $expires.';
  }

  @override
  String get inviteLinkBad =>
      'This link isn\'t one this server made. Check it was copied whole.';

  @override
  String get inviteGoToSignIn => 'Go to Sign In';

  @override
  String get inviteJoinTitle => 'Join Periscope';

  @override
  String inviteInvitedAdminBody(String by) {
    return '$by invited you as an admin. Choose how you\'ll sign in.';
  }

  @override
  String get helpGetHelpTitle => 'Get Help';

  @override
  String get helpTypeCode => 'Type the code the person helping you gave you.';

  @override
  String get helpCodeField => 'Code';

  @override
  String get helpLinkBadBody =>
      'It isn\'t a help link from this server. Check it was copied whole, or ask for a new one.';

  @override
  String helpUsedBody(String inviter) {
    return 'Each help link works once. If you still need help, ask $inviter for a new one.';
  }

  @override
  String helpExpiredBody(String inviter) {
    return 'Help links work for an hour. Ask $inviter for a new one.';
  }

  @override
  String helpFromTitle(String inviter) {
    return 'Get Help from $inviter';
  }

  @override
  String helpFromBody(String inviter) {
    return '$inviter can see and control this computer, to help, once you allow it. Nothing is installed, and it ends when you close the window it runs in.';
  }

  @override
  String get helpStepTerminal =>
      'Open a terminal (Ctrl+Alt+T on most computers), paste this, and press Enter.';

  @override
  String get helpCommandField => 'Command';

  @override
  String helpStepAllow(String inviter) {
    return 'When your computer asks whether to let $inviter in, choose Allow. First, it may ask to share your screen.';
  }

  @override
  String helpStepClose(String inviter) {
    return 'When you\'re done, close the terminal. $inviter can\'t connect again after that.';
  }

  @override
  String helpPhoneBody(String inviter) {
    return '$inviter can see this phone, and tap and type for you if you let them, once you allow it. It ends when you tap Stop.';
  }

  @override
  String get helpPhoneStepApp =>
      'Install the Periscope app on this phone, if it isn\'t there yet. Do it before you\'re on a call with your helper: Android may not allow installing apps during one.';

  @override
  String get helpPhoneGetApp => 'Get Periscope';

  @override
  String get helpPhoneInstallHint =>
      'Once it\'s downloaded, open it. If Android asks, allow this browser to install apps, then come back here.';

  @override
  String helpScreenBody(String inviter) {
    return '$inviter can see the screen or window you choose, and point at things on it, until you stop. Nothing is installed.';
  }

  @override
  String helpScreenStepShare(String inviter) {
    return 'Choose Share My Screen, then pick what $inviter sees: your entire screen, or one window.';
  }

  @override
  String get helpScreenShare => 'Share My Screen';

  @override
  String helpScreenStepAllow(String inviter) {
    return 'When $inviter connects, check the code matches theirs, then choose Allow.';
  }

  @override
  String helpScreenControlInstead(String inviter) {
    return 'Let $inviter Control This Computer';
  }

  @override
  String get helpScreenUnsupported =>
      'This browser can\'t share your screen. Open this link in Chrome, Edge, Firefox or Safari on a computer.';

  @override
  String helpScreenNeedsHttps(String inviter) {
    return 'Sharing your screen needs this page\'s secure address (https://). Ask $inviter for it.';
  }

  @override
  String get helpScreenCouldntShare =>
      'Your screen wasn\'t shared. Choose Share My Screen to try again.';

  @override
  String get helpScreenWaitingBody =>
      'Keep this page open. You\'re asked before they see anything.';

  @override
  String get helpScreenLost => 'Connection lost. Trying again…';

  @override
  String get helpScreenPopOut => 'Pop Out';

  @override
  String helpScreenPopOutHint(String by) {
    return 'Keeps this in a small window over your other apps, where you see where $by points.';
  }

  @override
  String get helpScreenPoppedOut =>
      'This is in a small window over your other apps now. Close that window to bring it back here.';

  @override
  String get helpWindowsStepDownload =>
      'Download Periscope Help, then open it.';

  @override
  String get helpWindowsDownload => 'Download Periscope Help';

  @override
  String get helpWindowsStepWarning =>
      'If your browser says it isn\'t commonly downloaded, keep it. If Windows says it protected your PC, choose More info, then Run anyway.';

  @override
  String get helpWindowsNothingInstalled =>
      'Nothing is installed. When you\'re done, close its window; you can delete the file then.';

  @override
  String get helpHandoffStepCommand =>
      'Open a terminal, paste this, and press Enter.';

  @override
  String get helpHandoffExpired =>
      'That download ran out before it was opened. Try again for a new one.';

  @override
  String helpHandoffRunning(String inviter) {
    return 'Periscope Help is running. $inviter can control this computer from it now, and you can stop sharing here.';
  }

  @override
  String get helpKeepTitle => 'Keep Periscope Agent?';

  @override
  String helpKeepBody(String inviter) {
    return 'So $inviter can help again, without a new code. It\'s installed on this computer and joined to $inviter\'s server, and it asks you every time before anyone connects. You can uninstall it whenever you like.';
  }

  @override
  String get helpKeepButton => 'Keep Periscope Agent';

  @override
  String get helpKeepNo => 'No Thanks';

  @override
  String helpScreenPreview(String by) {
    return 'What $by sees';
  }

  @override
  String get helpPhoneStepOpen =>
      'Open this link in Periscope, then tap Start.';

  @override
  String get helpPhoneOpen => 'Open in Periscope';

  @override
  String helpPhoneStepAllow(String inviter) {
    return 'When Periscope asks whether to let $inviter in, choose Allow, then let Android share your screen.';
  }

  @override
  String helpPhoneStepStop(String inviter) {
    return 'When you\'re done, tap Stop. $inviter can\'t connect again after that.';
  }

  @override
  String get helpWorksOnceHour => 'This link works once, within the hour.';

  @override
  String get getHelpEntryBody =>
      'Let someone you trust see this phone and help.';

  @override
  String get getHelpIntro =>
      'Someone helping you can see your screen and, if you let them, tap and type for you. Type the code they read out and their server\'s address.';

  @override
  String get getHelpServer => 'Their Server';

  @override
  String get getHelpServerHint => 'remote.example.com';

  @override
  String get getHelpCodeShort => 'The code is nine digits.';

  @override
  String get getHelpNoServer => 'Type the server address your helper gave you.';

  @override
  String get getHelpBadLink => 'That isn\'t a Get Help link.';

  @override
  String getHelpUnreachable(String server) {
    return 'Couldn\'t reach $server. Check the address and your connection.';
  }

  @override
  String get getHelpSomeone => 'Your helper';

  @override
  String getHelpReadyBody(String inviter) {
    return 'When you start, $inviter can ask to see your screen. You\'re asked first, and you can stop at any time.';
  }

  @override
  String get getHelpControlTitle => 'Let Them Tap and Type';

  @override
  String get getHelpControlOn =>
      'On. They can tap, swipe and type for you while they watch.';

  @override
  String get getHelpControlOff =>
      'Off. They can only watch. To let them control this phone, turn on Periscope Get Help in Accessibility settings.';

  @override
  String get getHelpControlOpen => 'Open Accessibility Settings';

  @override
  String get getHelpControlCall =>
      'You\'re on a call, and Android won\'t let control be turned on during one. Hang up, turn it on, then call your helper back.';

  @override
  String get getHelpControlRestricted =>
      'If Android says the setting is restricted, open Periscope in Settings > Apps, tap the menu, and choose Allow restricted settings first.';

  @override
  String get getHelpStart => 'Start';

  @override
  String getHelpWaitingTitle(String inviter) {
    return 'Waiting for $inviter';
  }

  @override
  String get getHelpWaitingBody =>
      'Keep Periscope open. You\'re asked before they see anything.';

  @override
  String getHelpAskTitle(String by) {
    return 'Allow $by to See Your Screen?';
  }

  @override
  String get getHelpAskBody =>
      'Only if you expect them. They see this code too:';

  @override
  String get getHelpAllow => 'Allow';

  @override
  String get getHelpDeny => 'Deny';

  @override
  String getHelpWatchingTitle(String by) {
    return '$by Is Watching';
  }

  @override
  String get getHelpWatchingBody => 'Your screen is being shared.';

  @override
  String get getHelpWatchingControl => 'They can tap and type.';

  @override
  String get getHelpWatchingViewOnly => 'They can only watch.';

  @override
  String getHelpSharingTitle(String by) {
    return 'Sharing your screen with $by';
  }

  @override
  String get getHelpSharingBody => 'Periscope Get Help. Tap Stop to end it.';

  @override
  String get getHelpStop => 'Stop';

  @override
  String get getHelpOnTitle => 'Get Help Is On';

  @override
  String getHelpOnBody(String inviter) {
    return 'Periscope is waiting for $inviter. Tap Stop to end it.';
  }

  @override
  String get getHelpSharingChannel => 'Screen Sharing (Get Help)';

  @override
  String get getHelpAlertsChannel => 'Get Help Messages';

  @override
  String getHelpAskAgainTitle(String by) {
    return '$by Wants to See Your Screen';
  }

  @override
  String get getHelpAskAgainBody => 'Open Periscope to allow or deny it.';

  @override
  String get getHelpReply => 'Reply';

  @override
  String get getHelpReplyEnded =>
      'Get Help has ended, so your reply wasn\'t sent.';

  @override
  String get getHelpNotificationsOff =>
      'Notifications are off for Periscope, so Stop is only here, and you won\'t see messages or questions while you\'re in another app. You can turn them on in Settings > Apps > Periscope > Notifications.';

  @override
  String get getHelpStillAllowed =>
      'Periscope can still do these. Turn off what you don\'t need for anything else:';

  @override
  String get getHelpStillControl => 'Tap and type (Accessibility)';

  @override
  String get getHelpStillAllFiles => 'All Files Access';

  @override
  String get getHelpStillOverlay => 'Display Over Other Apps';

  @override
  String get getHelpTurnOff => 'Turn Off';

  @override
  String get getHelpStopSharing => 'Stop Sharing';

  @override
  String get getHelpEndedTitle => 'The Help Session Is Over';

  @override
  String getHelpEndedHelper(String inviter) {
    return '$inviter ended it. Nothing is shared any more.';
  }

  @override
  String get getHelpEndedHere => 'You ended it. Nothing is shared any more.';

  @override
  String get getHelpNoChat => 'Messages with your helper show here.';

  @override
  String getHelpPointTitle(String by) {
    return 'Let $by Point and Draw';
  }

  @override
  String getHelpPointBody(String by) {
    return '$by can circle things and draw on your screen to show you where to tap. Android asks once. Nothing is tapped for you.';
  }

  @override
  String get getHelpPointOpen => 'Allow Display Over Other Apps';

  @override
  String get getHelpSoundTitle => 'Share Sound';

  @override
  String getHelpSoundBody(String by) {
    return '$by hears what this phone plays. Never the microphone or calls.';
  }

  @override
  String get getHelpSoundDenied =>
      'Periscope wasn\'t allowed to share sound. You can allow it in Settings > Apps > Periscope > Permissions.';

  @override
  String get getHelpFilesTitle => 'Files';

  @override
  String getHelpFilesHint(String by) {
    return 'Files $by sends you are saved in Downloads.';
  }

  @override
  String getHelpFilesShare(String by) {
    return 'Share Files With $by';
  }

  @override
  String get getHelpFilesOpen => 'Open';

  @override
  String getHelpFilesReach(String by) {
    return 'What $by Can Reach';
  }

  @override
  String get getHelpFilesPicked => 'Only Files I Share';

  @override
  String get getHelpFilesPickedBody =>
      'The files you pick, and what they send you.';

  @override
  String get getHelpFilesBrowse => 'This Phone, to Look At';

  @override
  String get getHelpFilesBrowseBody =>
      'They can browse and download any file here, but not change anything.';

  @override
  String get getHelpFilesChange => 'This Phone, to Change Too';

  @override
  String get getHelpFilesChangeBody =>
      'They can also rename and delete files, and put them anywhere.';

  @override
  String get getHelpFilesStorageAsk =>
      'Turn on All Files Access for Periscope, then come back here.';

  @override
  String getHelpFilesSent(String by) {
    return 'From $by';
  }

  @override
  String getHelpFilesFetched(String by) {
    return 'Downloaded by $by';
  }

  @override
  String get getHelpFilesNotSaved => 'Couldn\'t save this one in Downloads.';

  @override
  String getHelpFilesSending(String by) {
    return '$by is sending this';
  }

  @override
  String getHelpFilesDownloading(String by) {
    return '$by is downloading this';
  }

  @override
  String get getHelpFilesStop => 'Stop';

  @override
  String getHelpFilesStopFile(String name) {
    return 'Stop $name';
  }

  @override
  String get getHelpFilesStoppedSent =>
      'You stopped this. Nothing of it was kept.';

  @override
  String getHelpFilesStoppedFetched(String by) {
    return 'You stopped this before $by had all of it.';
  }

  @override
  String getHelpSharedFiles(String names) {
    return 'I shared $names with you. It\'s in Browse Files, in Shared.';
  }

  @override
  String activityOnlyPerson(String name) {
    return 'Only $name';
  }

  @override
  String get personSeeAllActivity => 'See All Activity';

  @override
  String get activityExport => 'Export';

  @override
  String get activityExportTitle => 'Export Activity';

  @override
  String activityExportFor(String name) {
    return 'Export Activity for $name';
  }

  @override
  String get activityExportBody =>
      'Every entry Activity shows with this search and filter, newest first.';

  @override
  String activityExportBodyComputer(String name) {
    return 'Every entry for $name, newest first.';
  }

  @override
  String activityExportBodyPerson(String name) {
    return 'Everything $name did, newest first.';
  }

  @override
  String get activityExportRange => 'How Far Back';

  @override
  String get activityExportWeek => '7 Days';

  @override
  String get activityExportMonth => '30 Days';

  @override
  String get activityExportAll => 'Everything';

  @override
  String get activityExportFormat => 'Format';

  @override
  String get activityExportCsv => 'CSV';

  @override
  String get activityExportJson => 'JSON';

  @override
  String get activityExportCsvHint =>
      'Opens in a spreadsheet: time, person, computer, what happened, and where from.';

  @override
  String get activityExportJsonHint =>
      'The same, with every detail the server keeps, for scripts and other tools.';

  @override
  String activityExporting(int count, String shown) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Exporting $shown entries...',
      one: 'Exporting 1 entry...',
      zero: 'Exporting...',
    );
    return '$_temp0';
  }

  @override
  String activityExportFailed(String error) {
    return 'Couldn\'t export Activity: $error';
  }

  @override
  String get activityExportNone =>
      'Nothing to export: no entries match in that time.';

  @override
  String activityExportSaved(String name) {
    return 'Saved $name.';
  }

  @override
  String get activityExportSaveFailed => 'Couldn\'t save the file.';

  @override
  String get activityExportOlderServer =>
      'Update the server to export a computer\'s Activity.';

  @override
  String get activityExportCsvType => 'CSV Spreadsheet';

  @override
  String get activityExportJsonType => 'JSON File';

  @override
  String get activityColTime => 'Time';

  @override
  String get activityColPerson => 'Person';

  @override
  String get activityColComputer => 'Computer';

  @override
  String get activityColWhat => 'What';

  @override
  String get activityColKind => 'Kind';

  @override
  String get activityColDetails => 'Details';

  @override
  String get activityColAddress => 'Address';

  @override
  String get filesConflictTitle => 'Replace or Keep Both?';

  @override
  String filesConflictBody(String host, String name, String other) {
    return '$host already has $name in this folder. Replace it, or keep both and send this one as $other.';
  }

  @override
  String filesConflictBodyFolder(String host, String name, String other) {
    return '$host already has a folder named $name here. Keep both and send this one as $other, or skip it.';
  }

  @override
  String get filesConflictRest => 'Do the Same for the Rest';

  @override
  String get filesReplace => 'Replace';

  @override
  String get filesKeepBoth => 'Keep Both';

  @override
  String get filesSkip => 'Skip';

  @override
  String filesSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files skipped',
      one: '1 file skipped',
    );
    return '$_temp0';
  }

  @override
  String filesCountOf(String done, String total) {
    return '$done of $total';
  }

  @override
  String get filesCounting => 'Counting…';

  @override
  String filesSomeFailed(int count, String folder, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files in $folder couldn\'t be copied: $names',
      one: '1 file in $folder couldn\'t be copied: $names',
    );
    return '$_temp0';
  }

  @override
  String get filesNameTaken => 'Something by that name is already there.';

  @override
  String snippetsDeleted(String name) {
    return '$name deleted.';
  }

  @override
  String get commonUndo => 'Undo';

  @override
  String get powerThroughAgent => 'Through Periscope Agent';

  @override
  String get powerAgentPerson =>
      'Its agent runs as the person signed in there, not as the service, so its system may refuse.';

  @override
  String powerAgentOld(String host) {
    return '$host\'s agent is too old for Power. Update the agent, then try again.';
  }

  @override
  String powerAgentOldRestart(String host) {
    return '$host\'s agent is too old to put it to sleep or shut it down. Update the agent for those.';
  }

  @override
  String powerAgentOffline(String host) {
    return '$host is offline, so its agent can\'t be asked.';
  }

  @override
  String get devicePowerBody =>
      'Put this computer to sleep, restart it or shut it down, through its agent.';

  @override
  String evPowerFailed(String pc, String why) {
    return '$pc said yes to a power request, then couldn\'t carry it out: $why';
  }

  @override
  String evPowerFailedPlain(String pc) {
    return '$pc said yes to a power request, then couldn\'t carry it out';
  }

  @override
  String bulkTagAdded(String tag) {
    return 'Tag $tag added.';
  }

  @override
  String bulkTagRemoved(String tag) {
    return 'Tag $tag removed.';
  }

  @override
  String bulkTagAlready(String tag) {
    return 'Already tagged $tag.';
  }

  @override
  String bulkTagDidNotHave(String tag) {
    return 'Didn\'t have the tag $tag.';
  }

  @override
  String bulkTagFull(int count) {
    return 'It has $count tags already, as many as it can have.';
  }

  @override
  String bulkTagAddedSome(String tag, int changed, int total) {
    return 'Tag $tag added to $changed of $total. The rest had it already.';
  }

  @override
  String bulkTagRemovedSome(String tag, int changed, int total) {
    return 'Tag $tag removed from $changed of $total. The rest didn\'t have it.';
  }

  @override
  String bulkTagAllHad(int count, String tag) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count already have the tag $tag.',
      one: 'It already has the tag $tag.',
    );
    return '$_temp0';
  }

  @override
  String bulkTagNoneHad(int count, String tag) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'None of the $count has the tag $tag.',
      one: 'It doesn\'t have the tag $tag.',
    );
    return '$_temp0';
  }

  @override
  String get editorDiscardTitle => 'Discard Changes?';

  @override
  String get editorDiscardBody => 'What you changed here isn\'t saved yet.';

  @override
  String get editorKeepEditing => 'Keep Editing';

  @override
  String get commonDiscard => 'Discard';

  @override
  String hostsDeleteJumpFor(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'connect',
      one: 'connects',
    );
    return '$names $_temp0 through it, and won\'t until that\'s changed.';
  }

  @override
  String hostsDeleteWakeFor(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'wake',
      one: 'wakes',
    );
    return '$names $_temp0 through it, and won\'t until that\'s changed.';
  }

  @override
  String get editorForgetPassword => 'Forget Saved Password';

  @override
  String get editorPasswordWillForget =>
      'The saved password is forgotten when you save.';

  @override
  String get editorKeepPassword => 'Keep It';

  @override
  String computerWakeByOwner(String owner) {
    return 'Asleep. $owner or an admin can wake it.';
  }

  @override
  String get computerWakeByOwnerNoName =>
      'Asleep. Its owner or an admin can wake it.';

  @override
  String bulkWakeAwake(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count are awake.',
      one: 'It\'s awake.',
    );
    return '$_temp0';
  }

  @override
  String bulkWakeLate(String names, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'haven\'t',
      one: 'hasn\'t',
    );
    return '$names $_temp0 answered yet.';
  }

  @override
  String get wakeTimedOutArpComputer =>
      'The wake went out, but nothing answered in time. If the computer is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.';

  @override
  String get wakeTimedOutFirmwareComputer =>
      'The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the computer\'s firmware and network settings. Check From the Network tells asleep or off from on with its agent not connected.';

  @override
  String get powerRestartSafe => 'Restart in Safe Mode';

  @override
  String get powerRestartSafeBody => 'With networking, once.';

  @override
  String get powerRestartStayBody => 'You stay connected.';

  @override
  String get powerRestartNormally => 'Restart Normally';

  @override
  String get powerRestartNormallyBody => 'Leaves Safe Mode.';

  @override
  String powerRestartSafeTitle(String host) {
    return 'Restart $host in Safe Mode?';
  }

  @override
  String get powerRestartSafeConfirm =>
      'Windows starts with only what it needs, and the next restart is normal again. Sign in with your password: a PIN doesn\'t work in Safe Mode. Wi-Fi may not either, so a wired connection is safest.';

  @override
  String powerRestartingSafe(String host) {
    return '$host is restarting in Safe Mode.';
  }

  @override
  String powerRestartSafeAsked(String host) {
    return 'Restart in Safe Mode was asked; $host went offline before answering.';
  }

  @override
  String evPowerRestartSafe(String who, String pc) {
    return '$who restarted $pc in Safe Mode';
  }

  @override
  String evPowerRestartSafeAsked(String who, String pc) {
    return '$who asked $pc to restart in Safe Mode; it went offline before answering';
  }

  @override
  String restartTitle(String host) {
    return 'Restarting $host';
  }

  @override
  String restartSafeTitle(String host) {
    return 'Restarting $host in Safe Mode';
  }

  @override
  String get restartBody => 'You\'ll be back in as soon as it\'s up.';

  @override
  String get restartStepDown => 'Shutting down';

  @override
  String get restartStepUp => 'Starting up';

  @override
  String get restartStepConnect => 'Connecting again';

  @override
  String get restartStopWaiting => 'Stop Waiting';

  @override
  String restartStopped(String host) {
    return 'You stopped waiting for $host to restart.';
  }

  @override
  String restartLate(String host) {
    return '$host hasn\'t come back after 5 minutes. It may still be starting, or be stopped before its system has loaded.';
  }

  @override
  String restartBack(String host) {
    return '$host is back.';
  }

  @override
  String get restartCard => 'Restarting';

  @override
  String get powerSessionsWait =>
      'Sleep and Shut Down close open sessions to it first. After a restart, they come back by themselves.';

  @override
  String get safeModeChip => 'Safe Mode';

  @override
  String safeModeTip(String host) {
    return '$host started in Safe Mode. Restart Normally from Power to leave it.';
  }

  @override
  String get sessionJoin => 'Join';

  @override
  String get sessionTakeOver => 'Take Over';

  @override
  String sessionInUseJoin(String who, String host) {
    return '$who is connected to $host. Join to watch with them; you can ask for control once you\'re in.';
  }

  @override
  String get sessionInUseTakeOverNote =>
      'Take Over gives you control at once. Nobody is disconnected.';

  @override
  String sessionInUseFull(String host) {
    return '$host has as many people on it as it can take. You\'re connected once someone leaves.';
  }

  @override
  String sessionRemoved(String host) {
    return 'You were removed from $host.';
  }

  @override
  String get togetherPeople => 'People';

  @override
  String togetherOn(String host) {
    return 'On $host';
  }

  @override
  String togetherCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count people',
      one: '1 person',
    );
    return '$_temp0';
  }

  @override
  String get togetherInControl => 'In control';

  @override
  String get togetherWatching => 'Watching';

  @override
  String get togetherYou => 'You';

  @override
  String get togetherGuest => 'Guest';

  @override
  String get togetherActive => 'Using the mouse or keyboard now';

  @override
  String get togetherAskForControl => 'Ask for Control';

  @override
  String get togetherAsked => 'Asked';

  @override
  String get togetherTakeControl => 'Take Control';

  @override
  String get togetherStopControlling => 'Stop Controlling';

  @override
  String get togetherGiveControl => 'Give Control';

  @override
  String get togetherRemove => 'Remove';

  @override
  String togetherRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String togetherRemoveBody(String name, String host) {
    return '$name is disconnected from $host. They can connect again.';
  }

  @override
  String get togetherInvite => 'Invite';

  @override
  String get togetherInviteCopied =>
      'Link copied. Whoever opens it joins watching.';

  @override
  String togetherInviteNone(String host) {
    return 'You can\'t share $host, so you can\'t invite anyone to it.';
  }

  @override
  String togetherAsks(String name) {
    return '$name asks for control. You\'ll keep watching.';
  }

  @override
  String get togetherNotNow => 'Not Now';

  @override
  String togetherWatchingWhy(String name) {
    return 'You\'re watching. $name is in control.';
  }

  @override
  String get togetherWatchingNobody =>
      'You\'re watching. Nobody is in control.';

  @override
  String togetherJoined(String who) {
    return '$who joined';
  }

  @override
  String togetherLeft(String who) {
    return '$who left';
  }

  @override
  String togetherLeftNobody(String who) {
    return '$who left. Nobody is in control now.';
  }

  @override
  String togetherGivenYou(String by) {
    return '$by gave you control';
  }

  @override
  String togetherGivenAway(String who) {
    return '$who has control now. You\'re watching.';
  }

  @override
  String togetherGiven(String by, String who) {
    return '$by gave control to $who';
  }

  @override
  String get togetherTakenYou => 'You have control';

  @override
  String togetherTakenFromYou(String who) {
    return '$who took control. You\'re watching.';
  }

  @override
  String togetherTaken(String who) {
    return '$who took control';
  }

  @override
  String get togetherReleasedYou =>
      'You stopped controlling. You\'re watching.';

  @override
  String togetherReleased(String who) {
    return '$who stopped controlling. Nobody is in control now.';
  }

  @override
  String togetherDeclined(String by) {
    return '$by said not now';
  }

  @override
  String get togetherUnanswered => 'Nobody answered your ask for control';

  @override
  String togetherRemoved(String by, String who) {
    return '$by removed $who';
  }

  @override
  String togetherLocalMouse(String who) {
    return '$who at the computer moved the mouse';
  }

  @override
  String togetherLocalKeyboard(String who) {
    return '$who at the computer is typing';
  }

  @override
  String togetherNamesTwo(String a, String b) {
    return '$a and $b';
  }

  @override
  String togetherNamesMany(String a, String b, int n) {
    return '$a, $b and $n more';
  }

  @override
  String get togetherHandOver => 'Hand Over';

  @override
  String togetherHandOverTitle(String name) {
    return 'Hand Over to $name?';
  }

  @override
  String togetherHandOverBody(String name, String host) {
    return '$name gets control and keeps helping. You leave $host, and the person you\'re helping stays connected.';
  }

  @override
  String togetherHandedYou(String by) {
    return '$by handed over to you. You have control.';
  }

  @override
  String togetherHanded(String by, String who) {
    return '$by handed over to $who';
  }

  @override
  String get togetherInviteHelper => 'Invite a Helper';

  @override
  String get togetherInviteHelperCopied =>
      'Link copied. It works once, for 15 minutes, and the person you\'re helping is asked to allow it.';

  @override
  String get togetherInviteHelperNone =>
      'Only a helper in this session can invite another.';

  @override
  String get togetherInviteFailed => 'Couldn\'t make a link.';

  @override
  String get helperInviteBadTitle => 'This Invite Doesn\'t Work';

  @override
  String get helperInviteGone =>
      'That invite has been used or has run out. Ask for a new one.';

  @override
  String get helperInviteHave => 'I Have a Helper Invite';

  @override
  String get helperInviteHaveBody =>
      'Asked to join someone else\'s help session?';

  @override
  String get helperInviteTitle => 'Open a Helper Invite';

  @override
  String get helperInviteBody =>
      'Paste the link the helper sent you. It works once, for 15 minutes, and the person being helped is asked to allow you.';

  @override
  String get helperInviteOpen => 'Open';

  @override
  String get helperInviteChecking => 'Checking the invite…';

  @override
  String get helperInviteLinkBad =>
      'That isn\'t a helper invite link. Paste the whole link.';

  @override
  String helperInviteOtherServer(String address, String server) {
    return 'This invite is for $address, and you\'re signed in to $server. Sign out, then sign in to $address to use it.';
  }

  @override
  String helperInviteSignInFirst(String server) {
    return 'Sign in to $server to open the helper invite.';
  }

  @override
  String sessionHandedOver(String host) {
    return 'You handed $host over. Your session ended.';
  }

  @override
  String sessionInUseOne(String who, String host) {
    return '$who is helping on $host. A phone or browser being helped has one helper at a time, so connecting here ends their session.';
  }

  @override
  String evHelperInvited(String who, String pc) {
    return '$who invited a helper to $pc';
  }

  @override
  String evHelperInviteUsed(String viewer, String pc) {
    return '$viewer joined $pc from a helper invite';
  }

  @override
  String evHandedOver(String by, String pc, String viewer) {
    return '$by handed $pc over to $viewer';
  }

  @override
  String get runCommand => 'Run Command';

  @override
  String runCommandBody(String host) {
    return 'Runs a command on $host and shows what it prints.';
  }

  @override
  String runCommandUpdate(String host) {
    return 'Update the agent on $host to run commands.';
  }

  @override
  String runCommandOffThere(String host) {
    return 'Allow Run Command is off at $host. It\'s turned on in its agent\'s settings.';
  }

  @override
  String runCommandTitleOne(String host) {
    return 'Run Command on $host';
  }

  @override
  String runCommandTitleMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Run Command on $count Computers',
      one: 'Run Command on 1 Computer',
    );
    return '$_temp0';
  }

  @override
  String get runCommandField => 'Command';

  @override
  String get runCommandFieldHint =>
      'One line or several. Nothing can be typed into it while it runs.';

  @override
  String get runCommandAs => 'Run As';

  @override
  String get runCommandAsAgent => 'The Agent\'s Account';

  @override
  String get runCommandAsAgentHint =>
      'SYSTEM on Windows, root on Linux when the agent is the service; otherwise the account the agent runs as.';

  @override
  String get runCommandAsUser => 'The Signed-In User';

  @override
  String get runCommandAsUserHint =>
      'Whoever is signed in at the computer. Where nobody is, it isn\'t run.';

  @override
  String get runCommandShellHint =>
      'Windows runs it in PowerShell; Linux and macOS in sh.';

  @override
  String get runCommandTimeout => 'Time Limit';

  @override
  String runCommandSeconds(int count) {
    return '$count s';
  }

  @override
  String runCommandMinutes(int count) {
    return '$count min';
  }

  @override
  String get runCommandRun => 'Run';

  @override
  String runCommandConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Run This on $count Computers?',
      one: 'Run This on 1 Computer?',
    );
    return '$_temp0';
  }

  @override
  String get runCommandConfirmBody =>
      'It starts on each of them at once. Computers that are offline are skipped, never run on later.';

  @override
  String get runCommandResultsTitle => 'Command Results';

  @override
  String runCommandByWhen(String who, String when) {
    return '$who, $when';
  }

  @override
  String runCommandAsAccount(String account) {
    return 'As $account';
  }

  @override
  String get runStateRunning => 'Running';

  @override
  String get runStateDone => 'Done';

  @override
  String runStateFailed(int code) {
    return 'Failed (Exit $code)';
  }

  @override
  String get runStateFailedPlain => 'Failed';

  @override
  String get runStateTimedOut => 'Timed Out';

  @override
  String get runStateStopped => 'Stopped';

  @override
  String get runStateOffline => 'Offline';

  @override
  String get runStateNotAllowed => 'Not Allowed';

  @override
  String get runStateNoUser => 'Nobody Signed In';

  @override
  String get runStateUpdate => 'Update the Agent';

  @override
  String get runStateLost => 'Connection Lost';

  @override
  String get runStateError => 'Couldn\'t Start';

  @override
  String get runWhyOffline =>
      'It was offline, so it wasn\'t run. Commands are never queued for later.';

  @override
  String get runWhyNotAllowed =>
      'Allow Run Command is off in its agent\'s settings.';

  @override
  String get runWhyNoUser => 'Nobody was signed in there, so it wasn\'t run.';

  @override
  String get runWhyUpdate =>
      'Its agent is too old to run commands. Update it, then run this again.';

  @override
  String get runWhyLost => 'It stopped answering while the command ran.';

  @override
  String get runWhyTimedOut =>
      'It was stopped at the time limit, with everything it started.';

  @override
  String get runWhyStopped => 'It was stopped, with everything it started.';

  @override
  String runSummaryRunning(int count) {
    return '$count running';
  }

  @override
  String runSummaryDone(int count) {
    return '$count done';
  }

  @override
  String runSummaryFailed(int count) {
    return '$count failed';
  }

  @override
  String runSummaryTimedOut(int count) {
    return '$count timed out';
  }

  @override
  String runSummaryStopped(int count) {
    return '$count stopped';
  }

  @override
  String runSummaryLost(int count) {
    return '$count lost';
  }

  @override
  String runSummaryError(int count) {
    return '$count couldn\'t start';
  }

  @override
  String runSummaryOffline(int count) {
    return '$count offline';
  }

  @override
  String runSummaryNotAllowed(int count) {
    return '$count not allowed';
  }

  @override
  String runSummaryNoUser(int count) {
    return '$count with nobody signed in';
  }

  @override
  String runSummaryUpdate(int count) {
    return '$count to update';
  }

  @override
  String get runOutputCut => 'Output cut at 256 KB.';

  @override
  String get runOutputNone => 'Nothing printed.';

  @override
  String get runOutputWaiting => 'Nothing printed yet.';

  @override
  String get runStop => 'Stop';

  @override
  String get runAgain => 'Run Again';

  @override
  String get runRecent => 'Recent Commands';

  @override
  String get adminRunCommand => 'Run Command';

  @override
  String get adminRunCommandBody =>
      'Owners and admins can run a command on their computers from the Computers page or a computer\'s own page. Off: nobody can, and each run in Activity stays.';

  @override
  String evCommandRun(String who, String pc, String command) {
    return '$who ran a command on $pc: $command';
  }

  @override
  String get evCommandOutcomeDone => ' (done)';

  @override
  String evCommandOutcomeFailed(int code) {
    return ' (failed, exit $code)';
  }

  @override
  String get evCommandOutcomeFailedPlain => ' (failed)';

  @override
  String get evCommandOutcomeTimedOut => ' (timed out)';

  @override
  String get evCommandOutcomeStopped => ' (stopped)';

  @override
  String get evCommandOutcomeOffline => ' (offline, not run)';

  @override
  String get evCommandOutcomeNotAllowed => ' (not allowed there, not run)';

  @override
  String get evCommandOutcomeNoUser => ' (nobody signed in, not run)';

  @override
  String get evCommandOutcomeUpdate => ' (agent too old, not run)';

  @override
  String get evCommandOutcomeError => ' (couldn\'t start)';

  @override
  String get evCommandOutcomeLost => ' (connection lost)';

  @override
  String evRunCommandOn(String who) {
    return '$who turned on Run Command';
  }

  @override
  String evRunCommandOff(String who) {
    return '$who turned off Run Command';
  }

  @override
  String get helpReportNotice =>
      'A report of this session, with the chat, goes to the helper\'s server.';

  @override
  String get helpReportNoticeShort =>
      'A report of this session goes to the helper\'s server.';

  @override
  String get reportsTitle => 'Session Reports';

  @override
  String reportsIntro(int days) {
    return 'A report of every help session: who helped, what was asked and answered, the chat and the files. Kept $days days, for the helpers in it and admins.';
  }

  @override
  String get reportsEmptyTitle => 'No Session Reports Yet';

  @override
  String get reportsEmptyBody =>
      'Each help session leaves a report here when it ends.';

  @override
  String get reportTitle => 'Session Report';

  @override
  String get reportView => 'View Report';

  @override
  String get reportsHelpBody => 'Earlier help sessions?';

  @override
  String get reportSummary => 'Summary';

  @override
  String get reportComputer => 'Computer';

  @override
  String get reportSystem => 'System';

  @override
  String get reportPerson => 'Person Helped';

  @override
  String get reportHelper => 'Helper';

  @override
  String get reportStarted => 'Started';

  @override
  String get reportEnded => 'Ended';

  @override
  String get reportDuration => 'Duration';

  @override
  String get reportHow => 'How It Ended';

  @override
  String get reportHowPerson => 'The person being helped ended it';

  @override
  String reportHowHelper(String name) {
    return '$name ended it';
  }

  @override
  String get reportHowLost => 'The connection was lost';

  @override
  String get reportHowLive => 'Still going';

  @override
  String reportMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
      zero: 'No messages',
    );
    return '$_temp0';
  }

  @override
  String reportFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
      zero: 'no files',
    );
    return '$_temp0';
  }

  @override
  String reportClipboard(int to, int from) {
    String _temp0 = intl.Intl.pluralLogic(
      to,
      locale: localeName,
      other: '$to times',
      one: '1 time',
    );
    return 'Clipboard used $_temp0 to this computer, $from from it';
  }

  @override
  String get reportPeople => 'People';

  @override
  String get reportPeopleNone => 'Nobody connected.';

  @override
  String get reportInvited => 'Invited';

  @override
  String reportStayed(String from) {
    return '$from to the end';
  }

  @override
  String reportStretch(String from, String to) {
    return '$from to $to';
  }

  @override
  String get reportTimeline => 'Timeline';

  @override
  String get reportPicture => '(picture)';

  @override
  String reportChatHere(String name) {
    return '$name, at the computer';
  }

  @override
  String reportFileIn(String name, String size) {
    return '$name sent to this computer ($size)';
  }

  @override
  String reportFileOut(String name, String size) {
    return '$name fetched from this computer ($size)';
  }

  @override
  String reportFileStopped(String done) {
    return 'Stopped at the computer after $done';
  }

  @override
  String reportFileCanceled(String done) {
    return 'Canceled after $done';
  }

  @override
  String reportFileFailed(String done) {
    return 'Didn\'t finish: $done came';
  }

  @override
  String reportAllowed(String who) {
    return '$who was allowed in';
  }

  @override
  String reportAllowedWatch(String who) {
    return '$who was allowed to watch only';
  }

  @override
  String reportAllowedTen(String who) {
    return '$who was allowed in, and again for ten minutes';
  }

  @override
  String reportDenied(String who) {
    return '$who wasn\'t allowed in';
  }

  @override
  String reportAskedAt(String time) {
    return 'Asked at $time';
  }

  @override
  String reportDrew(String who) {
    return '$who drew on the screen';
  }

  @override
  String get reportCut =>
      'The chat ran past 1 MB, so the end of it isn\'t in this report.';

  @override
  String get reportSourceOlder =>
      'The computer\'s agent is older, so its chat and log aren\'t in this report.';

  @override
  String get reportSourcePhone =>
      'A phone being helped keeps its chat and files to itself, so this report has what the server saw.';

  @override
  String get reportSourceBrowser =>
      'A browser being helped keeps its chat and files to itself, so this report has what the server saw.';

  @override
  String get reportSourceMissing =>
      'The computer\'s part never came (its agent closed without sending it, or crashed), so its chat and log aren\'t in this report.';

  @override
  String get reportSourceWaiting =>
      'The computer\'s part of this report is on its way.';

  @override
  String get reportSourceLive =>
      'This help session is still going: the report fills in as it ends.';

  @override
  String get reportTechnicalLog => 'Technical Log';

  @override
  String get reportLogNone => 'The computer sent no log.';

  @override
  String get reportLogCopied => 'Log copied';

  @override
  String get reportLogCopy => 'Copy';

  @override
  String get reportLogDownload => 'Download';

  @override
  String get reportLogCopyFailed =>
      'Couldn\'t copy the log. Use Download instead.';

  @override
  String get reportExport => 'Export';

  @override
  String get reportExportText => 'Text';

  @override
  String get reportExportCsv => 'CSV';

  @override
  String get reportExportJson => 'JSON';

  @override
  String get reportPrint => 'Print';

  @override
  String reportKeptUntil(String date) {
    return 'Kept until $date';
  }

  @override
  String reportHelpers(String names) {
    return 'Helped by $names';
  }

  @override
  String get reportColTime => 'Time';

  @override
  String get reportColWho => 'Who';

  @override
  String get reportColWhat => 'What Happened';

  @override
  String get reportColDetails => 'Details';

  @override
  String get adminRecordSessions => 'Record Sessions';

  @override
  String get adminRecordSessionsBody =>
      'Every session on a joined computer is recorded by that computer and kept on this server, for admins and the computer\'s owner. The person at the computer and everyone connected are told. Help sessions aren\'t recorded.';

  @override
  String get adminRecordingsKeepFor => 'Keep For';

  @override
  String get adminRecordingsDays => 'Days';

  @override
  String get adminRecordingsMostSpace => 'Most Space';

  @override
  String get adminRecordingsGb => 'GB';

  @override
  String get adminRecordingsLimitsBody =>
      'Recordings go once they\'re older than this, and the oldest go first once they take more space than this.';

  @override
  String adminRecordingsUsed(String used, String most, String folder) {
    return 'Recordings take $used of $most, in $folder.';
  }

  @override
  String get recordingsTitle => 'Recordings';

  @override
  String recordingsIntro(int days, String space) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return 'Sessions recorded by their computers, kept $_temp0 and within $space.';
  }

  @override
  String get recordingsOff =>
      'Record Sessions is off, so new sessions aren\'t recorded. An admin turns it on in Server > Features.';

  @override
  String get recordingsEmptyTitle => 'No Recordings Yet';

  @override
  String get recordingsEmptyBody =>
      'With Record Sessions on, each session on a joined computer shows here once it ends.';

  @override
  String get recordingsNoMatch => 'No recordings match these filters.';

  @override
  String get recordingsComputer => 'Computer';

  @override
  String get recordingsAllComputers => 'All Computers';

  @override
  String get recordingsPerson => 'Person';

  @override
  String get recordingsEveryone => 'Everyone';

  @override
  String get recordingTitle => 'Recording';

  @override
  String recordingPart(String n) {
    return 'Part $n';
  }

  @override
  String recordingArriving(String percent) {
    return 'Arriving from the computer, $percent%';
  }

  @override
  String get recordingCutRestarted =>
      'Cut short: the computer restarted or its agent stopped.';

  @override
  String get recordingCutDiskFull =>
      'Cut short: the computer\'s disk was full.';

  @override
  String get recordingCutFailed =>
      'Cut short: the computer couldn\'t write it.';

  @override
  String get recordingCutDropped =>
      'Removed unsent: more was waiting on the computer than it may keep.';

  @override
  String get recordingNotKept => 'Nothing of this session could be kept.';

  @override
  String get recordingWhyRestarted =>
      'the computer restarted or its agent stopped';

  @override
  String get recordingWhyDiskFull => 'the computer\'s disk was full';

  @override
  String get recordingWhyFailed => 'the computer couldn\'t write it';

  @override
  String get recordingWhyDropped =>
      'the computer removed it unsent, with more waiting than it may keep';

  @override
  String get recordingPeople => 'People';

  @override
  String recordingPersonUnconfirmed(String name) {
    return '$name (unconfirmed)';
  }

  @override
  String get recordingPeopleUnconfirmedHint =>
      'Unconfirmed: they connected straight to the computer, not through this server, so only the computer says who they were.';

  @override
  String get recordingStarted => 'Started';

  @override
  String get recordingLength => 'Length';

  @override
  String get recordingSize => 'Size';

  @override
  String get recordingPicture => 'Picture';

  @override
  String recordingPictureValue(String codec, String width, String height) {
    return '$codec at $width × $height';
  }

  @override
  String get recordingSound => 'Sound';

  @override
  String get recordingSoundYes => 'The computer\'s sound is in it';

  @override
  String get recordingSoundNo => 'No sound (nobody had it on)';

  @override
  String get recordingPlay => 'Play';

  @override
  String get recordingDownload => 'Download';

  @override
  String get recordingDelete => 'Delete';

  @override
  String get recordingDeleteTitle => 'Delete Recording?';

  @override
  String recordingDeleteBody(String pc, String when) {
    return 'The recording of $pc from $when is deleted from the server for good. Activity keeps that it was.';
  }

  @override
  String get recordingDeleted => 'Recording deleted';

  @override
  String get recordingH265Browser =>
      'This browser can\'t play H.265. Download it to watch it in a player that can.';

  @override
  String get recordingPlayApp => 'Opens in this device\'s video player.';

  @override
  String recordingPlayFailed(String why) {
    return 'Couldn\'t open the recording: $why';
  }

  @override
  String get recordingGoneTitle => 'Recording Not Found';

  @override
  String get recordingGoneBody =>
      'It was deleted, or it\'s older than recordings are kept.';

  @override
  String get sessionRecordedBadge => 'Recorded';

  @override
  String get sessionRecordedTip =>
      'This session is recorded, and the recording is kept on the Periscope Server.';

  @override
  String sessionRecordedOlder(String host) {
    return 'Update the agent on $host to record its sessions.';
  }

  @override
  String get activityPlayRecording => 'Play Recording';

  @override
  String evRecordingOn(String who) {
    return '$who turned on Record Sessions';
  }

  @override
  String evRecordingOff(String who) {
    return '$who turned off Record Sessions';
  }

  @override
  String evRecordingsKept(String who, int days, String gb) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$who set recordings to be kept $_temp0, within $gb GB';
  }

  @override
  String evRecordingsPrunedSpace(int count, String computers, String gb) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recordings',
      one: 'A recording',
    );
    return '$_temp0 of $computers removed to keep recordings within $gb GB';
  }

  @override
  String evRecordingsPrunedAge(int count, String computers, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recordings',
      one: 'A recording',
    );
    String _temp1 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0 of $computers removed after $_temp1';
  }

  @override
  String evRecordingsPrunedUnfinished(int count, String computers) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recordings',
      one: 'A recording',
    );
    return '$_temp0 of $computers removed: still not all there after a week';
  }

  @override
  String evRecordingSaved(
    String pc,
    String length,
    String size,
    String people,
  ) {
    return 'A recording of $pc was kept: $length, $size, with $people';
  }

  @override
  String evRecordingSavedCut(
    String pc,
    String length,
    String size,
    String people,
  ) {
    return 'A recording of $pc was kept, cut short: $length, $size, with $people';
  }

  @override
  String evRecordingSavedNoPeople(String pc, String length, String size) {
    return 'A recording of $pc was kept: $length, $size';
  }

  @override
  String evRecordingSavedCutNoPeople(String pc, String length, String size) {
    return 'A recording of $pc was kept, cut short: $length, $size';
  }

  @override
  String evRecordingNotKept(String pc, String why) {
    return 'A session on $pc couldn\'t be recorded: $why';
  }

  @override
  String evRecordingViewed(String who, String pc) {
    return '$who played a recording of $pc';
  }

  @override
  String evRecordingDownloaded(String who, String pc) {
    return '$who downloaded a recording of $pc';
  }

  @override
  String evRecordingDeleted(String who, String pc, String length) {
    return '$who deleted a recording of $pc ($length)';
  }

  @override
  String evRecordingMissed(String pc) {
    return 'A session on $pc wasn\'t recorded: its agent is older. Update the agent on $pc to record its sessions.';
  }
}
