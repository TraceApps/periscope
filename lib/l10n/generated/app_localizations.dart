import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @hostsWakeAndConnectBody.
  ///
  /// In en, this message translates to:
  /// **'{host} isn\'t answering. Wake it and connect when it\'s up?'**
  String hostsWakeAndConnectBody(String host);

  /// No description provided for @hostsWakeBody.
  ///
  /// In en, this message translates to:
  /// **'Wake {host}?'**
  String hostsWakeBody(String host);

  /// No description provided for @hostsWakeSent.
  ///
  /// In en, this message translates to:
  /// **'Wake sent to {host}.'**
  String hostsWakeSent(String host);

  /// No description provided for @hostsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {host}?'**
  String hostsDeleteTitle(String host);

  /// No description provided for @hostsDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Its saved password, preview and port forwards go with it. This can\'t be undone.'**
  String get hostsDeleteBody;

  /// No description provided for @hostsDeleteBodyApp.
  ///
  /// In en, this message translates to:
  /// **'Its saved password, preview and port forwards go with it, and it\'s deleted from the web console too. This can\'t be undone.'**
  String get hostsDeleteBodyApp;

  /// A filter chip for a host tag.
  ///
  /// In en, this message translates to:
  /// **'#{tag}'**
  String hostsTagFilter(String tag);

  /// No description provided for @hostsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 computer} other{{count} computers}}'**
  String hostsCount(int count);

  /// Shown in the host summary while reachability is being checked.
  ///
  /// In en, this message translates to:
  /// **'checking'**
  String get hostsChecking;

  /// No description provided for @hostsOnlineCount.
  ///
  /// In en, this message translates to:
  /// **'{count} online'**
  String hostsOnlineCount(int count);

  /// No description provided for @hostsAsleepCount.
  ///
  /// In en, this message translates to:
  /// **'{count} asleep'**
  String hostsAsleepCount(int count);

  /// No description provided for @hostsInUseCount.
  ///
  /// In en, this message translates to:
  /// **'{count} in use'**
  String hostsInUseCount(Object count);

  /// No description provided for @hostsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add the computers you connect to, and see at a glance which are on.'**
  String get hostsEmptyBody;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Periscope'**
  String get welcomeTitle;

  /// No description provided for @welcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Reach your computers from anywhere: through your own Periscope Server, or straight from this device.'**
  String get welcomeBody;

  /// No description provided for @welcomeSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In to Your Server'**
  String get welcomeSignIn;

  /// No description provided for @welcomeSignInBody.
  ///
  /// In en, this message translates to:
  /// **'Its address, or the setup link from its log for a new one.'**
  String get welcomeSignInBody;

  /// No description provided for @welcomeWithout.
  ///
  /// In en, this message translates to:
  /// **'Use Without a Server'**
  String get welcomeWithout;

  /// No description provided for @welcomeWithoutBody.
  ///
  /// In en, this message translates to:
  /// **'Add RDP, VNC and SSH machines on this device, or find them on this network.'**
  String get welcomeWithoutBody;

  /// No description provided for @firstTitle.
  ///
  /// In en, this message translates to:
  /// **'Add This Computer'**
  String get firstTitle;

  /// No description provided for @firstBody.
  ///
  /// In en, this message translates to:
  /// **'Install Periscope on the computer this is open on: it joins this server, and you can reach it from anywhere.'**
  String get firstBody;

  /// No description provided for @firstWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for this computer to check in…'**
  String get firstWaiting;

  /// No description provided for @firstJoined.
  ///
  /// In en, this message translates to:
  /// **'{name} Is In'**
  String firstJoined(String name);

  /// No description provided for @firstJoinedBody.
  ///
  /// In en, this message translates to:
  /// **'Its agent starts on its own from now on, so it\'s there whenever the computer is on.'**
  String get firstJoinedBody;

  /// No description provided for @firstAnother.
  ///
  /// In en, this message translates to:
  /// **'Another Computer'**
  String get firstAnother;

  /// No description provided for @firstMany.
  ///
  /// In en, this message translates to:
  /// **'Many Computers'**
  String get firstMany;

  /// No description provided for @firstHost.
  ///
  /// In en, this message translates to:
  /// **'A Machine Without the Agent'**
  String get firstHost;

  /// A host address reached through an SSH host.
  ///
  /// In en, this message translates to:
  /// **'{endpoint}  via {jump}'**
  String hostCardVia(String endpoint, String jump);

  /// No description provided for @hostCardForwards.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 forward} other{{count} forwards}}'**
  String hostCardForwards(int count);

  /// No description provided for @sessionsDisconnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Disconnect from {host}?'**
  String sessionsDisconnectTitle(String host);

  /// No description provided for @navHosts.
  ///
  /// In en, this message translates to:
  /// **'Computers'**
  String get navHosts;

  /// No description provided for @navFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get navFiles;

  /// No description provided for @navSessions.
  ///
  /// In en, this message translates to:
  /// **'Sessions'**
  String get navSessions;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @navServer.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get navServer;

  /// No description provided for @navYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get navYou;

  /// No description provided for @navAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get navAdmin;

  /// No description provided for @navSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In to a Server'**
  String get navSignIn;

  /// No description provided for @hostsWakeAndConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake and Connect?'**
  String get hostsWakeAndConnectTitle;

  /// No description provided for @hostsWakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake Host?'**
  String get hostsWakeTitle;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get commonBack;

  /// No description provided for @settingsThisComputer.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get settingsThisComputer;

  /// No description provided for @settingsThisComputerSummary.
  ///
  /// In en, this message translates to:
  /// **'Let your other devices connect here'**
  String get settingsThisComputerSummary;

  /// No description provided for @settingsKeywordsThisComputer.
  ///
  /// In en, this message translates to:
  /// **'remote access agent host share screen allow connect to this computer unattended pair devices password one-time code'**
  String get settingsKeywordsThisComputer;

  /// No description provided for @remoteAccessAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow Remote Access'**
  String get remoteAccessAllow;

  /// No description provided for @remoteAccessAllowBody.
  ///
  /// In en, this message translates to:
  /// **'Your other devices can connect to this computer with Periscope. It runs in the background and starts when you sign in.'**
  String get remoteAccessAllowBody;

  /// No description provided for @remoteAccessRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get remoteAccessRunning;

  /// No description provided for @remoteAccessRunningBody.
  ///
  /// In en, this message translates to:
  /// **'Paired devices can connect. New ones need someone here to allow them.'**
  String get remoteAccessRunningBody;

  /// No description provided for @remoteAccessStopped.
  ///
  /// In en, this message translates to:
  /// **'Not Running'**
  String get remoteAccessStopped;

  /// No description provided for @remoteAccessStoppedBody.
  ///
  /// In en, this message translates to:
  /// **'It was quit from its tray icon, and starts again when you next sign in.'**
  String get remoteAccessStoppedBody;

  /// No description provided for @remoteAccessManage.
  ///
  /// In en, this message translates to:
  /// **'Devices and Passwords'**
  String get remoteAccessManage;

  /// No description provided for @remoteAccessManageBody.
  ///
  /// In en, this message translates to:
  /// **'Paired devices, a password, one-time codes, and asking every time.'**
  String get remoteAccessManageBody;

  /// No description provided for @remoteAccessMissing.
  ///
  /// In en, this message translates to:
  /// **'This build of Periscope doesn\'t include the agent.'**
  String get remoteAccessMissing;

  /// No description provided for @remoteAccessFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t switch it: {error}'**
  String remoteAccessFailed(String error);

  /// No description provided for @hostsWakeAndConnect.
  ///
  /// In en, this message translates to:
  /// **'Wake and Connect'**
  String get hostsWakeAndConnect;

  /// No description provided for @commonWake.
  ///
  /// In en, this message translates to:
  /// **'Wake'**
  String get commonWake;

  /// No description provided for @hostsNeedsUsername.
  ///
  /// In en, this message translates to:
  /// **'Set a username on this host first'**
  String get hostsNeedsUsername;

  /// No description provided for @commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// No description provided for @hostsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search or type an address'**
  String get hostsSearchHint;

  /// No description provided for @commonClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get commonClear;

  /// No description provided for @statusOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get statusOnline;

  /// No description provided for @hostsTagline.
  ///
  /// In en, this message translates to:
  /// **'Remote desktops, terminals and files'**
  String get hostsTagline;

  /// No description provided for @hostsRecheckAll.
  ///
  /// In en, this message translates to:
  /// **'Recheck All Hosts'**
  String get hostsRecheckAll;

  /// No description provided for @hostsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Host'**
  String get hostsAdd;

  /// No description provided for @hostsClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear Filters'**
  String get hostsClearFilters;

  /// No description provided for @hostsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing Here Yet'**
  String get hostsEmptyTitle;

  /// No description provided for @hostsPointWakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake'**
  String get hostsPointWakeTitle;

  /// No description provided for @statusAsleep.
  ///
  /// In en, this message translates to:
  /// **'Asleep'**
  String get statusAsleep;

  /// No description provided for @statusOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get statusOffline;

  /// No description provided for @statusChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking'**
  String get statusChecking;

  /// No description provided for @statusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get statusUnknown;

  /// No description provided for @hostCardOpenTerminal.
  ///
  /// In en, this message translates to:
  /// **'Open Terminal'**
  String get hostCardOpenTerminal;

  /// No description provided for @hostCardOpenPage.
  ///
  /// In en, this message translates to:
  /// **'Open Its Page'**
  String get hostCardOpenPage;

  /// No description provided for @commonConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get commonConnect;

  /// No description provided for @hostCardBrowseFiles.
  ///
  /// In en, this message translates to:
  /// **'Browse Files'**
  String get hostCardBrowseFiles;

  /// No description provided for @hostCardPortForwards.
  ///
  /// In en, this message translates to:
  /// **'Port Forwards'**
  String get hostCardPortForwards;

  /// No description provided for @commonEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get commonEdit;

  /// No description provided for @commonDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get commonDuplicate;

  /// No description provided for @commonMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get commonMore;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get commonLoading;

  /// No description provided for @sessionsGoToHosts.
  ///
  /// In en, this message translates to:
  /// **'Go to Computers'**
  String get sessionsGoToHosts;

  /// No description provided for @sessionsYours.
  ///
  /// In en, this message translates to:
  /// **'Yours'**
  String get sessionsYours;

  /// No description provided for @sessionsEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get sessionsEveryone;

  /// No description provided for @sessionsOnYourComputers.
  ///
  /// In en, this message translates to:
  /// **'On Your Computers'**
  String get sessionsOnYourComputers;

  /// No description provided for @sessionsNothingOpen.
  ///
  /// In en, this message translates to:
  /// **'Nothing Open'**
  String get sessionsNothingOpen;

  /// No description provided for @sessionsNothingOpenBody.
  ///
  /// In en, this message translates to:
  /// **'A computer you connect to from here shows here while it\'s open.'**
  String get sessionsNothingOpenBody;

  /// No description provided for @sessionsNobodyElse.
  ///
  /// In en, this message translates to:
  /// **'Nobody else is connected right now.'**
  String get sessionsNobodyElse;

  /// No description provided for @sessionsDisconnectBody.
  ///
  /// In en, this message translates to:
  /// **'The session ends and anything unsaved on the other end stays there.'**
  String get sessionsDisconnectBody;

  /// No description provided for @sessionsStay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get sessionsStay;

  /// No description provided for @commonDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get commonDisconnect;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsAppearanceFollows.
  ///
  /// In en, this message translates to:
  /// **'Theme, accent and motion follow your account (the web console\'s too); text size and spacing are for this device.'**
  String get settingsAppearanceFollows;

  /// No description provided for @settingsConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get settingsConnections;

  /// No description provided for @settingsRemoteDesktop.
  ///
  /// In en, this message translates to:
  /// **'Remote Desktop'**
  String get settingsRemoteDesktop;

  /// No description provided for @settingsTouchInput.
  ///
  /// In en, this message translates to:
  /// **'Touch and Input'**
  String get settingsTouchInput;

  /// No description provided for @settingsTerminal.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get settingsTerminal;

  /// No description provided for @settingsSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSecurity;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsAppearanceSummary.
  ///
  /// In en, this message translates to:
  /// **'Theme, accent, text size and layout'**
  String get settingsAppearanceSummary;

  /// No description provided for @settingsConnectionsSummary.
  ///
  /// In en, this message translates to:
  /// **'Checking hosts and keeping sessions going'**
  String get settingsConnectionsSummary;

  /// No description provided for @settingsRemoteDesktopSummary.
  ///
  /// In en, this message translates to:
  /// **'Scaling, quality, sound and clipboard'**
  String get settingsRemoteDesktopSummary;

  /// No description provided for @settingsTouchInputSummary.
  ///
  /// In en, this message translates to:
  /// **'Trackpad, pointer speed and keys'**
  String get settingsTouchInputSummary;

  /// No description provided for @settingsTerminalSummary.
  ///
  /// In en, this message translates to:
  /// **'Snippets, colors and font size'**
  String get settingsTerminalSummary;

  /// No description provided for @settingsSecuritySummary.
  ///
  /// In en, this message translates to:
  /// **'App lock, SSH keys and trusted servers'**
  String get settingsSecuritySummary;

  /// No description provided for @settingsAboutSummary.
  ///
  /// In en, this message translates to:
  /// **'Version, updates and diagnostics'**
  String get settingsAboutSummary;

  /// No description provided for @settingsHelp.
  ///
  /// In en, this message translates to:
  /// **'Help and Support'**
  String get settingsHelp;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsVersion(String version);

  /// No description provided for @settingsEngineFailed.
  ///
  /// In en, this message translates to:
  /// **'Periscope\'s connection engine didn\'t load, so remote desktops and terminals can\'t open. Copy the details into a report.'**
  String get settingsEngineFailed;

  /// No description provided for @settingsEngineCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy Details'**
  String get settingsEngineCopy;

  /// No description provided for @trustedForgetTitle.
  ///
  /// In en, this message translates to:
  /// **'Forget {endpoint}?'**
  String trustedForgetTitle(String endpoint);

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @settingsPureBlack.
  ///
  /// In en, this message translates to:
  /// **'Pure Black'**
  String get settingsPureBlack;

  /// No description provided for @settingsPureBlackBody.
  ///
  /// In en, this message translates to:
  /// **'True black backgrounds in the dark theme. Easier on OLED screens and in the dark.'**
  String get settingsPureBlackBody;

  /// No description provided for @settingsAccent.
  ///
  /// In en, this message translates to:
  /// **'Accent'**
  String get settingsAccent;

  /// No description provided for @settingsAccentFooter.
  ///
  /// In en, this message translates to:
  /// **'Used for buttons, links and what\'s selected. Online, asleep and offline keep their own colors.'**
  String get settingsAccentFooter;

  /// No description provided for @settingsLayoutText.
  ///
  /// In en, this message translates to:
  /// **'Layout and Text'**
  String get settingsLayoutText;

  /// No description provided for @settingsTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text Size'**
  String get settingsTextSize;

  /// No description provided for @settingsCompact.
  ///
  /// In en, this message translates to:
  /// **'Tight Spacing'**
  String get settingsCompact;

  /// No description provided for @settingsCompactBody.
  ///
  /// In en, this message translates to:
  /// **'Tighter spacing, more on screen at once.'**
  String get settingsCompactBody;

  /// No description provided for @settingsHostLayout.
  ///
  /// In en, this message translates to:
  /// **'Host Layout'**
  String get settingsHostLayout;

  /// No description provided for @commonAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get commonAutomatic;

  /// No description provided for @settingsGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get settingsGrid;

  /// No description provided for @settingsList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get settingsList;

  /// No description provided for @settingsPreviews.
  ///
  /// In en, this message translates to:
  /// **'Screen Previews'**
  String get settingsPreviews;

  /// No description provided for @settingsPreviewsBody.
  ///
  /// In en, this message translates to:
  /// **'Host cards show each desktop or terminal as it was when you last left it.'**
  String get settingsPreviewsBody;

  /// No description provided for @settingsReduceMotion.
  ///
  /// In en, this message translates to:
  /// **'Reduce Motion'**
  String get settingsReduceMotion;

  /// No description provided for @settingsReduceMotionBody.
  ///
  /// In en, this message translates to:
  /// **'Fewer animations, whatever the system setting.'**
  String get settingsReduceMotionBody;

  /// No description provided for @settingsProbe.
  ///
  /// In en, this message translates to:
  /// **'Check Hosts Automatically'**
  String get settingsProbe;

  /// No description provided for @settingsProbeBody.
  ///
  /// In en, this message translates to:
  /// **'A brief check of each host to see if it\'s up: when the app opens, each minute while the list is showing, and when you come back to it. Turn off on metered connections.'**
  String get settingsProbeBody;

  /// No description provided for @settingsWakeRouter.
  ///
  /// In en, this message translates to:
  /// **'Router'**
  String get settingsWakeRouter;

  /// No description provided for @settingsWakeRouterBody.
  ///
  /// In en, this message translates to:
  /// **'Wake machines from anywhere and find their addresses, through your router over SSH.'**
  String get settingsWakeRouterBody;

  /// No description provided for @settingsWakeRouterClear.
  ///
  /// In en, this message translates to:
  /// **'Remove as Router'**
  String get settingsWakeRouterClear;

  /// No description provided for @settingsWakeOnConnect.
  ///
  /// In en, this message translates to:
  /// **'Wake Before Connecting'**
  String get settingsWakeOnConnect;

  /// No description provided for @settingsWakeOnConnectBody.
  ///
  /// In en, this message translates to:
  /// **'Connecting to a sleeping host with a MAC address wakes it and waits until it answers.'**
  String get settingsWakeOnConnectBody;

  /// No description provided for @settingsConfirmWake.
  ///
  /// In en, this message translates to:
  /// **'Confirm Before Waking'**
  String get settingsConfirmWake;

  /// No description provided for @settingsConfirmWakeBody.
  ///
  /// In en, this message translates to:
  /// **'Asks before waking a machine, so it never wakes by accident.'**
  String get settingsConfirmWakeBody;

  /// No description provided for @settingsAutoReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect Automatically'**
  String get settingsAutoReconnect;

  /// No description provided for @settingsAutoReconnectBody.
  ///
  /// In en, this message translates to:
  /// **'A dropped session tries again a few times before giving up.'**
  String get settingsAutoReconnectBody;

  /// No description provided for @settingsStayConnected.
  ///
  /// In en, this message translates to:
  /// **'Stay Connected in the Background'**
  String get settingsStayConnected;

  /// No description provided for @settingsStayConnectedBody.
  ///
  /// In en, this message translates to:
  /// **'Sessions keep running in the background, with a notification. Off, Android may close them.'**
  String get settingsStayConnectedBody;

  /// No description provided for @keepAliveChannel.
  ///
  /// In en, this message translates to:
  /// **'Open Sessions'**
  String get keepAliveChannel;

  /// No description provided for @keepAliveOne.
  ///
  /// In en, this message translates to:
  /// **'Connected to {name}'**
  String keepAliveOne(String name);

  /// No description provided for @keepAliveMany.
  ///
  /// In en, this message translates to:
  /// **'{count} connections open'**
  String keepAliveMany(int count);

  /// No description provided for @keepAliveBody.
  ///
  /// In en, this message translates to:
  /// **'Stays open while Periscope is in the background.'**
  String get keepAliveBody;

  /// No description provided for @keepAliveDisconnectAll.
  ///
  /// In en, this message translates to:
  /// **'Disconnect All'**
  String get keepAliveDisconnectAll;

  /// No description provided for @settingsConfirmDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Confirm Before Disconnecting'**
  String get settingsConfirmDisconnect;

  /// No description provided for @settingsConfirmDisconnectBody.
  ///
  /// In en, this message translates to:
  /// **'Asks before closing a live session.'**
  String get settingsConfirmDisconnectBody;

  /// No description provided for @settingsDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get settingsDisplay;

  /// No description provided for @settingsDisplayFooter.
  ///
  /// In en, this message translates to:
  /// **'Defaults for every host. A host can set its own resolution in its settings.'**
  String get settingsDisplayFooter;

  /// No description provided for @settingsScaling.
  ///
  /// In en, this message translates to:
  /// **'Scaling'**
  String get settingsScaling;

  /// No description provided for @settingsScalingFitBody.
  ///
  /// In en, this message translates to:
  /// **'The whole desktop, with bars where the shapes differ.'**
  String get settingsScalingFitBody;

  /// No description provided for @settingsScalingFillBody.
  ///
  /// In en, this message translates to:
  /// **'The window filled edge to edge; move to the edges to see the rest.'**
  String get settingsScalingFillBody;

  /// No description provided for @settingsScalingActualBody.
  ///
  /// In en, this message translates to:
  /// **'One remote pixel per screen pixel, sharpest for text.'**
  String get settingsScalingActualBody;

  /// No description provided for @settingsScalingFit.
  ///
  /// In en, this message translates to:
  /// **'Fit'**
  String get settingsScalingFit;

  /// No description provided for @settingsScalingFill.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get settingsScalingFill;

  /// No description provided for @settingsScalingActual.
  ///
  /// In en, this message translates to:
  /// **'Actual Size'**
  String get settingsScalingActual;

  /// No description provided for @settingsQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get settingsQuality;

  /// No description provided for @settingsQualityAutoBody.
  ///
  /// In en, this message translates to:
  /// **'Chosen from the connection.'**
  String get settingsQualityAutoBody;

  /// No description provided for @settingsQualityBestBody.
  ///
  /// In en, this message translates to:
  /// **'Full color and effects, for a fast network.'**
  String get settingsQualityBestBody;

  /// No description provided for @settingsQualityBalancedBody.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper and animations off, for everyday use.'**
  String get settingsQualityBalancedBody;

  /// No description provided for @settingsQualityBandwidthBody.
  ///
  /// In en, this message translates to:
  /// **'Everything cosmetic off, for mobile data and slow links.'**
  String get settingsQualityBandwidthBody;

  /// No description provided for @settingsQualityBest.
  ///
  /// In en, this message translates to:
  /// **'Best'**
  String get settingsQualityBest;

  /// No description provided for @settingsQualityBalanced.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get settingsQualityBalanced;

  /// No description provided for @settingsQualityBandwidth.
  ///
  /// In en, this message translates to:
  /// **'Low Bandwidth'**
  String get settingsQualityBandwidth;

  /// No description provided for @settingsSoundClipboard.
  ///
  /// In en, this message translates to:
  /// **'Sound, Clipboard and Files'**
  String get settingsSoundClipboard;

  /// No description provided for @settingsPlayAudio.
  ///
  /// In en, this message translates to:
  /// **'Play Sound'**
  String get settingsPlayAudio;

  /// No description provided for @settingsPlayAudioBody.
  ///
  /// In en, this message translates to:
  /// **'Sound from RDP and agent hosts plays on this device. Takes effect on the next connection.'**
  String get settingsPlayAudioBody;

  /// No description provided for @settingsShareClipboard.
  ///
  /// In en, this message translates to:
  /// **'Share Clipboard'**
  String get settingsShareClipboard;

  /// No description provided for @settingsShareClipboardBody.
  ///
  /// In en, this message translates to:
  /// **'Text copied on either side can be pasted on the other.'**
  String get settingsShareClipboardBody;

  /// No description provided for @settingsScreen.
  ///
  /// In en, this message translates to:
  /// **'Screen'**
  String get settingsScreen;

  /// No description provided for @settingsImmersive.
  ///
  /// In en, this message translates to:
  /// **'Full Screen on Phones'**
  String get settingsImmersive;

  /// No description provided for @settingsImmersiveBody.
  ///
  /// In en, this message translates to:
  /// **'Hides the status and navigation bars during a session.'**
  String get settingsImmersiveBody;

  /// No description provided for @settingsKeepScreenOn.
  ///
  /// In en, this message translates to:
  /// **'Keep Screen On'**
  String get settingsKeepScreenOn;

  /// No description provided for @settingsKeepScreenOnBody.
  ///
  /// In en, this message translates to:
  /// **'The screen doesn\'t sleep while a session is open.'**
  String get settingsKeepScreenOnBody;

  /// No description provided for @settingsTouch.
  ///
  /// In en, this message translates to:
  /// **'Touch'**
  String get settingsTouch;

  /// No description provided for @settingsTouchMode.
  ///
  /// In en, this message translates to:
  /// **'Touch Mode'**
  String get settingsTouchMode;

  /// No description provided for @settingsTouchTrackpadBody.
  ///
  /// In en, this message translates to:
  /// **'Drag to move a cursor, tap to click where it is. Precise on a small screen.'**
  String get settingsTouchTrackpadBody;

  /// No description provided for @settingsTouchDirectBody.
  ///
  /// In en, this message translates to:
  /// **'Tap exactly where you want to click.'**
  String get settingsTouchDirectBody;

  /// No description provided for @settingsTouchTrackpad.
  ///
  /// In en, this message translates to:
  /// **'Trackpad'**
  String get settingsTouchTrackpad;

  /// No description provided for @settingsTouchDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get settingsTouchDirect;

  /// No description provided for @settingsPointerSpeed.
  ///
  /// In en, this message translates to:
  /// **'Pointer Speed'**
  String get settingsPointerSpeed;

  /// No description provided for @settingsPointerSpeedBody.
  ///
  /// In en, this message translates to:
  /// **'How far the trackpad cursor moves for a swipe.'**
  String get settingsPointerSpeedBody;

  /// No description provided for @settingsNaturalScroll.
  ///
  /// In en, this message translates to:
  /// **'Natural Scrolling'**
  String get settingsNaturalScroll;

  /// No description provided for @settingsNaturalScrollBody.
  ///
  /// In en, this message translates to:
  /// **'Content follows your fingers, as on a phone. Off: it moves the other way, as with a wheel.'**
  String get settingsNaturalScrollBody;

  /// No description provided for @settingsShowKeyBar.
  ///
  /// In en, this message translates to:
  /// **'Special Keys'**
  String get settingsShowKeyBar;

  /// No description provided for @settingsShowKeyBarBody.
  ///
  /// In en, this message translates to:
  /// **'The bar with Esc, Tab, Ctrl, arrows and function keys opens with each session.'**
  String get settingsShowKeyBarBody;

  /// No description provided for @settingsColors.
  ///
  /// In en, this message translates to:
  /// **'Colors'**
  String get settingsColors;

  /// No description provided for @settingsText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get settingsText;

  /// No description provided for @settingsTerminalFooter.
  ///
  /// In en, this message translates to:
  /// **'Pinch in a terminal to change it there too.'**
  String get settingsTerminalFooter;

  /// No description provided for @settingsFontSize.
  ///
  /// In en, this message translates to:
  /// **'Font Size'**
  String get settingsFontSize;

  /// No description provided for @settingsSshKeys.
  ///
  /// In en, this message translates to:
  /// **'SSH Keys'**
  String get settingsSshKeys;

  /// No description provided for @settingsSshKeysBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in without passwords.'**
  String get settingsSshKeysBody;

  /// No description provided for @settingsTrustedServers.
  ///
  /// In en, this message translates to:
  /// **'Trusted Servers'**
  String get settingsTrustedServers;

  /// No description provided for @settingsTrustedServersBody.
  ///
  /// In en, this message translates to:
  /// **'SSH host keys and RDP certificates you have accepted.'**
  String get settingsTrustedServersBody;

  /// No description provided for @settingsSecretsTitle.
  ///
  /// In en, this message translates to:
  /// **'Where Secrets Live'**
  String get settingsSecretsTitle;

  /// No description provided for @settingsKeychain.
  ///
  /// In en, this message translates to:
  /// **'System Keychain'**
  String get settingsKeychain;

  /// No description provided for @settingsKeychainBody.
  ///
  /// In en, this message translates to:
  /// **'Passwords, private keys and API tokens are kept by the operating system, never in Periscope\'s own files.'**
  String get settingsKeychainBody;

  /// No description provided for @settingsAboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Remote desktops, terminals and files, in one place.'**
  String get settingsAboutTagline;

  /// No description provided for @settingsFromTraceApps.
  ///
  /// In en, this message translates to:
  /// **'from TraceApps'**
  String get settingsFromTraceApps;

  /// No description provided for @settingsLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open Source Licenses'**
  String get settingsLicenses;

  /// No description provided for @settingsEngine.
  ///
  /// In en, this message translates to:
  /// **'Protocol Engine'**
  String get settingsEngine;

  /// No description provided for @settingsThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeChoice.
  ///
  /// In en, this message translates to:
  /// **'{name} theme'**
  String settingsThemeChoice(String name);

  /// No description provided for @settingsAccentDefault.
  ///
  /// In en, this message translates to:
  /// **'Brass'**
  String get settingsAccentDefault;

  /// No description provided for @settingsAccentCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom Color'**
  String get settingsAccentCustom;

  /// No description provided for @settingsAccentCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom Accent'**
  String get settingsAccentCustomTitle;

  /// No description provided for @settingsHue.
  ///
  /// In en, this message translates to:
  /// **'Hue'**
  String get settingsHue;

  /// No description provided for @settingsSaturation.
  ///
  /// In en, this message translates to:
  /// **'Saturation'**
  String get settingsSaturation;

  /// No description provided for @settingsBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get settingsBrightness;

  /// No description provided for @settingsUseColor.
  ///
  /// In en, this message translates to:
  /// **'Use Color'**
  String get settingsUseColor;

  /// No description provided for @settingsRustCore.
  ///
  /// In en, this message translates to:
  /// **'Rust Core'**
  String get settingsRustCore;

  /// No description provided for @settingsEngineOk.
  ///
  /// In en, this message translates to:
  /// **'Loaded and responding'**
  String get settingsEngineOk;

  /// No description provided for @settingsProtocols.
  ///
  /// In en, this message translates to:
  /// **'Protocols'**
  String get settingsProtocols;

  /// No description provided for @settingsPipelineTest.
  ///
  /// In en, this message translates to:
  /// **'Frame Pipeline Test'**
  String get settingsPipelineTest;

  /// No description provided for @settingsPipelineTestBody.
  ///
  /// In en, this message translates to:
  /// **'Measures how fast frames reach the screen on this device.'**
  String get settingsPipelineTestBody;

  /// No description provided for @trustedForgetBody.
  ///
  /// In en, this message translates to:
  /// **'The next connection will ask you to check and trust it again.'**
  String get trustedForgetBody;

  /// No description provided for @trustedForget.
  ///
  /// In en, this message translates to:
  /// **'Forget'**
  String get trustedForget;

  /// No description provided for @trustedNone.
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get trustedNone;

  /// No description provided for @trustedNoneBody.
  ///
  /// In en, this message translates to:
  /// **'They appear here after you trust one.'**
  String get trustedNoneBody;

  /// No description provided for @trustedSshKeys.
  ///
  /// In en, this message translates to:
  /// **'SSH Host Keys'**
  String get trustedSshKeys;

  /// No description provided for @trustedRdpCerts.
  ///
  /// In en, this message translates to:
  /// **'RDP Certificates'**
  String get trustedRdpCerts;

  /// No description provided for @timeJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get timeJustNow;

  /// Minutes ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String timeMinutesAgo(int count);

  /// Hours ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count} h ago'**
  String timeHoursAgo(int count);

  /// No description provided for @timeYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get timeYesterday;

  /// No description provided for @timeToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get timeToday;

  /// No description provided for @timeUntil.
  ///
  /// In en, this message translates to:
  /// **'until {time}'**
  String timeUntil(String time);

  /// No description provided for @timeUntilTomorrow.
  ///
  /// In en, this message translates to:
  /// **'until tomorrow at {time}'**
  String timeUntilTomorrow(String time);

  /// No description provided for @timeUntilDay.
  ///
  /// In en, this message translates to:
  /// **'until {day} at {time}'**
  String timeUntilDay(String day, String time);

  /// No description provided for @timeSpan.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String timeSpan(String from, String to);

  /// Days ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count} days ago'**
  String timeDaysAgo(int count);

  /// No description provided for @sessionStageTunnel.
  ///
  /// In en, this message translates to:
  /// **'Opening a tunnel'**
  String get sessionStageTunnel;

  /// No description provided for @sessionStageConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get sessionStageConnecting;

  /// No description provided for @sessionStageVerifying.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you to check the certificate'**
  String get sessionStageVerifying;

  /// No description provided for @sessionStageSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in'**
  String get sessionStageSigningIn;

  /// No description provided for @sessionStageFirstPicture.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the first picture'**
  String get sessionStageFirstPicture;

  /// No description provided for @sessionStageReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting'**
  String get sessionStageReconnecting;

  /// No description provided for @sessionStageEnded.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get sessionStageEnded;

  /// No description provided for @sessionEditHost.
  ///
  /// In en, this message translates to:
  /// **'Edit Host'**
  String get sessionEditHost;

  /// No description provided for @sessionReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get sessionReconnect;

  /// No description provided for @sessionReconnectNow.
  ///
  /// In en, this message translates to:
  /// **'Reconnect Now'**
  String get sessionReconnectNow;

  /// No description provided for @sessionBackToComputers.
  ///
  /// In en, this message translates to:
  /// **'Back to Computers'**
  String get sessionBackToComputers;

  /// No description provided for @sessionChangeSignIn.
  ///
  /// In en, this message translates to:
  /// **'Change Sign-In'**
  String get sessionChangeSignIn;

  /// No description provided for @sessionClosedByServer.
  ///
  /// In en, this message translates to:
  /// **'The connection was closed.'**
  String get sessionClosedByServer;

  /// No description provided for @sessionEndedRemotely.
  ///
  /// In en, this message translates to:
  /// **'The session was ended on {host}.'**
  String sessionEndedRemotely(String host);

  /// No description provided for @sessionCertRejected.
  ///
  /// In en, this message translates to:
  /// **'Certificate not trusted. Nothing was sent to the server.'**
  String get sessionCertRejected;

  /// No description provided for @rdpErrNlaRequired.
  ///
  /// In en, this message translates to:
  /// **'{host} requires NLA (Network Level Authentication). Set Authentication to Automatic or NLA in its settings.'**
  String rdpErrNlaRequired(String host);

  /// No description provided for @rdpErrTlsRequired.
  ///
  /// In en, this message translates to:
  /// **'{host} requires TLS. Set Authentication to Automatic or TLS Only in its settings.'**
  String rdpErrTlsRequired(String host);

  /// No description provided for @rdpErrOldSecurityOnly.
  ///
  /// In en, this message translates to:
  /// **'{host} only offers the older Remote Desktop security, which Periscope doesn\'t use. On that computer, set Remote Desktop\'s security layer to Negotiate or TLS.'**
  String rdpErrOldSecurityOnly(String host);

  /// No description provided for @rdpErrEntraRequired.
  ///
  /// In en, this message translates to:
  /// **'{host} only takes Microsoft Entra ID sign-ins, which Periscope doesn\'t support. Allow NLA sign-ins on that computer.'**
  String rdpErrEntraRequired(String host);

  /// No description provided for @rdpErrClientCertificate.
  ///
  /// In en, this message translates to:
  /// **'{host} asks for a client certificate, which Periscope doesn\'t support.'**
  String rdpErrClientCertificate(String host);

  /// No description provided for @rdpErrNoServerCertificate.
  ///
  /// In en, this message translates to:
  /// **'{host} has no certificate for a secure connection. Set Authentication to NLA in its settings, or give Remote Desktop a certificate on that computer.'**
  String rdpErrNoServerCertificate(String host);

  /// No description provided for @rdpErrWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'{host} turned down the username or password. Check both and try again; a domain account may need its domain, as name@domain.'**
  String rdpErrWrongPassword(String host);

  /// No description provided for @rdpErrPasswordExpired.
  ///
  /// In en, this message translates to:
  /// **'The password for this account on {host} has expired or has to be changed. Change it on that computer or with your organization, then connect again.'**
  String rdpErrPasswordExpired(String host);

  /// No description provided for @rdpErrAccountLocked.
  ///
  /// In en, this message translates to:
  /// **'This account is locked on {host} after too many wrong passwords. Wait, or ask its administrator, then try again.'**
  String rdpErrAccountLocked(String host);

  /// No description provided for @rdpErrAccountDisabled.
  ///
  /// In en, this message translates to:
  /// **'This account is turned off on {host}. Ask its administrator.'**
  String rdpErrAccountDisabled(String host);

  /// No description provided for @rdpErrNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This account may not sign in to {host} over Remote Desktop. Add it to Remote Desktop Users there, or use another account.'**
  String rdpErrNotAllowed(String host);

  /// No description provided for @rdpErrLicensing.
  ///
  /// In en, this message translates to:
  /// **'{host} has no Remote Desktop license for this connection. Its administrator needs to check Remote Desktop licensing.'**
  String rdpErrLicensing(String host);

  /// No description provided for @rdpErrTls.
  ///
  /// In en, this message translates to:
  /// **'The secure connection to {host} couldn\'t be set up. Details has what went wrong.'**
  String rdpErrTls(String host);

  /// No description provided for @rdpErrGateway.
  ///
  /// In en, this message translates to:
  /// **'The Remote Desktop Gateway refused the connection to {host}. Check the gateway\'s address, and that it can reach {host}.'**
  String rdpErrGateway(String host);

  /// No description provided for @rdpErrGatewaySignIn.
  ///
  /// In en, this message translates to:
  /// **'The Remote Desktop Gateway turned down the sign-in for {host}. Check the gateway\'s username and password.'**
  String rdpErrGatewaySignIn(String host);

  /// No description provided for @rdpErrGatewayDenied.
  ///
  /// In en, this message translates to:
  /// **'The Remote Desktop Gateway doesn\'t let this account reach {host} (its access policy). Ask the gateway\'s administrator, or use another account.'**
  String rdpErrGatewayDenied(String host);

  /// No description provided for @rdpErrGatewayUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the Remote Desktop Gateway for {host}. Check the gateway\'s address, and that this network can reach it.'**
  String rdpErrGatewayUnreachable(String host);

  /// No description provided for @rdpEndOtherConnection.
  ///
  /// In en, this message translates to:
  /// **'Someone else connected to {host}, which ended this session.'**
  String rdpEndOtherConnection(String host);

  /// No description provided for @rdpEndIdle.
  ///
  /// In en, this message translates to:
  /// **'{host} ended the session after it was idle too long.'**
  String rdpEndIdle(String host);

  /// No description provided for @rdpEndTimeLimit.
  ///
  /// In en, this message translates to:
  /// **'{host} ended the session when its time limit for sessions ran out.'**
  String rdpEndTimeLimit(String host);

  /// No description provided for @rdpEndSignedOut.
  ///
  /// In en, this message translates to:
  /// **'The session on {host} was signed out.'**
  String rdpEndSignedOut(String host);

  /// No description provided for @rdpEndByAdmin.
  ///
  /// In en, this message translates to:
  /// **'An administrator on {host} ended this session.'**
  String rdpEndByAdmin(String host);

  /// No description provided for @rdpEndShutdown.
  ///
  /// In en, this message translates to:
  /// **'{host} is shutting down or restarting.'**
  String rdpEndShutdown(String host);

  /// No description provided for @sessionTouchTrackpad.
  ///
  /// In en, this message translates to:
  /// **'Touch Mode: Trackpad'**
  String get sessionTouchTrackpad;

  /// No description provided for @sessionTouchDirect.
  ///
  /// In en, this message translates to:
  /// **'Touch Mode: Direct'**
  String get sessionTouchDirect;

  /// No description provided for @sessionMonitors.
  ///
  /// In en, this message translates to:
  /// **'Monitors'**
  String get sessionMonitors;

  /// No description provided for @sessionAllMonitors.
  ///
  /// In en, this message translates to:
  /// **'All Monitors'**
  String get sessionAllMonitors;

  /// No description provided for @sessionVirtualDisplay.
  ///
  /// In en, this message translates to:
  /// **'Virtual Display'**
  String get sessionVirtualDisplay;

  /// No description provided for @sessionVirtualDisplayMaking.
  ///
  /// In en, this message translates to:
  /// **'Making a virtual display…'**
  String get sessionVirtualDisplayMaking;

  /// No description provided for @sessionVirtualDisplayAdded.
  ///
  /// In en, this message translates to:
  /// **'Virtual display added, sized to this screen. It goes when you disconnect.'**
  String get sessionVirtualDisplayAdded;

  /// No description provided for @sessionVirtualDisplayFailed.
  ///
  /// In en, this message translates to:
  /// **'The computer couldn\'t make a virtual display.'**
  String get sessionVirtualDisplayFailed;

  /// No description provided for @sessionFollowCursor.
  ///
  /// In en, this message translates to:
  /// **'Follow Remote Cursor'**
  String get sessionFollowCursor;

  /// No description provided for @sessionFollowFocus.
  ///
  /// In en, this message translates to:
  /// **'Follow Remote Window Focus'**
  String get sessionFollowFocus;

  /// No description provided for @sessionFollowOneMonitor.
  ///
  /// In en, this message translates to:
  /// **'Works when one monitor is shown.'**
  String get sessionFollowOneMonitor;

  /// No description provided for @sessionFollowCursorCant.
  ///
  /// In en, this message translates to:
  /// **'This computer doesn\'t say where its pointer is.'**
  String get sessionFollowCursorCant;

  /// No description provided for @sessionFollowFocusCant.
  ///
  /// In en, this message translates to:
  /// **'This computer doesn\'t say which window is in use.'**
  String get sessionFollowFocusCant;

  /// No description provided for @sessionFollowUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} to follow its monitors.'**
  String sessionFollowUpdate(String host);

  /// No description provided for @sessionActualSize.
  ///
  /// In en, this message translates to:
  /// **'Actual Size'**
  String get sessionActualSize;

  /// No description provided for @sessionFitToWindow.
  ///
  /// In en, this message translates to:
  /// **'Fit to Window'**
  String get sessionFitToWindow;

  /// No description provided for @keyBarShowKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Show Keyboard'**
  String get keyBarShowKeyboard;

  /// No description provided for @keyBarHideKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Hide Keyboard'**
  String get keyBarHideKeyboard;

  /// No description provided for @sessionShowKeys.
  ///
  /// In en, this message translates to:
  /// **'Show Special Keys'**
  String get sessionShowKeys;

  /// No description provided for @sessionHideKeys.
  ///
  /// In en, this message translates to:
  /// **'Hide Special Keys'**
  String get sessionHideKeys;

  /// No description provided for @sessionCtrlAltDel.
  ///
  /// In en, this message translates to:
  /// **'Send Ctrl+Alt+Del'**
  String get sessionCtrlAltDel;

  /// No description provided for @sessionPhoneBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get sessionPhoneBack;

  /// No description provided for @sessionPhoneHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get sessionPhoneHome;

  /// No description provided for @sessionPhoneRecents.
  ///
  /// In en, this message translates to:
  /// **'Recent Apps'**
  String get sessionPhoneRecents;

  /// No description provided for @sessionPhoneNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get sessionPhoneNotifications;

  /// No description provided for @sessionPhoneQuickSettings.
  ///
  /// In en, this message translates to:
  /// **'Quick Settings'**
  String get sessionPhoneQuickSettings;

  /// No description provided for @sessionControlLimited.
  ///
  /// In en, this message translates to:
  /// **'You can look at this computer, not control it.'**
  String get sessionControlLimited;

  /// No description provided for @sessionPhoneLimited.
  ///
  /// In en, this message translates to:
  /// **'You can see this phone, not control it. Click or tap to point at something on it.'**
  String get sessionPhoneLimited;

  /// No description provided for @sessionPhoneLimitedNoPoint.
  ///
  /// In en, this message translates to:
  /// **'You can see this phone, not control it.'**
  String get sessionPhoneLimitedNoPoint;

  /// No description provided for @sessionScreenLimited.
  ///
  /// In en, this message translates to:
  /// **'You can see their screen, not control it. Click or tap to point at something on it.'**
  String get sessionScreenLimited;

  /// No description provided for @sessionHandoff.
  ///
  /// In en, this message translates to:
  /// **'They started Periscope Help, so you can control their computer.'**
  String get sessionHandoff;

  /// No description provided for @sessionTypeClipboard.
  ///
  /// In en, this message translates to:
  /// **'Type Clipboard Text'**
  String get sessionTypeClipboard;

  /// No description provided for @sessionSaveScreenshot.
  ///
  /// In en, this message translates to:
  /// **'Save Screenshot'**
  String get sessionSaveScreenshot;

  /// No description provided for @sessionShowToolbar.
  ///
  /// In en, this message translates to:
  /// **'Show Toolbar'**
  String get sessionShowToolbar;

  /// No description provided for @sessionInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Session Info'**
  String get sessionInfoTitle;

  /// No description provided for @sessionInfoProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get sessionInfoProtocol;

  /// No description provided for @sessionInfoAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get sessionInfoAddress;

  /// No description provided for @sessionInfoThrough.
  ///
  /// In en, this message translates to:
  /// **'Through'**
  String get sessionInfoThrough;

  /// No description provided for @sessionInfoConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get sessionInfoConnection;

  /// No description provided for @sessionInfoRoundTrip.
  ///
  /// In en, this message translates to:
  /// **'Round Trip'**
  String get sessionInfoRoundTrip;

  /// No description provided for @sessionPathLan.
  ///
  /// In en, this message translates to:
  /// **'Direct (local network)'**
  String get sessionPathLan;

  /// No description provided for @sessionPathInternet.
  ///
  /// In en, this message translates to:
  /// **'Direct (internet)'**
  String get sessionPathInternet;

  /// No description provided for @sessionPathRelay.
  ///
  /// In en, this message translates to:
  /// **'Through the server\'s relay'**
  String get sessionPathRelay;

  /// No description provided for @sessionPathRelayWeb.
  ///
  /// In en, this message translates to:
  /// **'Through the server\'s relay, over HTTPS'**
  String get sessionPathRelayWeb;

  /// No description provided for @sessionConnectionGood.
  ///
  /// In en, this message translates to:
  /// **'Connection: Good'**
  String get sessionConnectionGood;

  /// No description provided for @sessionConnectionFair.
  ///
  /// In en, this message translates to:
  /// **'Connection: Fair'**
  String get sessionConnectionFair;

  /// No description provided for @sessionConnectionPoor.
  ///
  /// In en, this message translates to:
  /// **'Connection: Poor'**
  String get sessionConnectionPoor;

  /// No description provided for @sessionSlowNetwork.
  ///
  /// In en, this message translates to:
  /// **'Slow network: {fps} fps'**
  String sessionSlowNetwork(int fps);

  /// No description provided for @sessionSlowNetworkSmaller.
  ///
  /// In en, this message translates to:
  /// **'Slow network: {fps} fps, lower resolution'**
  String sessionSlowNetworkSmaller(int fps);

  /// No description provided for @sessionFullQuality.
  ///
  /// In en, this message translates to:
  /// **'Full quality again'**
  String get sessionFullQuality;

  /// No description provided for @sessionInfoResolution.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get sessionInfoResolution;

  /// No description provided for @sessionInfoZoom.
  ///
  /// In en, this message translates to:
  /// **'Zoom'**
  String get sessionInfoZoom;

  /// No description provided for @sessionInfoSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get sessionInfoSecurity;

  /// No description provided for @sessionInfoRdpTls.
  ///
  /// In en, this message translates to:
  /// **'TLS, certificate checked against the one you trusted'**
  String get sessionInfoRdpTls;

  /// No description provided for @sessionInfoVncPlain.
  ///
  /// In en, this message translates to:
  /// **'Not encrypted. VNC sends the picture and your keystrokes in the clear; on an untrusted network, connect through an SSH host.'**
  String get sessionInfoVncPlain;

  /// No description provided for @sessionInfoAgentSecurity.
  ///
  /// In en, this message translates to:
  /// **'Encrypted from end to end. This computer\'s identity is checked against the one you first connected to.'**
  String get sessionInfoAgentSecurity;

  /// No description provided for @sessionInfoSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get sessionInfoSystem;

  /// No description provided for @sessionInfoGraphics.
  ///
  /// In en, this message translates to:
  /// **'Graphics'**
  String get sessionInfoGraphics;

  /// No description provided for @sessionInfoVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get sessionInfoVideo;

  /// No description provided for @sessionInfoVncTunnelled.
  ///
  /// In en, this message translates to:
  /// **'Encrypted by the SSH tunnel'**
  String get sessionInfoVncTunnelled;

  /// No description provided for @sessionTunnelHostGone.
  ///
  /// In en, this message translates to:
  /// **'The SSH host this connects through has been deleted.'**
  String get sessionTunnelHostGone;

  /// No description provided for @sessionNoClipboardText.
  ///
  /// In en, this message translates to:
  /// **'The clipboard has no text to type.'**
  String get sessionNoClipboardText;

  /// No description provided for @sessionEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'Disconnected from {host}'**
  String sessionEndedTitle(String host);

  /// No description provided for @sessionReconnectingIn.
  ///
  /// In en, this message translates to:
  /// **'Connection lost. Reconnecting in {seconds} s ({attempt} of {max})'**
  String sessionReconnectingIn(int seconds, int attempt, int max);

  /// No description provided for @sessionReconnectingNow.
  ///
  /// In en, this message translates to:
  /// **'Connection lost. Reconnecting ({attempt} of {max})'**
  String sessionReconnectingNow(int attempt, int max);

  /// No description provided for @sessionScreenshotSaved.
  ///
  /// In en, this message translates to:
  /// **'Screenshot saved to {where}'**
  String sessionScreenshotSaved(String where);

  /// No description provided for @sessionScreenshotFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the screenshot: {error}'**
  String sessionScreenshotFailed(String error);

  /// No description provided for @sessionMonitor.
  ///
  /// In en, this message translates to:
  /// **'Monitor {number}, {size}'**
  String sessionMonitor(int number, String size);

  /// No description provided for @sessionTunnelOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening a tunnel through {host}'**
  String sessionTunnelOpening(String host);

  /// No description provided for @sessionTunnelFailedHost.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the tunnel through {host}.'**
  String sessionTunnelFailedHost(String host);

  /// No description provided for @sessionTunnelFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the tunnel: {error}'**
  String sessionTunnelFailed(String error);

  /// No description provided for @certFirstBody.
  ///
  /// In en, this message translates to:
  /// **'This is the first connection to {endpoint}. Remote desktop servers usually sign their own certificates, so check this fingerprint against the one on the host before trusting it. Nothing has been sent to the server yet.'**
  String certFirstBody(String endpoint);

  /// No description provided for @certChangedBody.
  ///
  /// In en, this message translates to:
  /// **'The certificate for {endpoint} isn\'t the one trusted before. Servers sometimes renew their certificates, and someone intercepting the connection would also present a different one. Only trust it if you know why it changed.'**
  String certChangedBody(String endpoint);

  /// A function key cap, F1 to F12.
  ///
  /// In en, this message translates to:
  /// **'F{number}'**
  String keyCapFunction(int number);

  /// No description provided for @certPreviousFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Previously'**
  String get certPreviousFingerprint;

  /// No description provided for @certFingerprint.
  ///
  /// In en, this message translates to:
  /// **'SHA-256 Fingerprint'**
  String get certFingerprint;

  /// No description provided for @certNewFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get certNewFingerprint;

  /// No description provided for @certSubject.
  ///
  /// In en, this message translates to:
  /// **'Subject'**
  String get certSubject;

  /// No description provided for @certIssuer.
  ///
  /// In en, this message translates to:
  /// **'Issuer'**
  String get certIssuer;

  /// No description provided for @certExpires.
  ///
  /// In en, this message translates to:
  /// **'Expires'**
  String get certExpires;

  /// No description provided for @certVerifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Trust This Host?'**
  String get certVerifyTitle;

  /// No description provided for @certChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'Certificate Changed'**
  String get certChangedTitle;

  /// No description provided for @certTrustAndConnect.
  ///
  /// In en, this message translates to:
  /// **'Trust and Connect'**
  String get certTrustAndConnect;

  /// No description provided for @certTrustNew.
  ///
  /// In en, this message translates to:
  /// **'Trust New Certificate'**
  String get certTrustNew;

  /// No description provided for @keyCapEsc.
  ///
  /// In en, this message translates to:
  /// **'Esc'**
  String get keyCapEsc;

  /// No description provided for @keyCapTab.
  ///
  /// In en, this message translates to:
  /// **'Tab'**
  String get keyCapTab;

  /// No description provided for @keyCapCtrl.
  ///
  /// In en, this message translates to:
  /// **'Ctrl'**
  String get keyCapCtrl;

  /// No description provided for @keyCapAlt.
  ///
  /// In en, this message translates to:
  /// **'Alt'**
  String get keyCapAlt;

  /// No description provided for @keyCapShift.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get keyCapShift;

  /// No description provided for @keyLeft.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get keyLeft;

  /// No description provided for @keyUp.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get keyUp;

  /// No description provided for @keyDown.
  ///
  /// In en, this message translates to:
  /// **'Down'**
  String get keyDown;

  /// No description provided for @keyRight.
  ///
  /// In en, this message translates to:
  /// **'Right'**
  String get keyRight;

  /// No description provided for @keyCapHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get keyCapHome;

  /// No description provided for @keyCapEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get keyCapEnd;

  /// No description provided for @keyCapPageUp.
  ///
  /// In en, this message translates to:
  /// **'PgUp'**
  String get keyCapPageUp;

  /// No description provided for @keyCapPageDown.
  ///
  /// In en, this message translates to:
  /// **'PgDn'**
  String get keyCapPageDown;

  /// No description provided for @keyCapInsert.
  ///
  /// In en, this message translates to:
  /// **'Ins'**
  String get keyCapInsert;

  /// No description provided for @keyCapDelete.
  ///
  /// In en, this message translates to:
  /// **'Del'**
  String get keyCapDelete;

  /// No description provided for @keyCapPrintScreen.
  ///
  /// In en, this message translates to:
  /// **'PrtSc'**
  String get keyCapPrintScreen;

  /// No description provided for @keyCapCtrlAltDel.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+Alt+Del'**
  String get keyCapCtrlAltDel;

  /// No description provided for @editorAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Host'**
  String get editorAddTitle;

  /// No description provided for @editorEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Host'**
  String get editorEditTitle;

  /// No description provided for @editorSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get editorSave;

  /// No description provided for @editorAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get editorAdd;

  /// No description provided for @editorDeleteHost.
  ///
  /// In en, this message translates to:
  /// **'Delete Host'**
  String get editorDeleteHost;

  /// No description provided for @editorAgentTipTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Periscope Agent to This Computer'**
  String get editorAgentTipTitle;

  /// No description provided for @editorAgentTipBody.
  ///
  /// In en, this message translates to:
  /// **'A sharper, faster picture than RDP or VNC, with files, sound and chat, and it reaches this computer through your server from anywhere.'**
  String get editorAgentTipBody;

  /// No description provided for @editorAgentTipAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Agent'**
  String get editorAgentTipAdd;

  /// No description provided for @editorSectionProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get editorSectionProtocol;

  /// No description provided for @editorProtocolSshBody.
  ///
  /// In en, this message translates to:
  /// **'Terminal, files and tunnels'**
  String get editorProtocolSshBody;

  /// No description provided for @editorProtocolSftpBody.
  ///
  /// In en, this message translates to:
  /// **'Files only, over SSH'**
  String get editorProtocolSftpBody;

  /// No description provided for @editorProtocolRdpBody.
  ///
  /// In en, this message translates to:
  /// **'Windows and Linux'**
  String get editorProtocolRdpBody;

  /// No description provided for @editorProtocolVncBody.
  ///
  /// In en, this message translates to:
  /// **'Any shared screen'**
  String get editorProtocolVncBody;

  /// No description provided for @editorProtocolAgentBody.
  ///
  /// In en, this message translates to:
  /// **'Preview: Periscope\'s own agent, fast enough for video and games. Same network only: from elsewhere, use Computers on a server.'**
  String get editorProtocolAgentBody;

  /// No description provided for @editorSectionConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get editorSectionConnection;

  /// No description provided for @editorName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get editorName;

  /// No description provided for @editorNameHint.
  ///
  /// In en, this message translates to:
  /// **'Living Room PC'**
  String get editorNameHint;

  /// No description provided for @editorRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get editorRequired;

  /// No description provided for @editorAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get editorAddress;

  /// No description provided for @editorPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get editorPort;

  /// No description provided for @editorPortInvalid.
  ///
  /// In en, this message translates to:
  /// **'1 to 65535'**
  String get editorPortInvalid;

  /// No description provided for @editorUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get editorUsername;

  /// No description provided for @editorPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get editorPassword;

  /// No description provided for @editorPasswordUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Unchanged'**
  String get editorPasswordUnchanged;

  /// No description provided for @editorPasswordHelper.
  ///
  /// In en, this message translates to:
  /// **'Stored in the system keychain, never in the hosts file.'**
  String get editorPasswordHelper;

  /// No description provided for @editorKey.
  ///
  /// In en, this message translates to:
  /// **'SSH Key'**
  String get editorKey;

  /// No description provided for @editorKeyNone.
  ///
  /// In en, this message translates to:
  /// **'None, Password Only'**
  String get editorKeyNone;

  /// No description provided for @editorKeyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No keys yet. A key signs in without a password.'**
  String get editorKeyEmpty;

  /// No description provided for @editorKeyHelp.
  ///
  /// In en, this message translates to:
  /// **'The key is tried first, then the password.'**
  String get editorKeyHelp;

  /// No description provided for @editorManageKeys.
  ///
  /// In en, this message translates to:
  /// **'Manage Keys'**
  String get editorManageKeys;

  /// No description provided for @editorAuth.
  ///
  /// In en, this message translates to:
  /// **'Authentication'**
  String get editorAuth;

  /// No description provided for @editorAuthHelp.
  ///
  /// In en, this message translates to:
  /// **'Leave on Automatic unless the server refuses. KDE hosts need TLS only; most Windows hosts need NLA.'**
  String get editorAuthHelp;

  /// No description provided for @editorAuthTls.
  ///
  /// In en, this message translates to:
  /// **'TLS Only'**
  String get editorAuthTls;

  /// No description provided for @editorAuthNla.
  ///
  /// In en, this message translates to:
  /// **'NLA'**
  String get editorAuthNla;

  /// No description provided for @editorSectionDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get editorSectionDisplay;

  /// No description provided for @editorResolution.
  ///
  /// In en, this message translates to:
  /// **'Resolution'**
  String get editorResolution;

  /// No description provided for @editorResolutionMatch.
  ///
  /// In en, this message translates to:
  /// **'Match This Device'**
  String get editorResolutionMatch;

  /// No description provided for @editorResolutionMatchBody.
  ///
  /// In en, this message translates to:
  /// **'Sized to this window, and resized with it where the server allows. KDE hosts always use their own screen size.'**
  String get editorResolutionMatchBody;

  /// No description provided for @editorResolutionFixedBody.
  ///
  /// In en, this message translates to:
  /// **'Always this size; the window scales it to fit.'**
  String get editorResolutionFixedBody;

  /// No description provided for @editorSectionNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get editorSectionNetwork;

  /// No description provided for @editorThrough.
  ///
  /// In en, this message translates to:
  /// **'Connect Through'**
  String get editorThrough;

  /// No description provided for @editorDirect.
  ///
  /// In en, this message translates to:
  /// **'Direct'**
  String get editorDirect;

  /// No description provided for @editorDirectHelp.
  ///
  /// In en, this message translates to:
  /// **'Periscope connects to this address itself.'**
  String get editorDirectHelp;

  /// No description provided for @editorThroughItem.
  ///
  /// In en, this message translates to:
  /// **'{name} (SSH)'**
  String editorThroughItem(String name);

  /// No description provided for @editorThroughEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add an SSH host to tunnel through, for servers that only listen on localhost or sit behind a bastion.'**
  String get editorThroughEmpty;

  /// No description provided for @editorThroughHelp.
  ///
  /// In en, this message translates to:
  /// **'The address is resolved from the SSH host, so localhost means the SSH host itself.'**
  String get editorThroughHelp;

  /// No description provided for @editorMac.
  ///
  /// In en, this message translates to:
  /// **'MAC Address'**
  String get editorMac;

  /// No description provided for @editorMacHelp.
  ///
  /// In en, this message translates to:
  /// **'Enables Wake-on-LAN. Any separator works.'**
  String get editorMacHelp;

  /// No description provided for @editorMacInvalid.
  ///
  /// In en, this message translates to:
  /// **'Needs 12 hex digits'**
  String get editorMacInvalid;

  /// No description provided for @editorSectionTags.
  ///
  /// In en, this message translates to:
  /// **'Group and Tags'**
  String get editorSectionTags;

  /// No description provided for @editorTags.
  ///
  /// In en, this message translates to:
  /// **'Add a Tag'**
  String get editorTags;

  /// No description provided for @editorTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Type a tag and press Enter'**
  String get editorTagsHint;

  /// No description provided for @hostTagsTooMany.
  ///
  /// In en, this message translates to:
  /// **'A host can have up to {count} tags.'**
  String hostTagsTooMany(int count);

  /// No description provided for @editorRemoveTag.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String editorRemoveTag(String name);

  /// No description provided for @editorSectionOverrides.
  ///
  /// In en, this message translates to:
  /// **'This Host Only'**
  String get editorSectionOverrides;

  /// No description provided for @editorOverridesBody.
  ///
  /// In en, this message translates to:
  /// **'Everything else follows Settings.'**
  String get editorOverridesBody;

  /// No description provided for @editorAppDefault.
  ///
  /// In en, this message translates to:
  /// **'App Default ({value})'**
  String editorAppDefault(String value);

  /// No description provided for @editorOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get editorOn;

  /// No description provided for @editorOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get editorOff;

  /// No description provided for @keysImportedKey.
  ///
  /// In en, this message translates to:
  /// **'Imported Key'**
  String get keysImportedKey;

  /// No description provided for @keysTitle.
  ///
  /// In en, this message translates to:
  /// **'SSH Keys'**
  String get keysTitle;

  /// No description provided for @keysGenerateKey.
  ///
  /// In en, this message translates to:
  /// **'Generate Key'**
  String get keysGenerateKey;

  /// No description provided for @keysGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get keysGenerate;

  /// No description provided for @keysCreated.
  ///
  /// In en, this message translates to:
  /// **'Created {name}'**
  String keysCreated(String name);

  /// No description provided for @keysImported.
  ///
  /// In en, this message translates to:
  /// **'Imported {name}'**
  String keysImported(String name);

  /// No description provided for @keysUnlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Unlock Key'**
  String get keysUnlockTitle;

  /// No description provided for @keysUnlockBody.
  ///
  /// In en, this message translates to:
  /// **'This key is protected by a passphrase. It is needed once, to import the key; after that the system keychain protects it.'**
  String get keysUnlockBody;

  /// No description provided for @keysUnlockWrong.
  ///
  /// In en, this message translates to:
  /// **'That passphrase didn\'t unlock the key. Try again.'**
  String get keysUnlockWrong;

  /// No description provided for @keysPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get keysPassphrase;

  /// No description provided for @keysUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get keysUnlock;

  /// No description provided for @keysName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get keysName;

  /// No description provided for @keysImportKey.
  ///
  /// In en, this message translates to:
  /// **'Import Key'**
  String get keysImportKey;

  /// No description provided for @keysEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No keys yet'**
  String get keysEmptyTitle;

  /// No description provided for @keysEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'A key signs you in without a password, and can\'t be guessed or phished. Generate one here, install it on a host, then pick it in that host\'s settings.'**
  String get keysEmptyBody;

  /// No description provided for @keysActions.
  ///
  /// In en, this message translates to:
  /// **'Key Actions'**
  String get keysActions;

  /// No description provided for @keysCopyPublic.
  ///
  /// In en, this message translates to:
  /// **'Copy Public Key'**
  String get keysCopyPublic;

  /// No description provided for @keysInstall.
  ///
  /// In en, this message translates to:
  /// **'Install on Host'**
  String get keysInstall;

  /// No description provided for @keysCopied.
  ///
  /// In en, this message translates to:
  /// **'Public key copied. Add it to ~/.ssh/authorized_keys on the host.'**
  String get keysCopied;

  /// No description provided for @keysRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename Key'**
  String get keysRenameTitle;

  /// No description provided for @keysRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get keysRename;

  /// No description provided for @keysDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Key?'**
  String get keysDeleteTitle;

  /// No description provided for @keysDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The private key is removed from this device. Hosts that have the public key keep it until you remove it there.'**
  String get keysDeleteBody;

  /// No description provided for @keysInstallNoHosts.
  ///
  /// In en, this message translates to:
  /// **'Add an SSH host first.'**
  String get keysInstallNoHosts;

  /// No description provided for @keysInstallNoUser.
  ///
  /// In en, this message translates to:
  /// **'Set a username on that host first.'**
  String get keysInstallNoUser;

  /// No description provided for @keysInstallPassword.
  ///
  /// In en, this message translates to:
  /// **'Needed once, to add the key to {name}.'**
  String keysInstallPassword(String name);

  /// No description provided for @keysInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t install the key: {problem}'**
  String keysInstallFailed(String problem);

  /// No description provided for @keysInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed on {name}, which now signs in with this key.'**
  String keysInstalled(String name);

  /// No description provided for @keysPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get keysPrivateKey;

  /// No description provided for @keysChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose File'**
  String get keysChooseFile;

  /// No description provided for @keysImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get keysImport;

  /// No description provided for @filesNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get filesNotConnected;

  /// No description provided for @filesNoSftp.
  ///
  /// In en, this message translates to:
  /// **'This host doesn\'t offer file access: {error}'**
  String filesNoSftp(String error);

  /// No description provided for @filesOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open {path}: {error}'**
  String filesOpenFailed(String path, String error);

  /// No description provided for @filesSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String filesSaved(String path);

  /// No description provided for @filesDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed: {error}'**
  String filesDownloadFailed(String error);

  /// No description provided for @filesMkdirFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t create the folder: {error}'**
  String filesMkdirFailed(String error);

  /// No description provided for @filesRenameFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t rename: {error}'**
  String filesRenameFailed(String error);

  /// No description provided for @filesDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete: {error}'**
  String filesDeleteFailed(String error);

  /// No description provided for @filesName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get filesName;

  /// No description provided for @filesSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get filesSize;

  /// No description provided for @filesModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get filesModified;

  /// No description provided for @filesNewFolder.
  ///
  /// In en, this message translates to:
  /// **'New Folder'**
  String get filesNewFolder;

  /// No description provided for @filesCreate.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get filesCreate;

  /// No description provided for @filesRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get filesRename;

  /// No description provided for @filesDeleteFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Folder?'**
  String get filesDeleteFolderTitle;

  /// No description provided for @filesDeleteFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete File?'**
  String get filesDeleteFileTitle;

  /// No description provided for @filesDeleteFolderBody.
  ///
  /// In en, this message translates to:
  /// **'{name} and everything in it will be deleted from {host}. This can\'t be undone.'**
  String filesDeleteFolderBody(String name, String host);

  /// No description provided for @filesDeleteFileBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will be deleted from {host}. This can\'t be undone.'**
  String filesDeleteFileBody(String name, String host);

  /// No description provided for @filesTitle.
  ///
  /// In en, this message translates to:
  /// **'Files on {host}'**
  String filesTitle(String host);

  /// No description provided for @filesUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload Files'**
  String get filesUpload;

  /// No description provided for @filesRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get filesRefresh;

  /// No description provided for @filesUp.
  ///
  /// In en, this message translates to:
  /// **'Up One Level'**
  String get filesUp;

  /// No description provided for @filesEmptyFolder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty.'**
  String get filesEmptyFolder;

  /// No description provided for @filesActions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get filesActions;

  /// No description provided for @filesDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get filesDownload;

  /// No description provided for @filesTransfers.
  ///
  /// In en, this message translates to:
  /// **'Transfers'**
  String get filesTransfers;

  /// No description provided for @filesHomeOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get filesHomeOpen;

  /// No description provided for @filesHomeMachines.
  ///
  /// In en, this message translates to:
  /// **'Saved Hosts'**
  String get filesHomeMachines;

  /// No description provided for @filesHomeOverSsh.
  ///
  /// In en, this message translates to:
  /// **'Over SSH to {address}'**
  String filesHomeOverSsh(String address);

  /// No description provided for @filesHomeFooter.
  ///
  /// In en, this message translates to:
  /// **'Files are browsed over SSH (SFTP). A desktop host uses the same machine\'s saved SSH host if there is one, otherwise port 22 with the host\'s own sign-in.'**
  String get filesHomeFooter;

  /// No description provided for @filesCopyHere.
  ///
  /// In en, this message translates to:
  /// **'Copy to {place}'**
  String filesCopyHere(String place);

  /// No description provided for @filesOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get filesOpen;

  /// No description provided for @filesSaveToDownloads.
  ///
  /// In en, this message translates to:
  /// **'Save to Downloads'**
  String get filesSaveToDownloads;

  /// No description provided for @filesThisPhone.
  ///
  /// In en, this message translates to:
  /// **'This Phone'**
  String get filesThisPhone;

  /// No description provided for @filesThisComputer.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get filesThisComputer;

  /// No description provided for @filesThisDevice.
  ///
  /// In en, this message translates to:
  /// **'this device'**
  String get filesThisDevice;

  /// No description provided for @filesUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed: {error}'**
  String filesUploadFailed(String error);

  /// No description provided for @filesChooseFolderFor.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder for {name}'**
  String filesChooseFolderFor(String name);

  /// No description provided for @filesChooseFolderForMany.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder for {count} files'**
  String filesChooseFolderForMany(int count);

  /// No description provided for @filesSendHere.
  ///
  /// In en, this message translates to:
  /// **'Send Here'**
  String get filesSendHere;

  /// No description provided for @filesSendHereByDefault.
  ///
  /// In en, this message translates to:
  /// **'Send Files Here by Default'**
  String get filesSendHereByDefault;

  /// No description provided for @filesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get filesFailed;

  /// No description provided for @filesCanceled.
  ///
  /// In en, this message translates to:
  /// **'Canceled'**
  String get filesCanceled;

  /// No description provided for @filesCancelTransfer.
  ///
  /// In en, this message translates to:
  /// **'Cancel {name}'**
  String filesCancelTransfer(String name);

  /// No description provided for @filesStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get filesStopped;

  /// No description provided for @filesStoppedThere.
  ///
  /// In en, this message translates to:
  /// **'They stopped this transfer.'**
  String get filesStoppedThere;

  /// No description provided for @tunnelsListeningServer.
  ///
  /// In en, this message translates to:
  /// **'Listening on the server'**
  String get tunnelsListeningServer;

  /// No description provided for @tunnelsListeningLocal.
  ///
  /// In en, this message translates to:
  /// **'Listening on 127.0.0.1:{port}'**
  String tunnelsListeningLocal(String port);

  /// No description provided for @tunnelsTitle.
  ///
  /// In en, this message translates to:
  /// **'Port Forwards on {host}'**
  String tunnelsTitle(String host);

  /// No description provided for @tunnelsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Forward'**
  String get tunnelsAdd;

  /// No description provided for @tunnelsIntro.
  ///
  /// In en, this message translates to:
  /// **'Forwards run while Periscope is open, and listen on this device only, never the network around it.'**
  String get tunnelsIntro;

  /// No description provided for @tunnelsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No forwards yet'**
  String get tunnelsEmptyTitle;

  /// No description provided for @tunnelsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Reach a service on the far side of this host as if it were running here: a web admin page, a database, a VNC server that only listens on localhost.'**
  String get tunnelsEmptyBody;

  /// No description provided for @tunnelsStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get tunnelsStopped;

  /// No description provided for @tunnelsCopyAddress.
  ///
  /// In en, this message translates to:
  /// **'Copy Address'**
  String get tunnelsCopyAddress;

  /// No description provided for @tunnelsActions.
  ///
  /// In en, this message translates to:
  /// **'Forward Actions'**
  String get tunnelsActions;

  /// No description provided for @tunnelsLocalBody.
  ///
  /// In en, this message translates to:
  /// **'A port on this device reaches the target as seen from the server. The usual way to reach something behind it.'**
  String get tunnelsLocalBody;

  /// No description provided for @tunnelsRemoteBody.
  ///
  /// In en, this message translates to:
  /// **'A port on the server reaches the target as seen from this device. Useful for showing the server something running here.'**
  String get tunnelsRemoteBody;

  /// No description provided for @tunnelsDynamicBody.
  ///
  /// In en, this message translates to:
  /// **'A SOCKS proxy on this device. Point a browser at it and everything it loads goes out through the server.'**
  String get tunnelsDynamicBody;

  /// No description provided for @tunnelsEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Forward'**
  String get tunnelsEditTitle;

  /// No description provided for @tunnelsPortServer.
  ///
  /// In en, this message translates to:
  /// **'Port on the Server'**
  String get tunnelsPortServer;

  /// No description provided for @tunnelsPortDevice.
  ///
  /// In en, this message translates to:
  /// **'Port on This Device'**
  String get tunnelsPortDevice;

  /// No description provided for @tunnelsTargetHost.
  ///
  /// In en, this message translates to:
  /// **'Target Host'**
  String get tunnelsTargetHost;

  /// No description provided for @tunnelsTargetPort.
  ///
  /// In en, this message translates to:
  /// **'Target Port'**
  String get tunnelsTargetPort;

  /// No description provided for @tunnelsTargetNoScheme.
  ///
  /// In en, this message translates to:
  /// **'Just the name or address, without http:// or a path.'**
  String get tunnelsTargetNoScheme;

  /// No description provided for @tunnelsTargetNoPort.
  ///
  /// In en, this message translates to:
  /// **'The port goes in Target Port. For an IPv6 address, write it in brackets: [fe80::1].'**
  String get tunnelsTargetNoPort;

  /// No description provided for @tunnelsTargetNoSpaces.
  ///
  /// In en, this message translates to:
  /// **'A name or address has no spaces.'**
  String get tunnelsTargetNoSpaces;

  /// No description provided for @tunnelsDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This forward is already on the list.'**
  String get tunnelsDuplicate;

  /// No description provided for @tunnelsLowPort.
  ///
  /// In en, this message translates to:
  /// **'Ports below 1024 need administrator rights on this device; 1024 or above works without them.'**
  String get tunnelsLowPort;

  /// No description provided for @tunnelsKindLocal.
  ///
  /// In en, this message translates to:
  /// **'Local'**
  String get tunnelsKindLocal;

  /// No description provided for @tunnelsKindRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get tunnelsKindRemote;

  /// No description provided for @tunnelsKindSocks.
  ///
  /// In en, this message translates to:
  /// **'SOCKS'**
  String get tunnelsKindSocks;

  /// No description provided for @tunnelsSummaryRemote.
  ///
  /// In en, this message translates to:
  /// **'server:{port} → {target}'**
  String tunnelsSummaryRemote(String port, String target);

  /// No description provided for @tunnelsSummarySocks.
  ///
  /// In en, this message translates to:
  /// **'SOCKS on {port}'**
  String tunnelsSummarySocks(String port);

  /// No description provided for @tunnelsTraffic.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 connection} other{{count} connections}}, {received} in, {sent} out'**
  String tunnelsTraffic(int count, String received, String sent);

  /// No description provided for @tunnelsServerRefused.
  ///
  /// In en, this message translates to:
  /// **'The server refused to listen on port {port}.'**
  String tunnelsServerRefused(String port);

  /// No description provided for @wakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Waking {host}'**
  String wakeTitle(String host);

  /// No description provided for @wakeSending.
  ///
  /// In en, this message translates to:
  /// **'Sending the wake.'**
  String get wakeSending;

  /// Under a wake that's waiting: the computers or router it went out through, as a list (listAnd).
  ///
  /// In en, this message translates to:
  /// **'Sent through {names}.'**
  String wakeSentThrough(String names);

  /// The end of a list: rest is the names before the last, comma separated (Garage Pi, Studio PC), last the final one.
  ///
  /// In en, this message translates to:
  /// **'{rest} and {last}'**
  String listAnd(String rest, String last);

  /// No description provided for @wakeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {protocol} on port {port} to answer. {count, plural, =1{1 wake} other{{count} wakes}} sent, {elapsed} so far.'**
  String wakeWaiting(String protocol, String port, int count, String elapsed);

  /// No description provided for @wakeAwakeTitle.
  ///
  /// In en, this message translates to:
  /// **'{host} Is Awake'**
  String wakeAwakeTitle(String host);

  /// No description provided for @wakeAwakeBody.
  ///
  /// In en, this message translates to:
  /// **'Connecting now.'**
  String get wakeAwakeBody;

  /// No description provided for @wakeTimedOutTitle.
  ///
  /// In en, this message translates to:
  /// **'{host} Did Not Answer'**
  String wakeTimedOutTitle(String host);

  /// No description provided for @wakeTimedOutArp.
  ///
  /// In en, this message translates to:
  /// **'The wake went out, but nothing answered in time. If the host is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.'**
  String get wakeTimedOutArp;

  /// No description provided for @wakeTimedOutFirmware.
  ///
  /// In en, this message translates to:
  /// **'The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the host\'s firmware and network settings.'**
  String get wakeTimedOutFirmware;

  /// No description provided for @wakeFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t Send the Wake'**
  String get wakeFailedTitle;

  /// No description provided for @wakeKeepTrying.
  ///
  /// In en, this message translates to:
  /// **'Keep Trying'**
  String get wakeKeepTrying;

  /// No description provided for @wakeDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get wakeDetails;

  /// No description provided for @wakeHideDetails.
  ///
  /// In en, this message translates to:
  /// **'Hide Details'**
  String get wakeHideDetails;

  /// No description provided for @wakeDetailsCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get wakeDetailsCopy;

  /// No description provided for @wakeDetailsCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get wakeDetailsCopied;

  /// No description provided for @wakeConnectAnyway.
  ///
  /// In en, this message translates to:
  /// **'Connect Anyway'**
  String get wakeConnectAnyway;

  /// No description provided for @wakeWaitingComputer.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {host} to come online. {count, plural, =1{1 wake} other{{count} wakes}} sent, {elapsed} so far.'**
  String wakeWaitingComputer(String host, int count, String elapsed);

  /// No description provided for @wakeReadyBody.
  ///
  /// In en, this message translates to:
  /// **'It\'s ready.'**
  String get wakeReadyBody;

  /// No description provided for @wakeRouterNotHere.
  ///
  /// In en, this message translates to:
  /// **'It\'s woken through {router}, which isn\'t saved on this device. Wake it from the web console, or save {router} here too.'**
  String wakeRouterNotHere(String router);

  /// No description provided for @sshConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get sshConnecting;

  /// No description provided for @sshNoUsername.
  ///
  /// In en, this message translates to:
  /// **'This host has no username to sign in with.'**
  String get sshNoUsername;

  /// No description provided for @sshKeyUnloadable.
  ///
  /// In en, this message translates to:
  /// **'The key for this host couldn\'t be loaded, so only the password will be tried.'**
  String get sshKeyUnloadable;

  /// No description provided for @sshConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get sshConnected;

  /// No description provided for @sshKeyRejected.
  ///
  /// In en, this message translates to:
  /// **'Host Key Rejected'**
  String get sshKeyRejected;

  /// No description provided for @sshKeyNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'The server didn\'t accept the key. Install it on the host from Settings > Security > SSH Keys, or sign in with the password.'**
  String get sshKeyNotAccepted;

  /// No description provided for @sshCanceled.
  ///
  /// In en, this message translates to:
  /// **'Canceled'**
  String get sshCanceled;

  /// No description provided for @sshNoShell.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open a shell'**
  String get sshNoShell;

  /// No description provided for @sshClosed.
  ///
  /// In en, this message translates to:
  /// **'Session Closed'**
  String get sshClosed;

  /// No description provided for @sshUnknownKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Trust This Host?'**
  String get sshUnknownKeyTitle;

  /// No description provided for @sshUnknownKeyBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope hasn\'t connected to {endpoint} before. Check that this matches the host\'s key before trusting it.'**
  String sshUnknownKeyBody(String endpoint);

  /// No description provided for @sshFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Fingerprint'**
  String get sshFingerprint;

  /// No description provided for @sshAccept.
  ///
  /// In en, this message translates to:
  /// **'Trust and Connect'**
  String get sshAccept;

  /// No description provided for @sshChangedKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Host Key Changed'**
  String get sshChangedKeyTitle;

  /// No description provided for @sshChangedKeyBody.
  ///
  /// In en, this message translates to:
  /// **'The key for {endpoint} isn\'t the one previously accepted. This can mean the server was rebuilt, or that the connection is being intercepted. Only continue if you know why it changed.'**
  String sshChangedKeyBody(String endpoint);

  /// No description provided for @sshPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previously'**
  String get sshPrevious;

  /// No description provided for @sshNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get sshNow;

  /// No description provided for @sshAcceptNew.
  ///
  /// In en, this message translates to:
  /// **'Trust New Key'**
  String get sshAcceptNew;

  /// No description provided for @sshPasswordFor.
  ///
  /// In en, this message translates to:
  /// **'Password for {user}'**
  String sshPasswordFor(String user);

  /// No description provided for @sshBrowseFiles.
  ///
  /// In en, this message translates to:
  /// **'Browse Files'**
  String get sshBrowseFiles;

  /// No description provided for @sshSetUsername.
  ///
  /// In en, this message translates to:
  /// **'Set a username on this host first.'**
  String get sshSetUsername;

  /// No description provided for @sshConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t connect: {error}'**
  String sshConnectFailed(String error);

  /// No description provided for @passwordShow.
  ///
  /// In en, this message translates to:
  /// **'Show Password'**
  String get passwordShow;

  /// No description provided for @passwordHide.
  ///
  /// In en, this message translates to:
  /// **'Hide Password'**
  String get passwordHide;

  /// No description provided for @discoveryFromClient.
  ///
  /// In en, this message translates to:
  /// **'From the Tailscale client on this device.'**
  String get discoveryFromClient;

  /// No description provided for @discoveryFromApi.
  ///
  /// In en, this message translates to:
  /// **'From the Tailscale API.'**
  String get discoveryFromApi;

  /// No description provided for @discoveryTailscaleFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach Tailscale: {error}'**
  String discoveryTailscaleFailed(String error);

  /// No description provided for @discoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Find Hosts'**
  String get discoveryTitle;

  /// No description provided for @discoveryThisNetwork.
  ///
  /// In en, this message translates to:
  /// **'This Network'**
  String get discoveryThisNetwork;

  /// No description provided for @discoveryScanning.
  ///
  /// In en, this message translates to:
  /// **'Looking for SSH, RDP and VNC servers nearby'**
  String get discoveryScanning;

  /// No description provided for @discoveryScanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan Again'**
  String get discoveryScanAgain;

  /// Under a machine found on the network that's already saved: the name it's saved under.
  ///
  /// In en, this message translates to:
  /// **'Saved as {name}'**
  String discoverySavedAs(String name);

  /// No description provided for @discoveryNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing answered. Hosts that are asleep, behind a firewall, or on another network won\'t show up here.'**
  String get discoveryNothing;

  /// No description provided for @discoveryAdd.
  ///
  /// In en, this message translates to:
  /// **'Add {protocol}'**
  String discoveryAdd(String protocol);

  /// No description provided for @discoveryFound.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 host found} other{{count} hosts found}}'**
  String discoveryFound(int count);

  /// No description provided for @discoveryConnectProtocol.
  ///
  /// In en, this message translates to:
  /// **'Connect ({protocol})'**
  String discoveryConnectProtocol(String protocol);

  /// No description provided for @discoveryAddPort.
  ///
  /// In en, this message translates to:
  /// **'Add {protocol} :{port}'**
  String discoveryAddPort(String protocol, String port);

  /// No description provided for @discoveryTailnetTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect to Your Tailnet'**
  String get discoveryTailnetTitle;

  /// No description provided for @discoveryTailnetMobile.
  ///
  /// In en, this message translates to:
  /// **'The Tailscale app doesn\'t share its device list, so Periscope asks the Tailscale API instead. Create an access token in the admin console under Settings > Keys, and paste it here. It\'s kept in the system keychain.'**
  String get discoveryTailnetMobile;

  /// No description provided for @discoveryTailnetDesktop.
  ///
  /// In en, this message translates to:
  /// **'The tailscale command isn\'t available here, so Periscope asks the Tailscale API instead. Create an access token in the admin console under Settings > Keys, and paste it here. It\'s kept in the system keychain.'**
  String get discoveryTailnetDesktop;

  /// No description provided for @discoveryToken.
  ///
  /// In en, this message translates to:
  /// **'API Access Token'**
  String get discoveryToken;

  /// No description provided for @discoveryLoad.
  ///
  /// In en, this message translates to:
  /// **'Load Devices'**
  String get discoveryLoad;

  /// No description provided for @discoveryForgetToken.
  ///
  /// In en, this message translates to:
  /// **'Forget Token'**
  String get discoveryForgetToken;

  /// No description provided for @pipelineNoTexture.
  ///
  /// In en, this message translates to:
  /// **'Texture unavailable'**
  String get pipelineNoTexture;

  /// No description provided for @pipelineTitle.
  ///
  /// In en, this message translates to:
  /// **'Frame Pipeline Test'**
  String get pipelineTitle;

  /// No description provided for @pipelineStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get pipelineStop;

  /// No description provided for @pipelineStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get pipelineStart;

  /// No description provided for @pipelineThroughput.
  ///
  /// In en, this message translates to:
  /// **'Throughput'**
  String get pipelineThroughput;

  /// No description provided for @pipelineWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for frames'**
  String get pipelineWaiting;

  /// No description provided for @pipelineProduced.
  ///
  /// In en, this message translates to:
  /// **'Produced'**
  String get pipelineProduced;

  /// No description provided for @pipelineRasterized.
  ///
  /// In en, this message translates to:
  /// **'Rasterized'**
  String get pipelineRasterized;

  /// No description provided for @pipelineFrames.
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get pipelineFrames;

  /// No description provided for @pipelineSurface.
  ///
  /// In en, this message translates to:
  /// **'Surface'**
  String get pipelineSurface;

  /// No description provided for @pipelineNotCopied.
  ///
  /// In en, this message translates to:
  /// **'Copies Avoided'**
  String get pipelineNotCopied;

  /// No description provided for @pipelineBody.
  ///
  /// In en, this message translates to:
  /// **'Rust renders on its own thread and Flutter composites the texture directly. Only the frame counters cross the bridge.'**
  String get pipelineBody;

  /// No description provided for @keyErrorNotPrivate.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a private key. It should start with \"-----BEGIN OPENSSH PRIVATE KEY-----\" or similar.'**
  String get keyErrorNotPrivate;

  /// No description provided for @keyErrorNeedsPassphrase.
  ///
  /// In en, this message translates to:
  /// **'This key is protected by a passphrase.'**
  String get keyErrorNeedsPassphrase;

  /// No description provided for @keyErrorWrongPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t unlock the key. Check the passphrase.'**
  String get keyErrorWrongPassphrase;

  /// No description provided for @keyErrorUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the key: {error}'**
  String keyErrorUnreadable(String error);

  /// No description provided for @keyErrorEmpty.
  ///
  /// In en, this message translates to:
  /// **'The file doesn\'t contain a key.'**
  String get keyErrorEmpty;

  /// No description provided for @tailscaleTokenRejected.
  ///
  /// In en, this message translates to:
  /// **'Tailscale didn\'t accept the token. It may have expired; access tokens last at most 90 days.'**
  String get tailscaleTokenRejected;

  /// No description provided for @tailscaleStatus.
  ///
  /// In en, this message translates to:
  /// **'Tailscale answered with status {code}.'**
  String tailscaleStatus(String code);

  /// No description provided for @sshShellFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open a shell: {error}'**
  String sshShellFailed(String error);

  /// No description provided for @keyInstallUnsafe.
  ///
  /// In en, this message translates to:
  /// **'The public key contains characters that can\'t be installed safely.'**
  String get keyInstallUnsafe;

  /// No description provided for @keyInstallExit.
  ///
  /// In en, this message translates to:
  /// **'The host reported exit status {code}.'**
  String keyInstallExit(String code);

  /// No description provided for @keyInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t run the install command: {error}'**
  String keyInstallFailed(String error);

  /// No description provided for @tunnelsNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected to {host}.'**
  String tunnelsNotConnected(String host);

  /// No description provided for @tunnelsListenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t listen on port {port}: {error}'**
  String tunnelsListenFailed(String port, String error);

  /// No description provided for @sessionStatusVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying certificate'**
  String get sessionStatusVerifying;

  /// No description provided for @sessionStatusAuthenticating.
  ///
  /// In en, this message translates to:
  /// **'Authenticating'**
  String get sessionStatusAuthenticating;

  /// No description provided for @sshAuthFailed.
  ///
  /// In en, this message translates to:
  /// **'The host refused that sign-in.'**
  String get sshAuthFailed;

  /// No description provided for @fullScreenEnter.
  ///
  /// In en, this message translates to:
  /// **'Full Screen (F11)'**
  String get fullScreenEnter;

  /// No description provided for @fullScreenExit.
  ///
  /// In en, this message translates to:
  /// **'Exit Full Screen (F11)'**
  String get fullScreenExit;

  /// No description provided for @sessionNeedsUsername.
  ///
  /// In en, this message translates to:
  /// **'This host has no username. Add one in Edit Host to sign in.'**
  String get sessionNeedsUsername;

  /// No description provided for @sessionSignInRefused.
  ///
  /// In en, this message translates to:
  /// **'The server closed the connection right after sign-in, which usually means the username or password was not accepted. Check them in Edit Host.\n\n({detail})'**
  String sessionSignInRefused(String detail);

  /// No description provided for @updatesTitle.
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get updatesTitle;

  /// No description provided for @updateCurrentVersion.
  ///
  /// In en, this message translates to:
  /// **'Current Version'**
  String get updateCurrentVersion;

  /// No description provided for @updateChannel.
  ///
  /// In en, this message translates to:
  /// **'Update Channel'**
  String get updateChannel;

  /// No description provided for @updateChannelHelp.
  ///
  /// In en, this message translates to:
  /// **'Dev includes the latest pre-release test builds.'**
  String get updateChannelHelp;

  /// No description provided for @updateChannelStable.
  ///
  /// In en, this message translates to:
  /// **'Stable'**
  String get updateChannelStable;

  /// No description provided for @updateChannelDev.
  ///
  /// In en, this message translates to:
  /// **'Dev'**
  String get updateChannelDev;

  /// No description provided for @updateAutoCheck.
  ///
  /// In en, this message translates to:
  /// **'Automatic Update Checks'**
  String get updateAutoCheck;

  /// No description provided for @updateFrequency.
  ///
  /// In en, this message translates to:
  /// **'How Often'**
  String get updateFrequency;

  /// No description provided for @updateFrequencyLaunch.
  ///
  /// In en, this message translates to:
  /// **'Every Launch'**
  String get updateFrequencyLaunch;

  /// No description provided for @updateFrequencyDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get updateFrequencyDaily;

  /// No description provided for @updateFrequencyWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get updateFrequencyWeekly;

  /// No description provided for @updateCheckNow.
  ///
  /// In en, this message translates to:
  /// **'Check for Updates'**
  String get updateCheckNow;

  /// No description provided for @updateChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get updateChecking;

  /// No description provided for @updateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the latest version.'**
  String get updateUpToDate;

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach GitHub. Check your connection and try again.'**
  String get updateCheckFailed;

  /// No description provided for @updateNeedsToken.
  ///
  /// In en, this message translates to:
  /// **'Periscope\'s releases are private. Add a GitHub token below to check for updates.'**
  String get updateNeedsToken;

  /// No description provided for @updateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Version {version} is available'**
  String updateAvailable(String version);

  /// No description provided for @updateReleaseNotes.
  ///
  /// In en, this message translates to:
  /// **'Release Notes'**
  String get updateReleaseNotes;

  /// No description provided for @updateViewOnGitHub.
  ///
  /// In en, this message translates to:
  /// **'View on GitHub'**
  String get updateViewOnGitHub;

  /// No description provided for @updateDownloadInstall.
  ///
  /// In en, this message translates to:
  /// **'Download & Install'**
  String get updateDownloadInstall;

  /// Android: the update is already downloaded, so the button only opens the system installer.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get updateInstallDownloaded;

  /// No description provided for @updateDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading… {percent}%'**
  String updateDownloading(String percent);

  /// No description provided for @updateInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Try again, or use View on GitHub.'**
  String get updateInstallFailed;

  /// No description provided for @updateBannerCta.
  ///
  /// In en, this message translates to:
  /// **'Tap to view what\'s new and install.'**
  String get updateBannerCta;

  /// No description provided for @updateBannerView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get updateBannerView;

  /// No description provided for @updateBannerDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss Update Banner'**
  String get updateBannerDismiss;

  /// No description provided for @updatePrivateReleases.
  ///
  /// In en, this message translates to:
  /// **'Private Releases'**
  String get updatePrivateReleases;

  /// No description provided for @updateToken.
  ///
  /// In en, this message translates to:
  /// **'GitHub Token'**
  String get updateToken;

  /// No description provided for @updateTokenHelp.
  ///
  /// In en, this message translates to:
  /// **'Only needed while Periscope\'s repository is private.'**
  String get updateTokenHelp;

  /// No description provided for @updateTokenSet.
  ///
  /// In en, this message translates to:
  /// **'Set. Stored in the system keychain.'**
  String get updateTokenSet;

  /// No description provided for @updateTokenRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove Token'**
  String get updateTokenRemove;

  /// No description provided for @updateTokenTitle.
  ///
  /// In en, this message translates to:
  /// **'GitHub Token'**
  String get updateTokenTitle;

  /// No description provided for @updateTokenBody.
  ///
  /// In en, this message translates to:
  /// **'A fine-grained token with read access to the repository\'s contents lets Periscope see and download its private releases. It\'s kept in the system keychain.'**
  String get updateTokenBody;

  /// No description provided for @updateErrorRefused.
  ///
  /// In en, this message translates to:
  /// **'The download was refused (HTTP {status}).'**
  String updateErrorRefused(String status);

  /// No description provided for @updateErrorStopped.
  ///
  /// In en, this message translates to:
  /// **'The download stopped: {error}.'**
  String updateErrorStopped(String error);

  /// No description provided for @updateErrorIncomplete.
  ///
  /// In en, this message translates to:
  /// **'The download was incomplete ({received} of {total} bytes). Your current version was kept.'**
  String updateErrorIncomplete(String received, String total);

  /// No description provided for @updateErrorInstaller.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the installer: {error}'**
  String updateErrorInstaller(String error);

  /// No description provided for @wakeNoMac.
  ///
  /// In en, this message translates to:
  /// **'This host has no MAC address to wake it with.'**
  String get wakeNoMac;

  /// No description provided for @wakeSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send the wake packet from this device.'**
  String get wakeSendFailed;

  /// No description provided for @wakeRelayUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in to {host} to wake it.'**
  String wakeRelayUnreachable(String host);

  /// No description provided for @wakeRelayNoTool.
  ///
  /// In en, this message translates to:
  /// **'{host} has no way to send a wake. Install wakeonlan or etherwake there.'**
  String wakeRelayNoTool(String host);

  /// No description provided for @wakeRelayFailed.
  ///
  /// In en, this message translates to:
  /// **'{host} couldn\'t send the wake.'**
  String wakeRelayFailed(String host);

  /// No description provided for @editorWakeThrough.
  ///
  /// In en, this message translates to:
  /// **'Wake Through'**
  String get editorWakeThrough;

  /// No description provided for @editorWakeDirect.
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get editorWakeDirect;

  /// No description provided for @editorWakeThroughHelp.
  ///
  /// In en, this message translates to:
  /// **'From outside the host\'s network, pick an SSH host on that network, such as its router, to send the wake from there. From this device, it reaches other networks only while their router remembers the sleeping machine.'**
  String get editorWakeThroughHelp;

  /// No description provided for @hostSetUpWake.
  ///
  /// In en, this message translates to:
  /// **'Set Up Wake-on-LAN'**
  String get hostSetUpWake;

  /// No description provided for @wakeScreenTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake-on-LAN'**
  String get wakeScreenTitle;

  /// No description provided for @wakeScreenIntro.
  ///
  /// In en, this message translates to:
  /// **'Wake a sleeping machine, then connect to it. A host needs its MAC address to be woken; tapping a sleeping host wakes it first.'**
  String get wakeScreenIntro;

  /// No description provided for @wakeReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to Wake'**
  String get wakeReady;

  /// No description provided for @wakeNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Not Set Up'**
  String get wakeNotSetUp;

  /// No description provided for @wakeAddMac.
  ///
  /// In en, this message translates to:
  /// **'Add MAC'**
  String get wakeAddMac;

  /// No description provided for @wakeVia.
  ///
  /// In en, this message translates to:
  /// **'Through {host}'**
  String wakeVia(String host);

  /// No description provided for @wakeFindTitle.
  ///
  /// In en, this message translates to:
  /// **'Finding a MAC Address'**
  String get wakeFindTitle;

  /// No description provided for @wakeFindWindows.
  ///
  /// In en, this message translates to:
  /// **'Windows: run getmac /v, or open the network adapter\'s properties; it\'s the Physical Address.'**
  String get wakeFindWindows;

  /// No description provided for @wakeFindLinux.
  ///
  /// In en, this message translates to:
  /// **'Linux: run ip link; it follows link/ether. To let Periscope find it by itself, set publish-workstation=yes in /etc/avahi/avahi-daemon.conf and restart avahi-daemon.'**
  String get wakeFindLinux;

  /// No description provided for @wakeFindMac.
  ///
  /// In en, this message translates to:
  /// **'macOS: run ifconfig en0 | grep ether.'**
  String get wakeFindMac;

  /// No description provided for @wakeFindAutoBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope fills it in by itself when it can: Linux machines found on this network, desktop builds from the network\'s address table, and SSH hosts when you connect.'**
  String get wakeFindAutoBody;

  /// No description provided for @wakeFindFirmware.
  ///
  /// In en, this message translates to:
  /// **'The machine also needs Wake-on-LAN turned on in its firmware and network adapter settings, and should sleep rather than shut down.'**
  String get wakeFindFirmware;

  /// No description provided for @wakeLearnedMac.
  ///
  /// In en, this message translates to:
  /// **'Learned the MAC address of {host}, so it can now be woken.'**
  String wakeLearnedMac(String host);

  /// No description provided for @settingsTypeAsKeys.
  ///
  /// In en, this message translates to:
  /// **'Type as Key Presses'**
  String get settingsTypeAsKeys;

  /// No description provided for @settingsTypeAsKeysBody.
  ///
  /// In en, this message translates to:
  /// **'Send on-screen typing to RDP hosts as key presses, which every server understands.'**
  String get settingsTypeAsKeysBody;

  /// No description provided for @settingsInputLog.
  ///
  /// In en, this message translates to:
  /// **'Show Input Log'**
  String get settingsInputLog;

  /// No description provided for @settingsInputLogBody.
  ///
  /// In en, this message translates to:
  /// **'Lists each key the phone sends, over the remote desktop, to work out a keyboard that misbehaves.'**
  String get settingsInputLogBody;

  /// No description provided for @sessionInputLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'Input log: type something.'**
  String get sessionInputLogEmpty;

  /// No description provided for @wakeSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake-on-LAN for {host}'**
  String wakeSetupTitle(String host);

  /// No description provided for @wakeSetupIntro.
  ///
  /// In en, this message translates to:
  /// **'Periscope wakes a sleeping machine through its network card. All it needs is that card\'s MAC address.'**
  String get wakeSetupIntro;

  /// No description provided for @wakeSetupNeedsMac.
  ///
  /// In en, this message translates to:
  /// **'Enter the MAC address to wake this host.'**
  String get wakeSetupNeedsMac;

  /// No description provided for @wakeSetupSaveAndWake.
  ///
  /// In en, this message translates to:
  /// **'Save and Wake Now'**
  String get wakeSetupSaveAndWake;

  /// No description provided for @wakeSetupNoRelays.
  ///
  /// In en, this message translates to:
  /// **'Sent from this device, which only works on the same network. Add Your Router lets Periscope find the address and wake the machine from anywhere.'**
  String get wakeSetupNoRelays;

  /// No description provided for @wakeAddRouter.
  ///
  /// In en, this message translates to:
  /// **'Add Your Router'**
  String get wakeAddRouter;

  /// No description provided for @wakeRouterLabel.
  ///
  /// In en, this message translates to:
  /// **'Router'**
  String get wakeRouterLabel;

  /// No description provided for @wakeRouterNote.
  ///
  /// In en, this message translates to:
  /// **'Wakes machines and finds their addresses. Turn on SSH in the router\'s settings (on ASUS: Administration > System).'**
  String get wakeRouterNote;

  /// No description provided for @lockTitle.
  ///
  /// In en, this message translates to:
  /// **'Periscope Is Locked'**
  String get lockTitle;

  /// No description provided for @lockEnterPin.
  ///
  /// In en, this message translates to:
  /// **'Enter your PIN.'**
  String get lockEnterPin;

  /// No description provided for @lockWrong.
  ///
  /// In en, this message translates to:
  /// **'Wrong PIN. {count, plural, =0{The next wrong one means a wait.} =1{1 try left before a wait.} other{{count} tries left before a wait.}}'**
  String lockWrong(int count);

  /// No description provided for @lockWait.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong PINs. Try again in {time}.'**
  String lockWait(String time);

  /// No description provided for @lockWaitShort.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong PINs. Wait a moment, then try again.'**
  String get lockWaitShort;

  /// No description provided for @lockKeychainUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The system keychain is locked or unavailable, so the PIN can\'t be checked. Unlock or start it, then try again. This doesn\'t count as a wrong PIN.'**
  String get lockKeychainUnavailable;

  /// No description provided for @keychainUnavailableWhy.
  ///
  /// In en, this message translates to:
  /// **'the system keychain is locked or unavailable (on Linux, GNOME Keyring or KWallet has to be running)'**
  String get keychainUnavailableWhy;

  /// No description provided for @keychainUnavailableSettings.
  ///
  /// In en, this message translates to:
  /// **'The system keychain is locked or unavailable, so passwords and keys can\'t be kept. On Linux, GNOME Keyring or KWallet has to be running.'**
  String get keychainUnavailableSettings;

  /// No description provided for @editorSaveWithoutPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Save Without the Password?'**
  String get editorSaveWithoutPasswordTitle;

  /// No description provided for @editorSaveWithoutPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'The password can\'t be kept: {why}. Save {host} without it? You\'ll be asked for it when you connect.'**
  String editorSaveWithoutPasswordBody(String why, String host);

  /// No description provided for @editorSaveWithoutPassword.
  ///
  /// In en, this message translates to:
  /// **'Save Without Password'**
  String get editorSaveWithoutPassword;

  /// No description provided for @savedWithoutPassword.
  ///
  /// In en, this message translates to:
  /// **'Saved {host} without its password: {why}.'**
  String savedWithoutPassword(String host, String why);

  /// No description provided for @keysCouldntSave.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the key: {why}.'**
  String keysCouldntSave(String why);

  /// No description provided for @lockCouldntSetPin.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t set the PIN: {why}. App Lock stays as it was.'**
  String lockCouldntSetPin(String why);

  /// No description provided for @importCouldntRead.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read {file}: {error}'**
  String importCouldntRead(String file, String error);

  /// No description provided for @importSkippedFiles.
  ///
  /// In en, this message translates to:
  /// **'Skipped what couldn\'t be read: {files}.'**
  String importSkippedFiles(String files);

  /// No description provided for @importPasswordsNotKept.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 password or key wasn\'t kept} other{{count} passwords or keys weren\'t kept}}: {why}.'**
  String importPasswordsNotKept(int count, String why);

  /// No description provided for @lockUseBiometrics.
  ///
  /// In en, this message translates to:
  /// **'Use Fingerprint or Face'**
  String get lockUseBiometrics;

  /// No description provided for @lockBiometricHint.
  ///
  /// In en, this message translates to:
  /// **'Use your fingerprint or face to unlock.'**
  String get lockBiometricHint;

  /// No description provided for @lockUsePin.
  ///
  /// In en, this message translates to:
  /// **'Use PIN'**
  String get lockUsePin;

  /// No description provided for @lockBiometricReason.
  ///
  /// In en, this message translates to:
  /// **'Unlock Periscope'**
  String get lockBiometricReason;

  /// No description provided for @lockForgot.
  ///
  /// In en, this message translates to:
  /// **'Forgot Your PIN?'**
  String get lockForgot;

  /// No description provided for @lockForgotTitle.
  ///
  /// In en, this message translates to:
  /// **'Forgot Your PIN?'**
  String get lockForgotTitle;

  /// No description provided for @lockForgotBody.
  ///
  /// In en, this message translates to:
  /// **'A forgotten PIN can\'t be recovered. The only way back in is to erase everything Periscope keeps on this device: hosts, saved passwords, SSH keys and settings. If you made a backup, you can restore it afterward.'**
  String get lockForgotBody;

  /// No description provided for @lockEraseEverything.
  ///
  /// In en, this message translates to:
  /// **'Erase Everything'**
  String get lockEraseEverything;

  /// No description provided for @pinDigitsEntered.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 digit entered} other{{count} digits entered}}'**
  String pinDigitsEntered(int count);

  /// No description provided for @pinBackspace.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get pinBackspace;

  /// No description provided for @pinContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get pinContinue;

  /// No description provided for @pinChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a PIN'**
  String get pinChooseTitle;

  /// No description provided for @pinChooseBody.
  ///
  /// In en, this message translates to:
  /// **'4 to 8 digits. Periscope asks for it when it opens.'**
  String get pinChooseBody;

  /// No description provided for @pinConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter It Again'**
  String get pinConfirmTitle;

  /// No description provided for @pinConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'To make sure it\'s the one you meant.'**
  String get pinConfirmBody;

  /// No description provided for @pinMismatch.
  ///
  /// In en, this message translates to:
  /// **'Those didn\'t match. Choose a PIN again.'**
  String get pinMismatch;

  /// No description provided for @pinVerifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter Your PIN'**
  String get pinVerifyTitle;

  /// No description provided for @pinVerifyBody.
  ///
  /// In en, this message translates to:
  /// **'Needed to change the app lock.'**
  String get pinVerifyBody;

  /// No description provided for @settingsAppLockTitle.
  ///
  /// In en, this message translates to:
  /// **'App Lock'**
  String get settingsAppLockTitle;

  /// No description provided for @settingsAppLock.
  ///
  /// In en, this message translates to:
  /// **'Lock Periscope'**
  String get settingsAppLock;

  /// No description provided for @settingsAppLockBody.
  ///
  /// In en, this message translates to:
  /// **'Ask for a PIN or your fingerprint to open Periscope. Open sessions keep running while it\'s locked.'**
  String get settingsAppLockBody;

  /// No description provided for @settingsAppLockFooter.
  ///
  /// In en, this message translates to:
  /// **'While the lock is on, Android 13 and later show no picture of Periscope in Recent Apps.'**
  String get settingsAppLockFooter;

  /// No description provided for @settingsLockBiometric.
  ///
  /// In en, this message translates to:
  /// **'Unlock with Fingerprint or Face'**
  String get settingsLockBiometric;

  /// No description provided for @settingsLockBiometricBody.
  ///
  /// In en, this message translates to:
  /// **'Instead of typing the PIN each time.'**
  String get settingsLockBiometricBody;

  /// No description provided for @settingsLockAfter.
  ///
  /// In en, this message translates to:
  /// **'Lock After'**
  String get settingsLockAfter;

  /// No description provided for @settingsLockAfterBody.
  ///
  /// In en, this message translates to:
  /// **'How long Periscope can be in the background, or a computer\'s window go untouched, before it asks again.'**
  String get settingsLockAfterBody;

  /// No description provided for @lockAfterImmediately.
  ///
  /// In en, this message translates to:
  /// **'Immediately'**
  String get lockAfterImmediately;

  /// No description provided for @lockAfterOneMinute.
  ///
  /// In en, this message translates to:
  /// **'1 Minute'**
  String get lockAfterOneMinute;

  /// No description provided for @lockAfterFiveMinutes.
  ///
  /// In en, this message translates to:
  /// **'5 Minutes'**
  String get lockAfterFiveMinutes;

  /// No description provided for @lockAfterFifteenMinutes.
  ///
  /// In en, this message translates to:
  /// **'15 Minutes'**
  String get lockAfterFifteenMinutes;

  /// No description provided for @settingsChangePin.
  ///
  /// In en, this message translates to:
  /// **'Change PIN'**
  String get settingsChangePin;

  /// No description provided for @settingsLockNow.
  ///
  /// In en, this message translates to:
  /// **'Lock Now'**
  String get settingsLockNow;

  /// No description provided for @wakeFindAuto.
  ///
  /// In en, this message translates to:
  /// **'Find It Automatically'**
  String get wakeFindAuto;

  /// No description provided for @wakeFinding.
  ///
  /// In en, this message translates to:
  /// **'Looking for it on the network…'**
  String get wakeFinding;

  /// No description provided for @wakeFindFound.
  ///
  /// In en, this message translates to:
  /// **'Found it on the network. Save to keep it.'**
  String get wakeFindFound;

  /// No description provided for @wakeFindNotFound.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find it automatically. Windows PCs answer when they\'re on your network. For Linux, choose an SSH host on its network (its router, say) under Wake Through and try again, or look the address up as shown below.'**
  String get wakeFindNotFound;

  /// No description provided for @wakeFindYourself.
  ///
  /// In en, this message translates to:
  /// **'Find It Yourself'**
  String get wakeFindYourself;

  /// No description provided for @settingsBackup.
  ///
  /// In en, this message translates to:
  /// **'Backup and Import'**
  String get settingsBackup;

  /// No description provided for @settingsBackupSummary.
  ///
  /// In en, this message translates to:
  /// **'Back up, restore, and bring hosts in from other apps'**
  String get settingsBackupSummary;

  /// No description provided for @backupCreate.
  ///
  /// In en, this message translates to:
  /// **'Save a Backup File'**
  String get backupCreate;

  /// No description provided for @backupCreateBody.
  ///
  /// In en, this message translates to:
  /// **'Save your hosts, and optionally their passwords, SSH keys and settings, to one encrypted file.'**
  String get backupCreateBody;

  /// No description provided for @backupRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore a Backup File'**
  String get backupRestore;

  /// No description provided for @backupRestoreBody.
  ///
  /// In en, this message translates to:
  /// **'Bring in hosts from a backup made on this or another device.'**
  String get backupRestoreBody;

  /// No description provided for @backupFooter.
  ///
  /// In en, this message translates to:
  /// **'Backups are encrypted with a password you choose. Nobody can open one without it, including you, so keep it somewhere safe.'**
  String get backupFooter;

  /// No description provided for @backupIncludeSecrets.
  ///
  /// In en, this message translates to:
  /// **'Include Passwords and SSH Keys'**
  String get backupIncludeSecrets;

  /// No description provided for @backupIncludeSecretsBody.
  ///
  /// In en, this message translates to:
  /// **'Off, the backup has your hosts but you sign in to each again.'**
  String get backupIncludeSecretsBody;

  /// No description provided for @backupIncludeSettings.
  ///
  /// In en, this message translates to:
  /// **'Include Settings'**
  String get backupIncludeSettings;

  /// No description provided for @backupPassword.
  ///
  /// In en, this message translates to:
  /// **'Backup Password'**
  String get backupPassword;

  /// No description provided for @backupPasswordHelp.
  ///
  /// In en, this message translates to:
  /// **'At least {count} characters. It can\'t be recovered if forgotten.'**
  String backupPasswordHelp(int count);

  /// No description provided for @backupPasswordConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm Password'**
  String get backupPasswordConfirm;

  /// No description provided for @backupPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'The passwords don\'t match.'**
  String get backupPasswordMismatch;

  /// No description provided for @backupSave.
  ///
  /// In en, this message translates to:
  /// **'Save Backup'**
  String get backupSave;

  /// No description provided for @backupWorking.
  ///
  /// In en, this message translates to:
  /// **'Encrypting the backup…'**
  String get backupWorking;

  /// No description provided for @backupRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring…'**
  String get backupRestoring;

  /// No description provided for @backupSaved.
  ///
  /// In en, this message translates to:
  /// **'Backup saved: {name}'**
  String backupSaved(String name);

  /// No description provided for @backupFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Nothing was changed.'**
  String get backupFailed;

  /// No description provided for @commonSomethingWrong.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get commonSomethingWrong;

  /// No description provided for @backupFileType.
  ///
  /// In en, this message translates to:
  /// **'Periscope Backup'**
  String get backupFileType;

  /// No description provided for @backupNotABackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Not a Periscope Backup'**
  String get backupNotABackupTitle;

  /// No description provided for @backupNotABackupBody.
  ///
  /// In en, this message translates to:
  /// **'This file isn\'t a Periscope backup, or it\'s damaged.'**
  String get backupNotABackupBody;

  /// No description provided for @backupOpenTitle.
  ///
  /// In en, this message translates to:
  /// **'Open Backup'**
  String get backupOpenTitle;

  /// No description provided for @backupOpenBody.
  ///
  /// In en, this message translates to:
  /// **'Enter the password this backup was made with.'**
  String get backupOpenBody;

  /// No description provided for @backupOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get backupOpen;

  /// No description provided for @backupWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'That\'s not this backup\'s password.'**
  String get backupWrongPassword;

  /// No description provided for @backupTooNew.
  ///
  /// In en, this message translates to:
  /// **'This backup is from a newer version of Periscope. Update Periscope, then try again.'**
  String get backupTooNew;

  /// No description provided for @backupMadeOn.
  ///
  /// In en, this message translates to:
  /// **'Made {when}. It has:'**
  String backupMadeOn(String when);

  /// No description provided for @backupHosts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 host} other{{count} hosts}}'**
  String backupHosts(int count);

  /// No description provided for @backupKeys.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 SSH key} other{{count} SSH keys}}'**
  String backupKeys(int count);

  /// No description provided for @backupHasPasswords.
  ///
  /// In en, this message translates to:
  /// **'Saved passwords'**
  String get backupHasPasswords;

  /// No description provided for @backupHasSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get backupHasSettings;

  /// No description provided for @backupMerge.
  ///
  /// In en, this message translates to:
  /// **'Add to What\'s Here'**
  String get backupMerge;

  /// No description provided for @backupMergeBody.
  ///
  /// In en, this message translates to:
  /// **'Hosts already on this device stay. Ones in the backup are added, or updated if they came from it before.'**
  String get backupMergeBody;

  /// No description provided for @backupReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace Everything'**
  String get backupReplace;

  /// No description provided for @backupReplaceBody.
  ///
  /// In en, this message translates to:
  /// **'This device ends up with exactly the backup\'s hosts and keys.'**
  String get backupReplaceBody;

  /// No description provided for @backupRestoreSettings.
  ///
  /// In en, this message translates to:
  /// **'Restore Settings Too'**
  String get backupRestoreSettings;

  /// No description provided for @backupRestoreAction.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get backupRestoreAction;

  /// No description provided for @backupRestored.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Restored 1 host.} other{Restored {count} hosts.}}'**
  String backupRestored(int count);

  /// No description provided for @settingsRemoteLayout.
  ///
  /// In en, this message translates to:
  /// **'Remote Keyboard Layout'**
  String get settingsRemoteLayout;

  /// No description provided for @settingsRemoteLayoutBody.
  ///
  /// In en, this message translates to:
  /// **'The keyboard layout your remote computers use. Hosts can set their own in Edit Host.'**
  String get settingsRemoteLayoutBody;

  /// No description provided for @layoutUs.
  ///
  /// In en, this message translates to:
  /// **'English (US)'**
  String get layoutUs;

  /// No description provided for @layoutUk.
  ///
  /// In en, this message translates to:
  /// **'English (UK)'**
  String get layoutUk;

  /// No description provided for @layoutGerman.
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get layoutGerman;

  /// No description provided for @layoutSwissGerman.
  ///
  /// In en, this message translates to:
  /// **'Swiss German'**
  String get layoutSwissGerman;

  /// No description provided for @layoutFrench.
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get layoutFrench;

  /// No description provided for @layoutSpanish.
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get layoutSpanish;

  /// No description provided for @layoutItalian.
  ///
  /// In en, this message translates to:
  /// **'Italian'**
  String get layoutItalian;

  /// No description provided for @layoutPortuguese.
  ///
  /// In en, this message translates to:
  /// **'Portuguese'**
  String get layoutPortuguese;

  /// No description provided for @layoutSwedish.
  ///
  /// In en, this message translates to:
  /// **'Swedish and Finnish'**
  String get layoutSwedish;

  /// No description provided for @layoutNorwegian.
  ///
  /// In en, this message translates to:
  /// **'Norwegian'**
  String get layoutNorwegian;

  /// No description provided for @layoutDanish.
  ///
  /// In en, this message translates to:
  /// **'Danish'**
  String get layoutDanish;

  /// No description provided for @quickTitle.
  ///
  /// In en, this message translates to:
  /// **'Quick Connect'**
  String get quickTitle;

  /// No description provided for @quickIntro.
  ///
  /// In en, this message translates to:
  /// **'Connect to a machine without adding it first.'**
  String get quickIntro;

  /// No description provided for @quickAddressHint.
  ///
  /// In en, this message translates to:
  /// **'192.168.1.20, desk.local:3390, pi@10.0.0.5'**
  String get quickAddressHint;

  /// No description provided for @quickAddressInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a host name or IP address, with a port if it isn\'t the usual one.'**
  String get quickAddressInvalid;

  /// No description provided for @quickNeedsUser.
  ///
  /// In en, this message translates to:
  /// **'Enter the account to sign in with.'**
  String get quickNeedsUser;

  /// No description provided for @quickSave.
  ///
  /// In en, this message translates to:
  /// **'Save as a Host'**
  String get quickSave;

  /// No description provided for @quickSaveBody.
  ///
  /// In en, this message translates to:
  /// **'Keep it in your hosts for next time.'**
  String get quickSaveBody;

  /// No description provided for @quickConnectTo.
  ///
  /// In en, this message translates to:
  /// **'Connect to {address}'**
  String quickConnectTo(String address);

  /// No description provided for @quickConnectToBody.
  ///
  /// In en, this message translates to:
  /// **'Without adding it as a host'**
  String get quickConnectToBody;

  /// No description provided for @importGroup.
  ///
  /// In en, this message translates to:
  /// **'Import and Export'**
  String get importGroup;

  /// No description provided for @importFiles.
  ///
  /// In en, this message translates to:
  /// **'Import Hosts'**
  String get importFiles;

  /// No description provided for @importFilesBody.
  ///
  /// In en, this message translates to:
  /// **'From .rdp files, Remmina profiles, an aRDP export, an SSH config or a Periscope host list.'**
  String get importFilesBody;

  /// No description provided for @importRemmina.
  ///
  /// In en, this message translates to:
  /// **'Import from Remmina'**
  String get importRemmina;

  /// No description provided for @importRemminaBody.
  ///
  /// In en, this message translates to:
  /// **'Every connection saved in Remmina on this computer.'**
  String get importRemminaBody;

  /// No description provided for @importTitle.
  ///
  /// In en, this message translates to:
  /// **'Import Hosts'**
  String get importTitle;

  /// No description provided for @importFound.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Found 1 host.} other{Found {count} hosts.}}'**
  String importFound(int count);

  /// No description provided for @importPasswordsNote.
  ///
  /// In en, this message translates to:
  /// **'Saved passwords come along and go into this device\'s keychain.'**
  String get importPasswordsNote;

  /// No description provided for @importAlready.
  ///
  /// In en, this message translates to:
  /// **'Already in your hosts'**
  String get importAlready;

  /// No description provided for @importGateway.
  ///
  /// In en, this message translates to:
  /// **'Through the gateway {gateway}'**
  String importGateway(String gateway);

  /// No description provided for @importAction.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Import} =1{Import 1 Host} other{Import {count} Hosts}}'**
  String importAction(int count);

  /// No description provided for @importDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Imported 1 host.} other{Imported {count} hosts.}}'**
  String importDone(int count);

  /// No description provided for @importNothingTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing to Import'**
  String get importNothingTitle;

  /// No description provided for @importNothingBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope can import .rdp files, Remmina profiles (.remmina), aRDP\'s exported settings, SSH configs (~/.ssh/config) and Periscope host lists. These files weren\'t any of those, or held no hosts.'**
  String get importNothingBody;

  /// No description provided for @exportHosts.
  ///
  /// In en, this message translates to:
  /// **'Export Hosts'**
  String get exportHosts;

  /// No description provided for @exportHostsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Your hosts as a file for the web console or another device. No passwords or keys.'**
  String get exportHostsSubtitle;

  /// No description provided for @exportHostsBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Your 1 host is saved as a file you can import here or in the web console.} other{Your {count} hosts are saved as a file you can import here or in the web console.}} Passwords, keys, jump hosts and tunnels stay on this device and are never in it.'**
  String exportHostsBody(int count);

  /// No description provided for @exportHostsAction.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get exportHostsAction;

  /// No description provided for @exportHostsFileType.
  ///
  /// In en, this message translates to:
  /// **'Periscope Host List'**
  String get exportHostsFileType;

  /// No description provided for @exportHostsSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Exported 1 host.} other{Exported {count} hosts.}}'**
  String exportHostsSaved(int count);

  /// No description provided for @exportHostsNone.
  ///
  /// In en, this message translates to:
  /// **'No hosts of yours to export yet.'**
  String get exportHostsNone;

  /// No description provided for @exportHostsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the file.'**
  String get exportHostsFailed;

  /// No description provided for @sharedTitle.
  ///
  /// In en, this message translates to:
  /// **'Shared Files'**
  String get sharedTitle;

  /// No description provided for @sharedBody.
  ///
  /// In en, this message translates to:
  /// **'The remote computer sees this folder as a drive named {name}. On Windows, it\'s under This PC.'**
  String sharedBody(String name);

  /// No description provided for @sharedAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Files'**
  String get sharedAdd;

  /// No description provided for @sharedOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open Folder'**
  String get sharedOpenFolder;

  /// No description provided for @sharedSave.
  ///
  /// In en, this message translates to:
  /// **'Save a Copy'**
  String get sharedSave;

  /// No description provided for @sharedRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get sharedRefresh;

  /// No description provided for @sharedAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add {name}: {error}'**
  String sharedAddFailed(String name, String error);

  /// No description provided for @sharedEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. Add files for the remote computer to open, or save files into this drive from the remote and they\'ll show up here.'**
  String get sharedEmpty;

  /// No description provided for @sessionSharedFiles.
  ///
  /// In en, this message translates to:
  /// **'Shared Files'**
  String get sessionSharedFiles;

  /// No description provided for @settingsShareFolder.
  ///
  /// In en, this message translates to:
  /// **'Share a Folder'**
  String get settingsShareFolder;

  /// No description provided for @settingsShareFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Remote desktops see Periscope\'s transfer folder as a drive, for moving files either way.'**
  String get settingsShareFolderBody;

  /// No description provided for @settingsShareFolderWindows.
  ///
  /// In en, this message translates to:
  /// **'The Windows app can\'t share a folder with a remote desktop. Send files to a computer with Periscope Agent with Send Files, or over SSH with Browse Files.'**
  String get settingsShareFolderWindows;

  /// No description provided for @settingsChooseSendFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose Where to Send'**
  String get settingsChooseSendFolder;

  /// No description provided for @settingsChooseSendFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Send Files asks which folder on the computer they go to. Off, they go to its Downloads folder.'**
  String get settingsChooseSendFolderBody;

  /// No description provided for @settingsChooseSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose Where to Save'**
  String get settingsChooseSaveFolder;

  /// No description provided for @settingsChooseSaveFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Saving files from a computer asks where they go. Off, they go to Downloads.'**
  String get settingsChooseSaveFolderBody;

  /// No description provided for @settingsFilesFolder.
  ///
  /// In en, this message translates to:
  /// **'Files Folder'**
  String get settingsFilesFolder;

  /// No description provided for @settingsFilesFolderPhoneDefault.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get settingsFilesFolderPhoneDefault;

  /// No description provided for @settingsSharedFolderDefault.
  ///
  /// In en, this message translates to:
  /// **'Periscope in Downloads'**
  String get settingsSharedFolderDefault;

  /// No description provided for @settingsMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Send Microphone'**
  String get settingsMicrophone;

  /// No description provided for @settingsMicrophoneBody.
  ///
  /// In en, this message translates to:
  /// **'Remote programs can hear this device\'s microphone, for calls and dictation.'**
  String get settingsMicrophoneBody;

  /// No description provided for @editorShareFolder.
  ///
  /// In en, this message translates to:
  /// **'Share a Folder'**
  String get editorShareFolder;

  /// No description provided for @editorMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Send Microphone'**
  String get editorMicrophone;

  /// No description provided for @editorSectionGateway.
  ///
  /// In en, this message translates to:
  /// **'Remote Desktop Gateway'**
  String get editorSectionGateway;

  /// No description provided for @editorGatewayBody.
  ///
  /// In en, this message translates to:
  /// **'For computers reached through a company\'s gateway. Leave empty to connect directly.'**
  String get editorGatewayBody;

  /// No description provided for @editorGateway.
  ///
  /// In en, this message translates to:
  /// **'Gateway Address'**
  String get editorGateway;

  /// No description provided for @editorGatewayHint.
  ///
  /// In en, this message translates to:
  /// **'gateway.example.com'**
  String get editorGatewayHint;

  /// No description provided for @editorGatewayUsername.
  ///
  /// In en, this message translates to:
  /// **'Gateway Username'**
  String get editorGatewayUsername;

  /// No description provided for @editorGatewayUsernameHelp.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to use the host\'s.'**
  String get editorGatewayUsernameHelp;

  /// No description provided for @editorGatewayPassword.
  ///
  /// In en, this message translates to:
  /// **'Gateway Password'**
  String get editorGatewayPassword;

  /// No description provided for @editorGatewayPasswordHelp.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to use the host\'s.'**
  String get editorGatewayPasswordHelp;

  /// No description provided for @editorGatewayWithJump.
  ///
  /// In en, this message translates to:
  /// **'A gateway replaces the SSH tunnel; choose one or the other.'**
  String get editorGatewayWithJump;

  /// No description provided for @shortcutConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to {host}'**
  String shortcutConnect(String host);

  /// No description provided for @shortcutWake.
  ///
  /// In en, this message translates to:
  /// **'Wake {host}'**
  String shortcutWake(String host);

  /// No description provided for @tileSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get tileSending;

  /// No description provided for @tileSent.
  ///
  /// In en, this message translates to:
  /// **'Wake sent'**
  String get tileSent;

  /// No description provided for @tileFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send'**
  String get tileFailed;

  /// No description provided for @tileDefault.
  ///
  /// In en, this message translates to:
  /// **'Wake-on-LAN'**
  String get tileDefault;

  /// No description provided for @hostAddToHome.
  ///
  /// In en, this message translates to:
  /// **'Add to Home Screen'**
  String get hostAddToHome;

  /// No description provided for @hostGoToSession.
  ///
  /// In en, this message translates to:
  /// **'Go to Session'**
  String get hostGoToSession;

  /// No description provided for @hostCardConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get hostCardConnected;

  /// No description provided for @hostAddToHomeFailed.
  ///
  /// In en, this message translates to:
  /// **'This launcher doesn\'t take shortcuts from apps.'**
  String get hostAddToHomeFailed;

  /// No description provided for @settingsTile.
  ///
  /// In en, this message translates to:
  /// **'Quick Settings Tile'**
  String get settingsTile;

  /// No description provided for @settingsTileBody.
  ///
  /// In en, this message translates to:
  /// **'Wakes this host from the Quick Settings panel, without opening Periscope.'**
  String get settingsTileBody;

  /// No description provided for @settingsTileNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get settingsTileNone;

  /// No description provided for @settingsTileAdd.
  ///
  /// In en, this message translates to:
  /// **'Add the Tile to Quick Settings'**
  String get settingsTileAdd;

  /// No description provided for @settingsTileAddBody.
  ///
  /// In en, this message translates to:
  /// **'Or add it yourself: pull down Quick Settings, tap the pencil, and drag Wake-on-LAN in.'**
  String get settingsTileAddBody;

  /// No description provided for @shortcutHostGone.
  ///
  /// In en, this message translates to:
  /// **'That host isn\'t in Periscope anymore.'**
  String get shortcutHostGone;

  /// No description provided for @snippetsTitle.
  ///
  /// In en, this message translates to:
  /// **'Snippets'**
  String get snippetsTitle;

  /// No description provided for @snippetsNew.
  ///
  /// In en, this message translates to:
  /// **'New Snippet'**
  String get snippetsNew;

  /// No description provided for @snippetsEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Snippet'**
  String get snippetsEdit;

  /// No description provided for @snippetsSendBody.
  ///
  /// In en, this message translates to:
  /// **'Tap one to send it to this terminal.'**
  String get snippetsSendBody;

  /// No description provided for @snippetsManageBody.
  ///
  /// In en, this message translates to:
  /// **'Commands you send often, one tap away in any terminal.'**
  String get snippetsManageBody;

  /// No description provided for @snippetsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No snippets yet. Save a command you type often, like a service restart or a log you tail.'**
  String get snippetsEmpty;

  /// No description provided for @snippetsName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get snippetsName;

  /// No description provided for @snippetsCommand.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get snippetsCommand;

  /// No description provided for @snippetsRun.
  ///
  /// In en, this message translates to:
  /// **'Run It'**
  String get snippetsRun;

  /// No description provided for @snippetsRunBody.
  ///
  /// In en, this message translates to:
  /// **'Press Enter after it. Off leaves it at the prompt to finish.'**
  String get snippetsRunBody;

  /// No description provided for @settingsSnippets.
  ///
  /// In en, this message translates to:
  /// **'Snippets'**
  String get settingsSnippets;

  /// No description provided for @settingsSnippetsBody.
  ///
  /// In en, this message translates to:
  /// **'Saved commands for the terminal.'**
  String get settingsSnippetsBody;

  /// No description provided for @netRefused.
  ///
  /// In en, this message translates to:
  /// **'Nothing answered on port {port} at {host}. Check the port, and that the server is running there.'**
  String netRefused(String host, String port);

  /// No description provided for @netTimedOut.
  ///
  /// In en, this message translates to:
  /// **'{endpoint} didn\'t answer. It may be asleep, off, or on a network that can\'t be reached from here.'**
  String netTimedOut(String endpoint);

  /// No description provided for @netCutShort.
  ///
  /// In en, this message translates to:
  /// **'{host} was reached, but a router on the way drops the rest of the connection. This is often a one-way route between two networks, or a router\'s NAT acceleration.'**
  String netCutShort(String host);

  /// No description provided for @netNotFound.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t find {host}. Check the name, or use its IP address.'**
  String netNotFound(String host);

  /// No description provided for @netUnreachable.
  ///
  /// In en, this message translates to:
  /// **'There\'s no route to {host} from here. Is it on the right network, or behind a VPN?'**
  String netUnreachable(String host);

  /// No description provided for @netReset.
  ///
  /// In en, this message translates to:
  /// **'{host} closed the connection as it opened. The server may not speak this protocol on that port.'**
  String netReset(String host);

  /// No description provided for @snippetsCommandHint.
  ///
  /// In en, this message translates to:
  /// **'sudo systemctl restart nginx'**
  String get snippetsCommandHint;

  /// No description provided for @hostFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to Favorites'**
  String get hostFavorite;

  /// No description provided for @hostUnfavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from Favorites'**
  String get hostUnfavorite;

  /// No description provided for @hostsSort.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get hostsSort;

  /// No description provided for @hostsSortAndView.
  ///
  /// In en, this message translates to:
  /// **'Sort and View'**
  String get hostsSortAndView;

  /// No description provided for @hostsSortRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently Used'**
  String get hostsSortRecent;

  /// No description provided for @hostsSortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get hostsSortName;

  /// No description provided for @hostsSortStatus.
  ///
  /// In en, this message translates to:
  /// **'Online First'**
  String get hostsSortStatus;

  /// No description provided for @hostsSortAdded.
  ///
  /// In en, this message translates to:
  /// **'Order Added'**
  String get hostsSortAdded;

  /// No description provided for @hostsEmptyImport.
  ///
  /// In en, this message translates to:
  /// **'Import Hosts'**
  String get hostsEmptyImport;

  /// No description provided for @vncWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'The VNC server didn\'t accept that password. Check it in Edit Host, then reconnect.'**
  String get vncWrongPassword;

  /// No description provided for @vncNeedsPassword.
  ///
  /// In en, this message translates to:
  /// **'This VNC server needs a password. Add it in Edit Host, then reconnect.'**
  String get vncNeedsPassword;

  /// No description provided for @vncUnsupportedSecurity.
  ///
  /// In en, this message translates to:
  /// **'This VNC server asks for a kind of sign-in Periscope doesn\'t support.'**
  String get vncUnsupportedSecurity;

  /// No description provided for @vncNeedsUsername.
  ///
  /// In en, this message translates to:
  /// **'This server signs in with a user account. Add its username and password in Edit Host, then reconnect.'**
  String get vncNeedsUsername;

  /// No description provided for @editorSectionNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get editorSectionNotes;

  /// No description provided for @editorNotesHint.
  ///
  /// In en, this message translates to:
  /// **'Living room PC. BIOS is F2.'**
  String get editorNotesHint;

  /// No description provided for @editorNotesHelper.
  ///
  /// In en, this message translates to:
  /// **'Anything that helps tell your machines apart. Not for passwords: notes aren\'t kept in the keychain.'**
  String get editorNotesHelper;

  /// No description provided for @editorSectionSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get editorSectionSystem;

  /// No description provided for @editorSystemName.
  ///
  /// In en, this message translates to:
  /// **'Operating System'**
  String get editorSystemName;

  /// No description provided for @editorSystemKernel.
  ///
  /// In en, this message translates to:
  /// **'Kernel'**
  String get editorSystemKernel;

  /// No description provided for @editorSystemArch.
  ///
  /// In en, this message translates to:
  /// **'Architecture'**
  String get editorSystemArch;

  /// No description provided for @editorSystemFromSsh.
  ///
  /// In en, this message translates to:
  /// **'Checked over SSH on {date}'**
  String editorSystemFromSsh(String date);

  /// No description provided for @editorSystemFromHint.
  ///
  /// In en, this message translates to:
  /// **'Going by what the server says about itself. A saved SSH host for this machine gives the full details.'**
  String get editorSystemFromHint;

  /// No description provided for @editorVncUsernameHelper.
  ///
  /// In en, this message translates to:
  /// **'For a Mac, or a server that signs in with an account. Leave it empty for others; they use the password alone.'**
  String get editorVncUsernameHelper;

  /// No description provided for @updateErrorNotAppImage.
  ///
  /// In en, this message translates to:
  /// **'This copy of Periscope isn\'t running as an AppImage, so it can\'t replace itself. Download the new version from the release page.'**
  String get updateErrorNotAppImage;

  /// No description provided for @updateErrorChecksum.
  ///
  /// In en, this message translates to:
  /// **'The download didn\'t match the release\'s checksum, so it wasn\'t installed. Your current version was kept.'**
  String get updateErrorChecksum;

  /// No description provided for @updateErrorWrongFile.
  ///
  /// In en, this message translates to:
  /// **'The download isn\'t a Periscope build for this computer. Your current version was kept.'**
  String get updateErrorWrongFile;

  /// No description provided for @updateErrorQuiet.
  ///
  /// In en, this message translates to:
  /// **'nothing arrived for a minute'**
  String get updateErrorQuiet;

  /// No description provided for @updateErrorCantWrite.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t write next to the app ({path}), so it can\'t update itself here. Your current version was kept. Download the new version from the release page, or move Periscope to a folder you can write to.'**
  String updateErrorCantWrite(String path);

  /// No description provided for @updateErrorFailed.
  ///
  /// In en, this message translates to:
  /// **'The update couldn\'t be installed. Your current version was kept. Download the new version from the release page.'**
  String get updateErrorFailed;

  /// No description provided for @updateWinInUse.
  ///
  /// In en, this message translates to:
  /// **'The last update couldn\'t replace Periscope\'s folder (something was still using a file in it), so this version was started again. Try Install again, or download the new version from the release page.'**
  String get updateWinInUse;

  /// No description provided for @updateWinStillRunning.
  ///
  /// In en, this message translates to:
  /// **'The last update didn\'t install because Periscope didn\'t close in time. Try Install again.'**
  String get updateWinStillRunning;

  /// No description provided for @updateWinLost.
  ///
  /// In en, this message translates to:
  /// **'The last update couldn\'t finish, so this copy was started from Periscope\'s old folder (its name ends in .old). Download the new version from the release page and install it.'**
  String get updateWinLost;

  /// No description provided for @updateWinCrashed.
  ///
  /// In en, this message translates to:
  /// **'The new version closed as soon as it started, so the version you had was put back. Download the new version from the release page to try it again.'**
  String get updateWinCrashed;

  /// No description provided for @diagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get diagnosticsTitle;

  /// No description provided for @diagnosticsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Detailed logs for troubleshooting'**
  String get diagnosticsSubtitle;

  /// No description provided for @diagnosticsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get diagnosticsOn;

  /// No description provided for @diagnosticsIntro.
  ///
  /// In en, this message translates to:
  /// **'When something goes wrong, such as a connection that gets stuck, turn on Diagnostic Logging and make it happen again. Each session gets its own log: open it to copy or save it for a bug report.'**
  String get diagnosticsIntro;

  /// No description provided for @diagnosticsLogging.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic Logging'**
  String get diagnosticsLogging;

  /// No description provided for @diagnosticsLoggingBody.
  ///
  /// In en, this message translates to:
  /// **'Records each step of every connection in detail'**
  String get diagnosticsLoggingBody;

  /// No description provided for @diagnosticsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'The logs hold host addresses and what happened, never passwords or keys. They stay on this device (the newest 20 sessions, a few MB at most) unless you copy, share or save one.'**
  String get diagnosticsPrivacy;

  /// No description provided for @diagnosticsLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get diagnosticsLogs;

  /// No description provided for @diagnosticsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear Logs'**
  String get diagnosticsClear;

  /// No description provided for @diagnosticsClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear Every Log?'**
  String get diagnosticsClearTitle;

  /// No description provided for @diagnosticsClearBody.
  ///
  /// In en, this message translates to:
  /// **'Every diagnostic log kept on this device is deleted.'**
  String get diagnosticsClearBody;

  /// No description provided for @diagnosticsClearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get diagnosticsClearAction;

  /// No description provided for @diagnosticsCleared.
  ///
  /// In en, this message translates to:
  /// **'Logs cleared.'**
  String get diagnosticsCleared;

  /// No description provided for @diagnosticsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing recorded yet. Turn on Diagnostic Logging and try again.'**
  String get diagnosticsEmpty;

  /// No description provided for @diagnosticsFileType.
  ///
  /// In en, this message translates to:
  /// **'Text File'**
  String get diagnosticsFileType;

  /// No description provided for @fileClipSendFiles.
  ///
  /// In en, this message translates to:
  /// **'Send Files'**
  String get fileClipSendFiles;

  /// No description provided for @fileClipCopiedOne.
  ///
  /// In en, this message translates to:
  /// **'{name} copied on {host}'**
  String fileClipCopiedOne(String name, String host);

  /// No description provided for @fileClipCopiedMany.
  ///
  /// In en, this message translates to:
  /// **'{count} items copied on {host}'**
  String fileClipCopiedMany(int count, String host);

  /// No description provided for @fileClipSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get fileClipSave;

  /// No description provided for @fileClipSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving {current} of {total}'**
  String fileClipSaving(int current, int total);

  /// No description provided for @fileClipSendingPercent.
  ///
  /// In en, this message translates to:
  /// **'Sending to {host}: {percent}%'**
  String fileClipSendingPercent(String host, int percent);

  /// No description provided for @fileClipSending.
  ///
  /// In en, this message translates to:
  /// **'Sending {current} of {total} to {host}'**
  String fileClipSending(int current, int total, String host);

  /// No description provided for @fileClipBytes.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String fileClipBytes(String done, String total);

  /// No description provided for @fileClipSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Saved to {where}} other{Saved {count} files to {where}}}'**
  String fileClipSaved(int count, String where);

  /// No description provided for @fileClipDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get fileClipDownloads;

  /// No description provided for @fileClipSent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{File sent} other{{count} files sent}}'**
  String fileClipSent(int count);

  /// No description provided for @fileClipReady.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{File ready to paste on the remote} other{{count} files ready to paste on the remote}}'**
  String fileClipReady(int count);

  /// No description provided for @fileClipPasteNow.
  ///
  /// In en, this message translates to:
  /// **'Paste Now'**
  String get fileClipPasteNow;

  /// No description provided for @fileClipFailed.
  ///
  /// In en, this message translates to:
  /// **'Files didn\'t transfer: {reason}'**
  String fileClipFailed(String reason);

  /// No description provided for @hostsTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get hostsTags;

  /// No description provided for @hostsTagsCount.
  ///
  /// In en, this message translates to:
  /// **'{count} Tags'**
  String hostsTagsCount(int count);

  /// No description provided for @hostsClearTags.
  ///
  /// In en, this message translates to:
  /// **'Clear Tags'**
  String get hostsClearTags;

  /// No description provided for @editorGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get editorGroup;

  /// No description provided for @editorGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Home, Work, Lab'**
  String get editorGroupHint;

  /// No description provided for @editorGroupHelp.
  ///
  /// In en, this message translates to:
  /// **'The host list shows each group as its own section.'**
  String get editorGroupHelp;

  /// No description provided for @hostsUngrouped.
  ///
  /// In en, this message translates to:
  /// **'No Group'**
  String get hostsUngrouped;

  /// No description provided for @hostsGroupCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 host} other{{count} hosts}}'**
  String hostsGroupCount(int count);

  /// No description provided for @hostsGroupExpand.
  ///
  /// In en, this message translates to:
  /// **'Show {group}'**
  String hostsGroupExpand(String group);

  /// No description provided for @hostsGroupCollapse.
  ///
  /// In en, this message translates to:
  /// **'Hide {group}'**
  String hostsGroupCollapse(String group);

  /// No description provided for @hostsGroupRename.
  ///
  /// In en, this message translates to:
  /// **'Rename Group'**
  String get hostsGroupRename;

  /// No description provided for @hostsGroupRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename {group}'**
  String hostsGroupRenameTitle(String group);

  /// No description provided for @hostsGroupUngroup.
  ///
  /// In en, this message translates to:
  /// **'Ungroup Hosts'**
  String get hostsGroupUngroup;

  /// No description provided for @hostsGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group Name'**
  String get hostsGroupName;

  /// No description provided for @hostMoveToGroup.
  ///
  /// In en, this message translates to:
  /// **'Move to Group'**
  String get hostMoveToGroup;

  /// No description provided for @hostMoveToGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Move {host} to a Group'**
  String hostMoveToGroupTitle(String host);

  /// No description provided for @hostNoGroup.
  ///
  /// In en, this message translates to:
  /// **'No Group'**
  String get hostNoGroup;

  /// No description provided for @hostNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New Group'**
  String get hostNewGroup;

  /// No description provided for @commonRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get commonRename;

  /// No description provided for @commonMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get commonMove;

  /// No description provided for @powerMenu.
  ///
  /// In en, this message translates to:
  /// **'Power'**
  String get powerMenu;

  /// No description provided for @powerTitle.
  ///
  /// In en, this message translates to:
  /// **'Power: {host}'**
  String powerTitle(String host);

  /// No description provided for @powerOverSsh.
  ///
  /// In en, this message translates to:
  /// **'Over SSH'**
  String get powerOverSsh;

  /// No description provided for @powerThrough.
  ///
  /// In en, this message translates to:
  /// **'Over SSH, through {host}'**
  String powerThrough(String host);

  /// No description provided for @powerSleep.
  ///
  /// In en, this message translates to:
  /// **'Sleep'**
  String get powerSleep;

  /// No description provided for @powerRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get powerRestart;

  /// No description provided for @powerShutDown.
  ///
  /// In en, this message translates to:
  /// **'Shut Down'**
  String get powerShutDown;

  /// No description provided for @powerSleepBody.
  ///
  /// In en, this message translates to:
  /// **'Saves power until you wake it from Periscope.'**
  String get powerSleepBody;

  /// No description provided for @powerSleepNoWakeBody.
  ///
  /// In en, this message translates to:
  /// **'Set up Wake-on-LAN first if you want to wake it from here.'**
  String get powerSleepNoWakeBody;

  /// No description provided for @powerRestartBody.
  ///
  /// In en, this message translates to:
  /// **'Back in a minute or two.'**
  String get powerRestartBody;

  /// No description provided for @powerShutDownBody.
  ///
  /// In en, this message translates to:
  /// **'Some machines can\'t be woken from off, only from sleep.'**
  String get powerShutDownBody;

  /// No description provided for @powerNeedsSsh.
  ///
  /// In en, this message translates to:
  /// **'Power actions sign in over SSH. Add an SSH host for this machine to use them.'**
  String get powerNeedsSsh;

  /// No description provided for @powerAddSsh.
  ///
  /// In en, this message translates to:
  /// **'Add SSH Host'**
  String get powerAddSsh;

  /// No description provided for @powerUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This device\'s SSH is its own command line, so Periscope can\'t run power actions on it.'**
  String get powerUnsupported;

  /// No description provided for @powerClosesSessions.
  ///
  /// In en, this message translates to:
  /// **'Open sessions to this machine close first.'**
  String get powerClosesSessions;

  /// No description provided for @powerRestartTitle.
  ///
  /// In en, this message translates to:
  /// **'Restart {host}?'**
  String powerRestartTitle(String host);

  /// No description provided for @powerShutDownTitle.
  ///
  /// In en, this message translates to:
  /// **'Shut Down {host}?'**
  String powerShutDownTitle(String host);

  /// No description provided for @powerConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Anything unsaved on it is lost, for anyone using it.'**
  String get powerConfirmBody;

  /// No description provided for @powerWorking.
  ///
  /// In en, this message translates to:
  /// **'Asking {host}…'**
  String powerWorking(String host);

  /// No description provided for @powerUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in to {host} over SSH.'**
  String powerUnreachable(String host);

  /// No description provided for @powerPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Administrator Password'**
  String get powerPasswordTitle;

  /// No description provided for @powerPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'{user} on {host} needs a password for this (sudo). It\'s used once and not saved.'**
  String powerPasswordBody(String user, String host);

  /// No description provided for @powerPasswordWrong.
  ///
  /// In en, this message translates to:
  /// **'That password didn\'t work. Try again.'**
  String get powerPasswordWrong;

  /// No description provided for @powerSleeping.
  ///
  /// In en, this message translates to:
  /// **'{host} is going to sleep.'**
  String powerSleeping(String host);

  /// No description provided for @powerRestarting.
  ///
  /// In en, this message translates to:
  /// **'{host} is restarting.'**
  String powerRestarting(String host);

  /// No description provided for @powerShuttingDown.
  ///
  /// In en, this message translates to:
  /// **'{host} is shutting down.'**
  String powerShuttingDown(String host);

  /// No description provided for @powerSleepAsked.
  ///
  /// In en, this message translates to:
  /// **'Sleep was asked; {host} went offline before answering.'**
  String powerSleepAsked(String host);

  /// No description provided for @powerRestartAsked.
  ///
  /// In en, this message translates to:
  /// **'Restart was asked; {host} went offline before answering.'**
  String powerRestartAsked(String host);

  /// No description provided for @powerShutDownAsked.
  ///
  /// In en, this message translates to:
  /// **'Shut Down was asked; {host} went offline before answering.'**
  String powerShutDownAsked(String host);

  /// No description provided for @powerFailed.
  ///
  /// In en, this message translates to:
  /// **'{host} didn\'t accept the request.'**
  String powerFailed(String host);

  /// No description provided for @settingsScalingAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get settingsScalingAuto;

  /// No description provided for @settingsScalingAutoBody.
  ///
  /// In en, this message translates to:
  /// **'Fits the window, or fills an upright phone with a wide desktop; pan to see the rest.'**
  String get settingsScalingAutoBody;

  /// No description provided for @settingsMagnifier.
  ///
  /// In en, this message translates to:
  /// **'Magnifier'**
  String get settingsMagnifier;

  /// No description provided for @settingsMagnifierBody.
  ///
  /// In en, this message translates to:
  /// **'A close-up under your finger when you press and hold, for small buttons and text.'**
  String get settingsMagnifierBody;

  /// No description provided for @sessionMinimap.
  ///
  /// In en, this message translates to:
  /// **'Desktop overview; drag to move around'**
  String get sessionMinimap;

  /// No description provided for @statsTitle.
  ///
  /// In en, this message translates to:
  /// **'Performance'**
  String get statsTitle;

  /// No description provided for @statsShow.
  ///
  /// In en, this message translates to:
  /// **'Show Performance'**
  String get statsShow;

  /// No description provided for @statsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide Performance'**
  String get statsHide;

  /// No description provided for @statsFps.
  ///
  /// In en, this message translates to:
  /// **'FPS'**
  String get statsFps;

  /// No description provided for @statsBandwidth.
  ///
  /// In en, this message translates to:
  /// **'Bandwidth'**
  String get statsBandwidth;

  /// No description provided for @statsLatency.
  ///
  /// In en, this message translates to:
  /// **'Round Trip'**
  String get statsLatency;

  /// No description provided for @commonShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get commonShare;

  /// No description provided for @linkUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Periscope couldn\'t read that link.'**
  String get linkUnreadable;

  /// No description provided for @widgetEmpty.
  ///
  /// In en, this message translates to:
  /// **'Add a host in Periscope to see it here.'**
  String get widgetEmpty;

  /// No description provided for @settingsWakeSummary.
  ///
  /// In en, this message translates to:
  /// **'Your router, waking before connecting, tile and widget'**
  String get settingsWakeSummary;

  /// No description provided for @settingsWakeRouterFooter.
  ///
  /// In en, this message translates to:
  /// **'Each machine wakes through the router on its network, VLANs included, unless its own Wake Through says otherwise. Machines on none of the listed networks use the first router.'**
  String get settingsWakeRouterFooter;

  /// No description provided for @settingsWaking.
  ///
  /// In en, this message translates to:
  /// **'Waking'**
  String get settingsWaking;

  /// No description provided for @settingsWakeShortcuts.
  ///
  /// In en, this message translates to:
  /// **'From Outside the App'**
  String get settingsWakeShortcuts;

  /// No description provided for @settingsWidgetHint.
  ///
  /// In en, this message translates to:
  /// **'There\'s also a home screen widget: long-press your home screen, choose Widgets, then Periscope.'**
  String get settingsWidgetHint;

  /// No description provided for @diagnosticsTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get diagnosticsTools;

  /// No description provided for @settingsStatsBody.
  ///
  /// In en, this message translates to:
  /// **'Frame rate, bandwidth, round trip and codec over every remote desktop.'**
  String get settingsStatsBody;

  /// No description provided for @settingsFollowCursorBody.
  ///
  /// In en, this message translates to:
  /// **'On a computer with several monitors, show the one its pointer moves to.'**
  String get settingsFollowCursorBody;

  /// No description provided for @settingsFollowFocusBody.
  ///
  /// In en, this message translates to:
  /// **'On a computer with several monitors, show the one with the window in use.'**
  String get settingsFollowFocusBody;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get settingsSearchHint;

  /// No description provided for @settingsSearchNone.
  ///
  /// In en, this message translates to:
  /// **'No settings match.'**
  String get settingsSearchNone;

  /// No description provided for @settingsKeywordsAppearance.
  ///
  /// In en, this message translates to:
  /// **'theme dark light mode night oled amoled black color colour accent font zoom size density spacing grid list compact cards thumbnails previews groups folders sections view sidebar navigation recent animation motion'**
  String get settingsKeywordsAppearance;

  /// No description provided for @settingsKeywordsConnections.
  ///
  /// In en, this message translates to:
  /// **'ping reachable online check probe reconnect background notification disconnect'**
  String get settingsKeywordsConnections;

  /// No description provided for @settingsKeywordsWake.
  ///
  /// In en, this message translates to:
  /// **'wol magic packet router routers relay vlan network networks subnet tile quick settings widget home screen sleep'**
  String get settingsKeywordsWake;

  /// No description provided for @settingsKeywordsDesktop.
  ///
  /// In en, this message translates to:
  /// **'rdp vnc scale fit fill resolution quality bandwidth codec fps latency performance stats sound audio clipboard copy paste folder drive files send save downloads destination drag drop microphone full screen immersive screen on'**
  String get settingsKeywordsDesktop;

  /// No description provided for @settingsKeywordsInput.
  ///
  /// In en, this message translates to:
  /// **'touch trackpad mouse pointer cursor speed magnifier loupe scroll keys keyboard esc ctrl layout language azerty qwertz shortcuts hotkeys'**
  String get settingsKeywordsInput;

  /// No description provided for @settingsKeywordsTerminal.
  ///
  /// In en, this message translates to:
  /// **'ssh snippets commands colors theme font size'**
  String get settingsKeywordsTerminal;

  /// No description provided for @settingsKeywordsSecurity.
  ///
  /// In en, this message translates to:
  /// **'pin lock password fingerprint face biometric keys ssh trusted certificates fingerprints keychain secrets'**
  String get settingsKeywordsSecurity;

  /// No description provided for @settingsKeywordsBackup.
  ///
  /// In en, this message translates to:
  /// **'export import restore move phone migrate rdp remmina ardp'**
  String get settingsKeywordsBackup;

  /// No description provided for @settingsKeywordsAbout.
  ///
  /// In en, this message translates to:
  /// **'version update channel dev stable beta github token automatic logs diagnostics licenses open source engine rust input log traceapps'**
  String get settingsKeywordsAbout;

  /// No description provided for @settingsKeywordsSupport.
  ///
  /// In en, this message translates to:
  /// **'support donate donation ko-fi sponsor github sponsors fund star bug report translate'**
  String get settingsKeywordsSupport;

  /// No description provided for @hostsType.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get hostsType;

  /// No description provided for @settingsHardwareDecode.
  ///
  /// In en, this message translates to:
  /// **'Hardware Video Decoding'**
  String get settingsHardwareDecode;

  /// No description provided for @settingsHardwareDecodeBody.
  ///
  /// In en, this message translates to:
  /// **'Decode video on this device\'s hardware (the graphics card on a computer) for less CPU, battery and heat, falling back if it misbehaves.'**
  String get settingsHardwareDecodeBody;

  /// No description provided for @settingsAccentIndigo.
  ///
  /// In en, this message translates to:
  /// **'Indigo'**
  String get settingsAccentIndigo;

  /// No description provided for @settingsAccentMint.
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get settingsAccentMint;

  /// No description provided for @settingsAccentBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get settingsAccentBlue;

  /// No description provided for @settingsAccentRed.
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get settingsAccentRed;

  /// No description provided for @settingsAccentPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get settingsAccentPurple;

  /// No description provided for @settingsAccentOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get settingsAccentOrange;

  /// No description provided for @settingsAccentTeal.
  ///
  /// In en, this message translates to:
  /// **'Teal'**
  String get settingsAccentTeal;

  /// No description provided for @settingsAccentPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get settingsAccentPink;

  /// No description provided for @settingsAccentYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get settingsAccentYellow;

  /// No description provided for @settingsAccentLime.
  ///
  /// In en, this message translates to:
  /// **'Lime'**
  String get settingsAccentLime;

  /// No description provided for @settingsAccentRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get settingsAccentRose;

  /// No description provided for @settingsAccentCyan.
  ///
  /// In en, this message translates to:
  /// **'Cyan'**
  String get settingsAccentCyan;

  /// No description provided for @settingsHex.
  ///
  /// In en, this message translates to:
  /// **'Hex'**
  String get settingsHex;

  /// No description provided for @settingsRgb.
  ///
  /// In en, this message translates to:
  /// **'RGB'**
  String get settingsRgb;

  /// No description provided for @settingsAccentGraphite.
  ///
  /// In en, this message translates to:
  /// **'Graphite'**
  String get settingsAccentGraphite;

  /// No description provided for @terminalFind.
  ///
  /// In en, this message translates to:
  /// **'Find in Terminal'**
  String get terminalFind;

  /// No description provided for @terminalFindHint.
  ///
  /// In en, this message translates to:
  /// **'Find'**
  String get terminalFindHint;

  /// No description provided for @terminalFindCount.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String terminalFindCount(int current, int total);

  /// No description provided for @terminalFindNone.
  ///
  /// In en, this message translates to:
  /// **'No Matches'**
  String get terminalFindNone;

  /// No description provided for @terminalFindMatchCase.
  ///
  /// In en, this message translates to:
  /// **'Match Case'**
  String get terminalFindMatchCase;

  /// No description provided for @terminalFindOlder.
  ///
  /// In en, this message translates to:
  /// **'Older Match'**
  String get terminalFindOlder;

  /// No description provided for @terminalFindNewer.
  ///
  /// In en, this message translates to:
  /// **'Newer Match'**
  String get terminalFindNewer;

  /// No description provided for @terminalFindClose.
  ///
  /// In en, this message translates to:
  /// **'Close Find'**
  String get terminalFindClose;

  /// No description provided for @sshAgentUsed.
  ///
  /// In en, this message translates to:
  /// **'{host} signed in onward with your key {key}.'**
  String sshAgentUsed(String host, String key);

  /// No description provided for @editorForwardAgent.
  ///
  /// In en, this message translates to:
  /// **'Forward SSH Agent'**
  String get editorForwardAgent;

  /// No description provided for @editorForwardAgentBody.
  ///
  /// In en, this message translates to:
  /// **'Lets programs on this machine (git, ssh to the next one) sign in with your Periscope keys without the keys being copied there. Only for machines you trust: while you\'re connected, anyone with admin rights there can use them.'**
  String get editorForwardAgentBody;

  /// No description provided for @importSshConfig.
  ///
  /// In en, this message translates to:
  /// **'Import from SSH Config'**
  String get importSshConfig;

  /// No description provided for @importSshConfigBody.
  ///
  /// In en, this message translates to:
  /// **'The hosts in ~/.ssh/config on this computer, with the keys they sign in with.'**
  String get importSshConfigBody;

  /// No description provided for @importKey.
  ///
  /// In en, this message translates to:
  /// **'Key: {files}'**
  String importKey(String files);

  /// No description provided for @importForwards.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 port forward} other{{count} port forwards}}'**
  String importForwards(int count);

  /// No description provided for @importAgent.
  ///
  /// In en, this message translates to:
  /// **'Forwards the SSH agent'**
  String get importAgent;

  /// No description provided for @importUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not carried over: {what}'**
  String importUnsupported(String what);

  /// No description provided for @importKeys.
  ///
  /// In en, this message translates to:
  /// **'Import Their Keys Too'**
  String get importKeys;

  /// No description provided for @importKeysElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Their keys are on the computer the config came from. Import them under Settings > Security > SSH Keys.'**
  String get importKeysElsewhere;

  /// No description provided for @importKeyUnlock.
  ///
  /// In en, this message translates to:
  /// **'{name} has a passphrase. Enter it once and the keychain keeps the key from then on.'**
  String importKeyUnlock(String name);

  /// No description provided for @sessionSystemKeysTaken.
  ///
  /// In en, this message translates to:
  /// **'Alt+Tab and the Windows key now go to {host}. Ctrl+Alt+Home gives them back to this computer.'**
  String sessionSystemKeysTaken(String host);

  /// No description provided for @sessionSystemKeysReturned.
  ///
  /// In en, this message translates to:
  /// **'System keys stay on this computer. Click the remote desktop, or press Esc on the toolbar, to send them there again.'**
  String get sessionSystemKeysReturned;

  /// No description provided for @settingsSystemKeys.
  ///
  /// In en, this message translates to:
  /// **'System Keys'**
  String get settingsSystemKeys;

  /// No description provided for @settingsSystemKeysBody.
  ///
  /// In en, this message translates to:
  /// **'Where Alt+Tab and the Windows key go. Ctrl+Alt+Home gives them back; Ctrl+Alt+End sends Ctrl+Alt+Del.'**
  String get settingsSystemKeysBody;

  /// No description provided for @settingsSystemKeysFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Remote in Full Screen'**
  String get settingsSystemKeysFullScreen;

  /// No description provided for @settingsSystemKeysAlways.
  ///
  /// In en, this message translates to:
  /// **'Always Remote'**
  String get settingsSystemKeysAlways;

  /// No description provided for @settingsSystemKeysNever.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get settingsSystemKeysNever;

  /// No description provided for @windowMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get windowMinimize;

  /// No description provided for @windowMaximize.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get windowMaximize;

  /// No description provided for @windowRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get windowRestore;

  /// No description provided for @windowClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get windowClose;

  /// No description provided for @fileDropSend.
  ///
  /// In en, this message translates to:
  /// **'Drop to send to {host}'**
  String fileDropSend(String host);

  /// No description provided for @fileDropHint.
  ///
  /// In en, this message translates to:
  /// **'They\'re pasted where you drop them, in the folder or on the desktop'**
  String get fileDropHint;

  /// No description provided for @fileDropToDownloads.
  ///
  /// In en, this message translates to:
  /// **'They go to its Downloads folder'**
  String get fileDropToDownloads;

  /// No description provided for @fileClipTooBig.
  ///
  /// In en, this message translates to:
  /// **'Those files are too big to copy to {host}. Drag them onto it, or use Send Files.'**
  String fileClipTooBig(String host);

  /// No description provided for @fileClipSendingTo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sending 1 file to {host}…} other{Sending {count} files to {host}…}}'**
  String fileClipSendingTo(int count, String host);

  /// No description provided for @fileDropUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This server can\'t take files'**
  String get fileDropUnsupported;

  /// No description provided for @settingsSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get settingsSupport;

  /// No description provided for @settingsSupportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Ko-fi, GitHub Sponsors, and free ways to help'**
  String get settingsSupportSubtitle;

  /// Button on the Support page that opens the GitHub Sponsors page. GitHub Sponsors is a product name; keep it as is.
  ///
  /// In en, this message translates to:
  /// **'GitHub Sponsors'**
  String get settingsSponsor;

  /// No description provided for @supportLead.
  ///
  /// In en, this message translates to:
  /// **'Periscope is free and always will be. Support is optional and never unlocks anything.'**
  String get supportLead;

  /// No description provided for @supportOtherWays.
  ///
  /// In en, this message translates to:
  /// **'Other Ways to Help'**
  String get supportOtherWays;

  /// No description provided for @supportStar.
  ///
  /// In en, this message translates to:
  /// **'Star on GitHub'**
  String get supportStar;

  /// No description provided for @supportStarSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Stars are how open source projects get found.'**
  String get supportStarSubtitle;

  /// No description provided for @supportReportBug.
  ///
  /// In en, this message translates to:
  /// **'Report a Bug'**
  String get supportReportBug;

  /// No description provided for @supportReportBugSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A clear report fixes it for everyone who hits the same thing.'**
  String get supportReportBugSubtitle;

  /// No description provided for @supportTranslate.
  ///
  /// In en, this message translates to:
  /// **'Help Translate'**
  String get supportTranslate;

  /// No description provided for @supportTranslateSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Make Periscope usable in your language.'**
  String get supportTranslateSubtitle;

  /// No description provided for @settingsWakeRouters.
  ///
  /// In en, this message translates to:
  /// **'Wake Routers'**
  String get settingsWakeRouters;

  /// No description provided for @settingsWakeRoutersInAccount.
  ///
  /// In en, this message translates to:
  /// **'Kept with your account, under Account > Your Data.'**
  String get settingsWakeRoutersInAccount;

  /// No description provided for @wakeRouterAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Router'**
  String get wakeRouterAdd;

  /// No description provided for @wakeRouterAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a Router'**
  String get wakeRouterAddTitle;

  /// No description provided for @wakeRouterAddNew.
  ///
  /// In en, this message translates to:
  /// **'A New SSH Host'**
  String get wakeRouterAddNew;

  /// No description provided for @wakeRouterDefault.
  ///
  /// In en, this message translates to:
  /// **'{name} (default)'**
  String wakeRouterDefault(String name);

  /// No description provided for @wakeRouterGuessed.
  ///
  /// In en, this message translates to:
  /// **'{networks}, from its address. Detect Networks reads them from the router.'**
  String wakeRouterGuessed(String networks);

  /// No description provided for @wakeRouterDetect.
  ///
  /// In en, this message translates to:
  /// **'Detect Networks'**
  String get wakeRouterDetect;

  /// No description provided for @wakeRouterEditNetworks.
  ///
  /// In en, this message translates to:
  /// **'Edit Networks'**
  String get wakeRouterEditNetworks;

  /// No description provided for @wakeRouterMakeDefault.
  ///
  /// In en, this message translates to:
  /// **'Make Default'**
  String get wakeRouterMakeDefault;

  /// No description provided for @wakeRouterNetworksTitle.
  ///
  /// In en, this message translates to:
  /// **'Networks {name} Serves'**
  String wakeRouterNetworksTitle(String name);

  /// No description provided for @wakeRouterNetworksHelp.
  ///
  /// In en, this message translates to:
  /// **'One per line, like 192.168.1.0/24. Leave it empty to read them from the router again.'**
  String get wakeRouterNetworksHelp;

  /// No description provided for @wakeRouterNetworksInvalid.
  ///
  /// In en, this message translates to:
  /// **'Each line needs a network like 192.168.1.0/24.'**
  String get wakeRouterNetworksInvalid;

  /// No description provided for @wakeRouterNetworksFound.
  ///
  /// In en, this message translates to:
  /// **'{name} serves {networks}'**
  String wakeRouterNetworksFound(String name, String networks);

  /// No description provided for @wakeRouterNoNetworks.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read {name}\'s networks. It keeps the ones it had.'**
  String wakeRouterNoNetworks(String name);

  /// No description provided for @wakeRouterReading.
  ///
  /// In en, this message translates to:
  /// **'Reading {name}\'s networks…'**
  String wakeRouterReading(String name);

  /// No description provided for @sessionDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get sessionDetails;

  /// No description provided for @sessionHideDetails.
  ///
  /// In en, this message translates to:
  /// **'Hide Details'**
  String get sessionHideDetails;

  /// No description provided for @sessionCouldNotConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t Connect to {host}'**
  String sessionCouldNotConnectTitle(String host);

  /// No description provided for @commonTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get commonTryAgain;

  /// No description provided for @editorOverridesNone.
  ///
  /// In en, this message translates to:
  /// **'It follows Settings in everything.'**
  String get editorOverridesNone;

  /// No description provided for @editorCustomizeForHost.
  ///
  /// In en, this message translates to:
  /// **'Customize for This Host'**
  String get editorCustomizeForHost;

  /// No description provided for @editorOverrideReset.
  ///
  /// In en, this message translates to:
  /// **'Use the App Default'**
  String get editorOverrideReset;

  /// No description provided for @shortcutsTitle.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get shortcutsTitle;

  /// No description provided for @shortcutsApp.
  ///
  /// In en, this message translates to:
  /// **'Periscope'**
  String get shortcutsApp;

  /// No description provided for @shortcutsSearch.
  ///
  /// In en, this message translates to:
  /// **'Search hosts, or type an address'**
  String get shortcutsSearch;

  /// No description provided for @shortcutsCommandBar.
  ///
  /// In en, this message translates to:
  /// **'Find a computer, a page or something to do'**
  String get shortcutsCommandBar;

  /// No description provided for @commandBarHint.
  ///
  /// In en, this message translates to:
  /// **'A name or an address, or wake, files, page, share'**
  String get commandBarHint;

  /// No description provided for @commandBarNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches that. Try a name, an address or a tag.'**
  String get commandBarNothing;

  /// No description provided for @commandBarRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get commandBarRecent;

  /// No description provided for @commandBarComputers.
  ///
  /// In en, this message translates to:
  /// **'Computers'**
  String get commandBarComputers;

  /// No description provided for @commandBarGoTo.
  ///
  /// In en, this message translates to:
  /// **'Go To'**
  String get commandBarGoTo;

  /// No description provided for @commandBarKeys.
  ///
  /// In en, this message translates to:
  /// **'Arrows to choose, Enter to go, Esc to close'**
  String get commandBarKeys;

  /// No description provided for @commandConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to {name}'**
  String commandConnect(String name);

  /// No description provided for @commandWake.
  ///
  /// In en, this message translates to:
  /// **'Wake {name}'**
  String commandWake(String name);

  /// No description provided for @commandFiles.
  ///
  /// In en, this message translates to:
  /// **'Files on {name}'**
  String commandFiles(String name);

  /// No description provided for @commandPage.
  ///
  /// In en, this message translates to:
  /// **'Open {name}\'s Page'**
  String commandPage(String name);

  /// No description provided for @commandShare.
  ///
  /// In en, this message translates to:
  /// **'Share {name}'**
  String commandShare(String name);

  /// No description provided for @commandAddHost.
  ///
  /// In en, this message translates to:
  /// **'Add {address} as a Host'**
  String commandAddHost(String address);

  /// No description provided for @shortcutsConnectFirst.
  ///
  /// In en, this message translates to:
  /// **'In the search, connect to the first match'**
  String get shortcutsConnectFirst;

  /// No description provided for @shortcutsAddHost.
  ///
  /// In en, this message translates to:
  /// **'Add a host'**
  String get shortcutsAddHost;

  /// No description provided for @shortcutsSections.
  ///
  /// In en, this message translates to:
  /// **'Computers, Sessions, Files'**
  String get shortcutsSections;

  /// No description provided for @shortcutsSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get shortcutsSettings;

  /// No description provided for @shortcutsThisList.
  ///
  /// In en, this message translates to:
  /// **'This list'**
  String get shortcutsThisList;

  /// No description provided for @shortcutsRemoteDesktop.
  ///
  /// In en, this message translates to:
  /// **'Remote Desktop'**
  String get shortcutsRemoteDesktop;

  /// No description provided for @shortcutsFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get shortcutsFullScreen;

  /// No description provided for @shortcutsGiveBackKeys.
  ///
  /// In en, this message translates to:
  /// **'Give Alt+Tab and the Windows key back'**
  String get shortcutsGiveBackKeys;

  /// No description provided for @shortcutsCtrlAltDel.
  ///
  /// In en, this message translates to:
  /// **'Send Ctrl+Alt+Del'**
  String get shortcutsCtrlAltDel;

  /// No description provided for @shortcutsTerminal.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get shortcutsTerminal;

  /// No description provided for @shortcutsFind.
  ///
  /// In en, this message translates to:
  /// **'Find'**
  String get shortcutsFind;

  /// No description provided for @shortcutsFindNext.
  ///
  /// In en, this message translates to:
  /// **'Older / newer match'**
  String get shortcutsFindNext;

  /// No description provided for @settingsShortcutsBody.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+K to search and connect, Ctrl+N to add a host, and more. Ctrl+/ shows them anywhere.'**
  String get settingsShortcutsBody;

  /// No description provided for @sshJumpLoop.
  ///
  /// In en, this message translates to:
  /// **'Connecting through {host} comes back around to where it started. Check the hosts\' Connect Through.'**
  String sshJumpLoop(String host);

  /// No description provided for @sshJumpFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the host this one connects through.'**
  String get sshJumpFailed;

  /// No description provided for @importThrough.
  ///
  /// In en, this message translates to:
  /// **'Connects through {host}'**
  String importThrough(String host);

  /// No description provided for @sshSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get sshSignIn;

  /// No description provided for @sshSignInTo.
  ///
  /// In en, this message translates to:
  /// **'Sign In to {host}'**
  String sshSignInTo(String host);

  /// No description provided for @fileDropRefused.
  ///
  /// In en, this message translates to:
  /// **'the remote didn\'t take them'**
  String get fileDropRefused;

  /// No description provided for @settingsListDense.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get settingsListDense;

  /// No description provided for @settingsShowGroups.
  ///
  /// In en, this message translates to:
  /// **'Show Groups'**
  String get settingsShowGroups;

  /// No description provided for @settingsShowGroupsBody.
  ///
  /// In en, this message translates to:
  /// **'Hosts in their groups, one section each. Off, one list.'**
  String get settingsShowGroupsBody;

  /// No description provided for @hostsView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get hostsView;

  /// No description provided for @settingsKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Keyboard'**
  String get settingsKeyboard;

  /// No description provided for @navCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse Sidebar'**
  String get navCollapse;

  /// No description provided for @navExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand Sidebar'**
  String get navExpand;

  /// No description provided for @navSkipToContent.
  ///
  /// In en, this message translates to:
  /// **'Skip to Content'**
  String get navSkipToContent;

  /// No description provided for @navFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get navFavorites;

  /// No description provided for @navRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get navRecent;

  /// No description provided for @shortcutsSidebar.
  ///
  /// In en, this message translates to:
  /// **'Open or close the sidebar'**
  String get shortcutsSidebar;

  /// No description provided for @statusWaking.
  ///
  /// In en, this message translates to:
  /// **'Waking…'**
  String get statusWaking;

  /// No description provided for @hostsAwake.
  ///
  /// In en, this message translates to:
  /// **'{host} is awake'**
  String hostsAwake(String host);

  /// No description provided for @hostsNotAwake.
  ///
  /// In en, this message translates to:
  /// **'{host} hasn\'t answered yet. It may still be starting, or the wake didn\'t reach it.'**
  String hostsNotAwake(String host);

  /// No description provided for @hostsWakeAgain.
  ///
  /// In en, this message translates to:
  /// **'Wake Again'**
  String get hostsWakeAgain;

  /// No description provided for @settingsSidebarRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent Hosts'**
  String get settingsSidebarRecent;

  /// No description provided for @settingsSidebarRecentBody.
  ///
  /// In en, this message translates to:
  /// **'The open sidebar lists the last few hosts you connected to.'**
  String get settingsSidebarRecentBody;

  /// No description provided for @settingsNavigation.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get settingsNavigation;

  /// No description provided for @settingsSidebar.
  ///
  /// In en, this message translates to:
  /// **'Sidebar'**
  String get settingsSidebar;

  /// No description provided for @settingsSidebarBody.
  ///
  /// In en, this message translates to:
  /// **'On a computer or an unfolded foldable. Its button, or Ctrl+B, switches it too.'**
  String get settingsSidebarBody;

  /// No description provided for @settingsSidebarSlim.
  ///
  /// In en, this message translates to:
  /// **'Slim'**
  String get settingsSidebarSlim;

  /// No description provided for @settingsSidebarOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get settingsSidebarOpen;

  /// No description provided for @editorVncPasswordHelper.
  ///
  /// In en, this message translates to:
  /// **'The server\'s VNC password. On KDE, the unattended access password in Desktop Sharing.'**
  String get editorVncPasswordHelper;

  /// No description provided for @editorVncUsername.
  ///
  /// In en, this message translates to:
  /// **'Username (Optional)'**
  String get editorVncUsername;

  /// No description provided for @sessionInfoVncAnonymousTls.
  ///
  /// In en, this message translates to:
  /// **'Encrypted (TLS). The server has no certificate, so its identity isn\'t checked.'**
  String get sessionInfoVncAnonymousTls;

  /// No description provided for @sessionViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View Only'**
  String get sessionViewOnly;

  /// No description provided for @sessionTakeControl.
  ///
  /// In en, this message translates to:
  /// **'Take Control'**
  String get sessionTakeControl;

  /// No description provided for @sessionMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get sessionMute;

  /// No description provided for @sessionGameMode.
  ///
  /// In en, this message translates to:
  /// **'Game Mode'**
  String get sessionGameMode;

  /// No description provided for @sessionBlockInput.
  ///
  /// In en, this message translates to:
  /// **'Block Keyboard and Mouse'**
  String get sessionBlockInput;

  /// No description provided for @sessionLockOnLeave.
  ///
  /// In en, this message translates to:
  /// **'Lock on Disconnect'**
  String get sessionLockOnLeave;

  /// No description provided for @sessionLockOnLeaveOn.
  ///
  /// In en, this message translates to:
  /// **'This computer locks when you disconnect.'**
  String get sessionLockOnLeaveOn;

  /// No description provided for @sessionLockOnLeaveOff.
  ///
  /// In en, this message translates to:
  /// **'This computer won\'t lock when you disconnect.'**
  String get sessionLockOnLeaveOff;

  /// No description provided for @computerLockOnLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Locks the computer when the last person controlling it disconnects, so nobody at it finds their session open. Each session can change it from its menu.'**
  String get computerLockOnLeaveBody;

  /// No description provided for @evLockOnDisconnectOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on Lock on Disconnect for {pc}'**
  String evLockOnDisconnectOn(String who, String pc);

  /// No description provided for @evLockOnDisconnectOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off Lock on Disconnect for {pc}'**
  String evLockOnDisconnectOff(String who, String pc);

  /// No description provided for @evComputerLocked.
  ///
  /// In en, this message translates to:
  /// **'{pc} was locked as {viewer} disconnected'**
  String evComputerLocked(String pc, String viewer);

  /// No description provided for @evComputerLockedDropped.
  ///
  /// In en, this message translates to:
  /// **'{pc} was locked: {viewer}\'s connection dropped and didn\'t come back'**
  String evComputerLockedDropped(String pc, String viewer);

  /// No description provided for @evComputerLockedEnded.
  ///
  /// In en, this message translates to:
  /// **'{pc} was locked as {viewer}\'s session was ended'**
  String evComputerLockedEnded(String pc, String viewer);

  /// No description provided for @evComputerLockFailed.
  ///
  /// In en, this message translates to:
  /// **'{pc} couldn\'t be locked as {viewer} disconnected: {why}'**
  String evComputerLockFailed(String pc, String viewer, String why);

  /// No description provided for @evDryRun.
  ///
  /// In en, this message translates to:
  /// **' (a trial: nothing was locked)'**
  String get evDryRun;

  /// No description provided for @sessionUnblockInput.
  ///
  /// In en, this message translates to:
  /// **'Unblock Keyboard and Mouse'**
  String get sessionUnblockInput;

  /// No description provided for @sessionInputBlocked.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s keyboard and mouse are blocked. Ctrl+Alt+Del there takes them back.'**
  String get sessionInputBlocked;

  /// No description provided for @sessionInputUnblocked.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s keyboard and mouse work again.'**
  String get sessionInputUnblocked;

  /// No description provided for @sessionInputTakenBack.
  ///
  /// In en, this message translates to:
  /// **'Someone at the computer took back its keyboard and mouse with Ctrl+Alt+Del.'**
  String get sessionInputTakenBack;

  /// No description provided for @sessionPrivacyMode.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode'**
  String get sessionPrivacyMode;

  /// No description provided for @privacyChip.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get privacyChip;

  /// No description provided for @privacyChipTip.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode is on: {host}\'s screens are hidden while you work. Turn it off here.'**
  String privacyChipTip(String host);

  /// No description provided for @sessionPortForwarding.
  ///
  /// In en, this message translates to:
  /// **'Port Forwarding'**
  String get sessionPortForwarding;

  /// No description provided for @forwardIntro.
  ///
  /// In en, this message translates to:
  /// **'Reach a service on {host} from this device: a web page on its localhost, a database, another computer\'s remote desktop. Each port here is on this device only.'**
  String forwardIntro(String host);

  /// No description provided for @forwardEmpty.
  ///
  /// In en, this message translates to:
  /// **'No ports forwarded yet.'**
  String get forwardEmpty;

  /// No description provided for @forwardAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Forward'**
  String get forwardAdd;

  /// No description provided for @forwardStart.
  ///
  /// In en, this message translates to:
  /// **'Start Forwarding'**
  String get forwardStart;

  /// No description provided for @forwardRemoteHost.
  ///
  /// In en, this message translates to:
  /// **'Remote Host'**
  String get forwardRemoteHost;

  /// No description provided for @forwardThisComputer.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get forwardThisComputer;

  /// No description provided for @forwardOtherComputer.
  ///
  /// In en, this message translates to:
  /// **'Another Computer'**
  String get forwardOtherComputer;

  /// No description provided for @forwardOtherHint.
  ///
  /// In en, this message translates to:
  /// **'A name or address, as {host} reaches it'**
  String forwardOtherHint(String host);

  /// No description provided for @forwardRemotePort.
  ///
  /// In en, this message translates to:
  /// **'Remote Port'**
  String get forwardRemotePort;

  /// No description provided for @forwardLocalPort.
  ///
  /// In en, this message translates to:
  /// **'Local Port'**
  String get forwardLocalPort;

  /// No description provided for @forwardLocalPortHint.
  ///
  /// In en, this message translates to:
  /// **'The same as the remote port, or the next free one'**
  String get forwardLocalPortHint;

  /// No description provided for @forwardPortInvalid.
  ///
  /// In en, this message translates to:
  /// **'A port from 1 to 65535.'**
  String get forwardPortInvalid;

  /// No description provided for @forwardListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get forwardListening;

  /// No description provided for @forwardStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get forwardStop;

  /// No description provided for @forwardDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get forwardDismiss;

  /// No description provided for @forwardOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in Browser'**
  String get forwardOpenInBrowser;

  /// No description provided for @forwardCopied.
  ///
  /// In en, this message translates to:
  /// **'Address copied.'**
  String get forwardCopied;

  /// No description provided for @forwardRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get forwardRecent;

  /// No description provided for @forwardWhyOff.
  ///
  /// In en, this message translates to:
  /// **'Port Forwarding is turned off on {host}. Someone there can turn on Allow Port Forwarding in Periscope Agent\'s settings.'**
  String forwardWhyOff(String host);

  /// No description provided for @forwardWhyRights.
  ///
  /// In en, this message translates to:
  /// **'Only the computer\'s owner or an admin can forward ports.'**
  String get forwardWhyRights;

  /// No description provided for @forwardWhyHelp.
  ///
  /// In en, this message translates to:
  /// **'Port Forwarding isn\'t available while helping someone.'**
  String get forwardWhyHelp;

  /// No description provided for @forwardWhyOthers.
  ///
  /// In en, this message translates to:
  /// **'Forwarding to other computers is off on {host}. Someone there can turn on Allow Forwarding to Other Computers in Periscope Agent\'s settings.'**
  String forwardWhyOthers(String host);

  /// No description provided for @forwardWhyBlocked.
  ///
  /// In en, this message translates to:
  /// **'That address can\'t be forwarded to.'**
  String get forwardWhyBlocked;

  /// No description provided for @forwardWhyUnknown.
  ///
  /// In en, this message translates to:
  /// **'{host} couldn\'t find that name.'**
  String forwardWhyUnknown(String host);

  /// No description provided for @forwardWhyRefused.
  ///
  /// In en, this message translates to:
  /// **'Nothing answered there.'**
  String get forwardWhyRefused;

  /// No description provided for @forwardWhyUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} for port forwarding.'**
  String forwardWhyUpdate(String host);

  /// No description provided for @forwardWhyEnded.
  ///
  /// In en, this message translates to:
  /// **'The session ended.'**
  String get forwardWhyEnded;

  /// No description provided for @forwardWhyInUse.
  ///
  /// In en, this message translates to:
  /// **'Port {port} is in use on this device. Choose another.'**
  String forwardWhyInUse(int port);

  /// No description provided for @forwardWhyUnanswered.
  ///
  /// In en, this message translates to:
  /// **'{host} didn\'t answer.'**
  String forwardWhyUnanswered(String host);

  /// No description provided for @forwardWhyLimit.
  ///
  /// In en, this message translates to:
  /// **'That\'s as much as {host} forwards for you at once. Stop a forward, or wait a minute, and try again.'**
  String forwardWhyLimit(String host);

  /// No description provided for @forwardAppOnly.
  ///
  /// In en, this message translates to:
  /// **'Port Forwarding is in the Periscope app: a browser can\'t open a port on this device.'**
  String get forwardAppOnly;

  /// No description provided for @privacyConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn On Privacy Mode?'**
  String get privacyConfirmTitle;

  /// No description provided for @privacyConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{host}\'s screens will say \"{name} is working on this computer\" while you see the desktop as usual, and its keyboard, mouse and sound are held. If you leave with it on, {host} locks first. Ctrl+Alt+Del at the computer ends it at once, and locks.'**
  String privacyConfirmBody(String host, String name);

  /// No description provided for @privacyConfirmOk.
  ///
  /// In en, this message translates to:
  /// **'Turn On'**
  String get privacyConfirmOk;

  /// No description provided for @privacyOn.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode is on. {host}\'s screens are hidden, and its keyboard, mouse and sound are held.'**
  String privacyOn(String host);

  /// No description provided for @privacyOff.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode is off. {host}\'s screens show what you do again.'**
  String privacyOff(String host);

  /// No description provided for @privacyEndedThere.
  ///
  /// In en, this message translates to:
  /// **'They ended Privacy Mode at the computer.'**
  String get privacyEndedThere;

  /// No description provided for @privacyEndedAway.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode ended while you were away, and {host} locked.'**
  String privacyEndedAway(String host);

  /// No description provided for @privacyShowing.
  ///
  /// In en, this message translates to:
  /// **'Their screen shows while Windows asks.'**
  String get privacyShowing;

  /// No description provided for @privacyWhyWindows.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode needs Windows 10 (version 2004) or later.'**
  String get privacyWhyWindows;

  /// No description provided for @privacyWhyService.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode needs Periscope Agent installed for everyone (as a service) on {host}.'**
  String privacyWhyService(String host);

  /// No description provided for @privacyWhyLinux.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode isn\'t available on Linux: X11 can\'t leave a window out of the picture.'**
  String get privacyWhyLinux;

  /// No description provided for @privacyWhyOther.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode isn\'t available on {host}.'**
  String privacyWhyOther(String host);

  /// No description provided for @privacyWhyOff.
  ///
  /// In en, this message translates to:
  /// **'An admin turned off Privacy Mode on this server.'**
  String get privacyWhyOff;

  /// No description provided for @privacyWhyRights.
  ///
  /// In en, this message translates to:
  /// **'Only the computer\'s owner or an admin can use Privacy Mode.'**
  String get privacyWhyRights;

  /// No description provided for @privacyWhyLayer.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode couldn\'t cover {host}\'s screens.'**
  String privacyWhyLayer(String host);

  /// No description provided for @privacyWhyInput.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode couldn\'t hold {host}\'s keyboard and mouse.'**
  String privacyWhyInput(String host);

  /// No description provided for @privacyWhyUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} for Privacy Mode.'**
  String privacyWhyUpdate(String host);

  /// No description provided for @privacyWhyControl.
  ///
  /// In en, this message translates to:
  /// **'Only whoever\'s in control can turn on Privacy Mode.'**
  String get privacyWhyControl;

  /// No description provided for @noteLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave a Note'**
  String get noteLeave;

  /// No description provided for @noteDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Whoever uses {host} sees it on a card once nobody\'s connected, and dismisses it with Got It.'**
  String noteDialogBody(String host);

  /// No description provided for @noteHint.
  ///
  /// In en, this message translates to:
  /// **'Your printer driver is updated. Restart when convenient.'**
  String get noteHint;

  /// No description provided for @noteSend.
  ///
  /// In en, this message translates to:
  /// **'Leave Note'**
  String get noteSend;

  /// No description provided for @noteCounter.
  ///
  /// In en, this message translates to:
  /// **'{count} / {most}'**
  String noteCounter(int count, int most);

  /// No description provided for @noteTooLong.
  ///
  /// In en, this message translates to:
  /// **'A note can be up to {most} characters.'**
  String noteTooLong(int most);

  /// No description provided for @noteLeft.
  ///
  /// In en, this message translates to:
  /// **'Note left for {host}. It shows once nobody\'s connected.'**
  String noteLeft(String host);

  /// No description provided for @noteLeftOffline.
  ///
  /// In en, this message translates to:
  /// **'Note left for {host}. It shows when {host} is back online.'**
  String noteLeftOffline(String host);

  /// No description provided for @noteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t leave the note.'**
  String get noteFailed;

  /// No description provided for @noteUpdateAgent.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} for notes.'**
  String noteUpdateAgent(String host);

  /// No description provided for @noteCantShow.
  ///
  /// In en, this message translates to:
  /// **'{host} can\'t show notes: its agent has no desktop to show them on.'**
  String noteCantShow(String host);

  /// No description provided for @notesLeftTitle.
  ///
  /// In en, this message translates to:
  /// **'Notes Left'**
  String get notesLeftTitle;

  /// No description provided for @notesLeftFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the notes.'**
  String get notesLeftFailed;

  /// No description provided for @noteWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {host}'**
  String noteWaiting(String host);

  /// No description provided for @noteDelivered.
  ///
  /// In en, this message translates to:
  /// **'Delivered, {when}'**
  String noteDelivered(String when);

  /// No description provided for @noteRead.
  ///
  /// In en, this message translates to:
  /// **'Read, {when}'**
  String noteRead(String when);

  /// No description provided for @noteFromYou.
  ///
  /// In en, this message translates to:
  /// **'You, {when}'**
  String noteFromYou(String when);

  /// No description provided for @noteFrom.
  ///
  /// In en, this message translates to:
  /// **'{name}, {when}'**
  String noteFrom(String name, String when);

  /// No description provided for @noteDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Note?'**
  String get noteDeleteTitle;

  /// No description provided for @noteDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'It\'s taken off {host} too, even if it\'s showing there now.'**
  String noteDeleteBody(String host);

  /// No description provided for @noteDeleted.
  ///
  /// In en, this message translates to:
  /// **'Note deleted.'**
  String get noteDeleted;

  /// No description provided for @noteDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the note.'**
  String get noteDeleteFailed;

  /// No description provided for @evNoteLeft.
  ///
  /// In en, this message translates to:
  /// **'{who} left a note for {pc}'**
  String evNoteLeft(String who, String pc);

  /// No description provided for @evNoteRead.
  ///
  /// In en, this message translates to:
  /// **'{pc}: note read'**
  String evNoteRead(String pc);

  /// No description provided for @sessionGameModeOn.
  ///
  /// In en, this message translates to:
  /// **'Game Mode: smooth motion first, and the least delay.'**
  String get sessionGameModeOn;

  /// No description provided for @sessionGameModeOff.
  ///
  /// In en, this message translates to:
  /// **'Game Mode off.'**
  String get sessionGameModeOff;

  /// No description provided for @sessionPenPressure.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure'**
  String get sessionPenPressure;

  /// No description provided for @sessionPenPressureOn.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure on: your pen draws with pressure and tilt.'**
  String get sessionPenPressureOn;

  /// No description provided for @sessionPenPressureOff.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure off: your pen works as a mouse.'**
  String get sessionPenPressureOff;

  /// No description provided for @penWhyUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} for Pen Pressure.'**
  String penWhyUpdate(String host);

  /// No description provided for @penWhyUinput.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure on {host} needs the agent installed for everyone, or access to /dev/uinput.'**
  String penWhyUinput(String host);

  /// No description provided for @penWhyWindows.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure needs Windows 10 (version 1809) or later.'**
  String get penWhyWindows;

  /// No description provided for @penWhyOther.
  ///
  /// In en, this message translates to:
  /// **'Pen Pressure isn\'t available on {host}.'**
  String penWhyOther(String host);

  /// No description provided for @sessionRemotePrinting.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing'**
  String get sessionRemotePrinting;

  /// No description provided for @sessionRemotePrintingOn.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing on: what\'s printed to the Periscope printer on {host} comes here.'**
  String sessionRemotePrintingOn(String host);

  /// No description provided for @sessionRemotePrintingOff.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing off: printouts on {host} don\'t come here.'**
  String sessionRemotePrintingOff(String host);

  /// No description provided for @printWhyUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} for Remote Printing.'**
  String printWhyUpdate(String host);

  /// No description provided for @printWhyOff.
  ///
  /// In en, this message translates to:
  /// **'Allow Remote Printing is off at {host}. It\'s turned on in its agent\'s settings.'**
  String printWhyOff(String host);

  /// No description provided for @printWhySetup.
  ///
  /// In en, this message translates to:
  /// **'The Periscope printer isn\'t set up on {host}. Someone there can set it up in Periscope Agent\'s settings.'**
  String printWhySetup(String host);

  /// No description provided for @printWhyCups.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing needs CUPS, the printing system, on {host}.'**
  String printWhyCups(String host);

  /// No description provided for @printWhyService.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing needs the agent on {host} installed as a service.'**
  String printWhyService(String host);

  /// No description provided for @printWhyOther.
  ///
  /// In en, this message translates to:
  /// **'Remote Printing isn\'t available on {host}.'**
  String printWhyOther(String host);

  /// No description provided for @printedTitle.
  ///
  /// In en, this message translates to:
  /// **'{host} printed {name}'**
  String printedTitle(String host, String name);

  /// No description provided for @printedPages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page} other{{count} pages}}'**
  String printedPages(int count);

  /// No description provided for @printedMore.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more printout} other{{count} more printouts}}'**
  String printedMore(int count);

  /// No description provided for @printedPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get printedPrint;

  /// No description provided for @printedOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get printedOpen;

  /// No description provided for @printedSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get printedSave;

  /// No description provided for @printedPrintOpensTip.
  ///
  /// In en, this message translates to:
  /// **'Opens it in your PDF app, to print it.'**
  String get printedPrintOpensTip;

  /// No description provided for @printedTooMany.
  ///
  /// In en, this message translates to:
  /// **'{name} wasn\'t kept: too many printouts are waiting. Print, save or close the ones here first.'**
  String printedTooMany(String name);

  /// No description provided for @printedCouldntPrint.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t print {name}: {error}'**
  String printedCouldntPrint(String name, String error);

  /// No description provided for @printedCouldntOpen.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open {name}: {error}'**
  String printedCouldntOpen(String name, String error);

  /// No description provided for @printedCouldntSave.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save {name}: {error}'**
  String printedCouldntSave(String name, String error);

  /// No description provided for @sessionChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get sessionChat;

  /// No description provided for @sessionDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get sessionDraw;

  /// No description provided for @sessionDrawStop.
  ///
  /// In en, this message translates to:
  /// **'Stop Drawing'**
  String get sessionDrawStop;

  /// No description provided for @drawHint.
  ///
  /// In en, this message translates to:
  /// **'Drawing. Your clicks don\'t reach the computer.'**
  String get drawHint;

  /// No description provided for @drawHintTouch.
  ///
  /// In en, this message translates to:
  /// **'Drawing. Your taps don\'t reach the computer.'**
  String get drawHintTouch;

  /// No description provided for @drawHintEsc.
  ///
  /// In en, this message translates to:
  /// **'Esc to stop'**
  String get drawHintEsc;

  /// No description provided for @drawLaser.
  ///
  /// In en, this message translates to:
  /// **'Laser'**
  String get drawLaser;

  /// No description provided for @drawPen.
  ///
  /// In en, this message translates to:
  /// **'Pen'**
  String get drawPen;

  /// No description provided for @drawHighlighter.
  ///
  /// In en, this message translates to:
  /// **'Highlighter'**
  String get drawHighlighter;

  /// No description provided for @drawArrow.
  ///
  /// In en, this message translates to:
  /// **'Arrow'**
  String get drawArrow;

  /// No description provided for @drawBox.
  ///
  /// In en, this message translates to:
  /// **'Box'**
  String get drawBox;

  /// No description provided for @drawColor.
  ///
  /// In en, this message translates to:
  /// **'Your Color'**
  String get drawColor;

  /// No description provided for @drawColorPick.
  ///
  /// In en, this message translates to:
  /// **'Pick a Color'**
  String get drawColorPick;

  /// No description provided for @drawUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get drawUndo;

  /// No description provided for @drawClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get drawClear;

  /// No description provided for @drawKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep'**
  String get drawKeep;

  /// No description provided for @drawKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Drawings stay until you turn Keep off.'**
  String get drawKeepHint;

  /// No description provided for @drawIsDrawing.
  ///
  /// In en, this message translates to:
  /// **'{name} is drawing'**
  String drawIsDrawing(String name);

  /// No description provided for @drawPageOnly.
  ///
  /// In en, this message translates to:
  /// **'{name} can draw on this page. It shows here only, not over other windows: a browser limit.'**
  String drawPageOnly(String name);

  /// No description provided for @sessionChatWith.
  ///
  /// In en, this message translates to:
  /// **'Chat with {name}'**
  String sessionChatWith(String name);

  /// No description provided for @sessionChatEmpty.
  ///
  /// In en, this message translates to:
  /// **'Messages go to whoever\'s at {name}.'**
  String sessionChatEmpty(String name);

  /// No description provided for @sessionChatHint.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get sessionChatHint;

  /// No description provided for @sessionChatSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sessionChatSend;

  /// No description provided for @sessionChatSending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get sessionChatSending;

  /// No description provided for @chatSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get chatSent;

  /// No description provided for @chatSeen.
  ///
  /// In en, this message translates to:
  /// **'Seen'**
  String get chatSeen;

  /// No description provided for @chatWaitingFor.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {name}'**
  String chatWaitingFor(String name);

  /// No description provided for @chatWaitingSomeone.
  ///
  /// In en, this message translates to:
  /// **'Waiting for someone to join'**
  String get chatWaitingSomeone;

  /// No description provided for @chatTyping.
  ///
  /// In en, this message translates to:
  /// **'{name} is typing'**
  String chatTyping(String name);

  /// No description provided for @chatMessageTo.
  ///
  /// In en, this message translates to:
  /// **'Message {name}'**
  String chatMessageTo(String name);

  /// No description provided for @chatReplyTo.
  ///
  /// In en, this message translates to:
  /// **'Reply to {name}'**
  String chatReplyTo(String name);

  /// No description provided for @chatNewMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String chatNewMessages(int count);

  /// No description provided for @chatCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy Text'**
  String get chatCopy;

  /// No description provided for @chatCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get chatCopied;

  /// No description provided for @chatPreview.
  ///
  /// In en, this message translates to:
  /// **'Message from {name}'**
  String chatPreview(String name);

  /// No description provided for @sessionChatYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get sessionChatYou;

  /// No description provided for @sessionChatClose.
  ///
  /// In en, this message translates to:
  /// **'Close Chat'**
  String get sessionChatClose;

  /// No description provided for @sessionChatOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get sessionChatOpen;

  /// No description provided for @sessionChatMessage.
  ///
  /// In en, this message translates to:
  /// **'{name}: {text}'**
  String sessionChatMessage(String name, String text);

  /// No description provided for @sessionCaptureMouse.
  ///
  /// In en, this message translates to:
  /// **'Capture Mouse'**
  String get sessionCaptureMouse;

  /// No description provided for @sessionReleaseMouse.
  ///
  /// In en, this message translates to:
  /// **'Release Mouse'**
  String get sessionReleaseMouse;

  /// No description provided for @sessionMouseCaptured.
  ///
  /// In en, this message translates to:
  /// **'Mouse captured. Press Ctrl+Alt+Shift+Z to let it go.'**
  String get sessionMouseCaptured;

  /// No description provided for @sessionNoMouse.
  ///
  /// In en, this message translates to:
  /// **'Connect a mouse to capture it.'**
  String get sessionNoMouse;

  /// No description provided for @sessionControllerConnected.
  ///
  /// In en, this message translates to:
  /// **'Controller connected: it plays on {computer}'**
  String sessionControllerConnected(String computer);

  /// No description provided for @sessionControllerNeedsDriver.
  ///
  /// In en, this message translates to:
  /// **'{computer} can\'t take controllers until controller support (the ViGEmBus driver) is installed there: its page on the server has Install Controller Support'**
  String sessionControllerNeedsDriver(String computer);

  /// No description provided for @sessionControllerUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{computer} can\'t take controllers: its agent can\'t make them there'**
  String sessionControllerUnsupported(String computer);

  /// No description provided for @sessionControllerViewOnly.
  ///
  /// In en, this message translates to:
  /// **'Controller connected: it doesn\'t play on {computer} while you only watch'**
  String sessionControllerViewOnly(String computer);

  /// No description provided for @sessionMouseWayland.
  ///
  /// In en, this message translates to:
  /// **'This desktop doesn\'t let apps capture the mouse (it has no Wayland pointer lock).'**
  String get sessionMouseWayland;

  /// No description provided for @sessionMouseRefused.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t capture the mouse. Another app may be holding it.'**
  String get sessionMouseRefused;

  /// No description provided for @sessionUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get sessionUnmute;

  /// No description provided for @agentAuthTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect to {host}'**
  String agentAuthTitle(String host);

  /// No description provided for @agentAuthPair.
  ///
  /// In en, this message translates to:
  /// **'Pair This Device'**
  String get agentAuthPair;

  /// No description provided for @agentAuthPairBody.
  ///
  /// In en, this message translates to:
  /// **'Type the code the computer shows. After that, this device connects on its own.'**
  String get agentAuthPairBody;

  /// No description provided for @agentAuthPairCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get agentAuthPairCode;

  /// No description provided for @agentAuthPairEnter.
  ///
  /// In en, this message translates to:
  /// **'Type the code shown on the computer. It works for a minute.'**
  String get agentAuthPairEnter;

  /// No description provided for @agentAuthWrongPairCode.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t match the code on the computer.'**
  String get agentAuthWrongPairCode;

  /// No description provided for @agentAuthOnce.
  ///
  /// In en, this message translates to:
  /// **'Just This Once'**
  String get agentAuthOnce;

  /// No description provided for @agentAuthOnceBody.
  ///
  /// In en, this message translates to:
  /// **'Someone at the computer allows this connection only.'**
  String get agentAuthOnceBody;

  /// No description provided for @agentAuthPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get agentAuthPassword;

  /// No description provided for @agentAuthPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'The password set on the computer. Nobody needs to be there.'**
  String get agentAuthPasswordBody;

  /// No description provided for @agentAuthCode.
  ///
  /// In en, this message translates to:
  /// **'One-Time Code'**
  String get agentAuthCode;

  /// No description provided for @agentAuthCodeBody.
  ///
  /// In en, this message translates to:
  /// **'A code shown on the computer, good for one connection.'**
  String get agentAuthCodeBody;

  /// No description provided for @agentAuthRemember.
  ///
  /// In en, this message translates to:
  /// **'Pair This Device'**
  String get agentAuthRemember;

  /// No description provided for @agentAuthRememberBody.
  ///
  /// In en, this message translates to:
  /// **'Connect without the password from now on.'**
  String get agentAuthRememberBody;

  /// No description provided for @agentAuthConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get agentAuthConnect;

  /// No description provided for @agentAuthWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for someone at the computer to allow it.'**
  String get agentAuthWaiting;

  /// No description provided for @agentAuthCheckCode.
  ///
  /// In en, this message translates to:
  /// **'Allow it only if the computer shows this code:'**
  String get agentAuthCheckCode;

  /// No description provided for @agentAuthWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'That password isn\'t right.'**
  String get agentAuthWrongPassword;

  /// No description provided for @agentAuthWrongCode.
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t right, or it has run out.'**
  String get agentAuthWrongCode;

  /// No description provided for @agentAuthDenied.
  ///
  /// In en, this message translates to:
  /// **'{host} didn\'t let this device in. Someone there said no, or didn\'t answer in time.'**
  String agentAuthDenied(String host);

  /// No description provided for @agentReplaced.
  ///
  /// In en, this message translates to:
  /// **'Another device connected to {host}.'**
  String agentReplaced(String host);

  /// No description provided for @sessionInUseTitle.
  ///
  /// In en, this message translates to:
  /// **'{host} Is In Use'**
  String sessionInUseTitle(String host);

  /// No description provided for @sessionInUseBody.
  ///
  /// In en, this message translates to:
  /// **'{who} is connected to {host}. Connecting here ends their session.'**
  String sessionInUseBody(String who, String host);

  /// No description provided for @sessionOpenHereTitle.
  ///
  /// In en, this message translates to:
  /// **'{host} Is Already Open'**
  String sessionOpenHereTitle(String host);

  /// No description provided for @sessionOpenHereBody.
  ///
  /// In en, this message translates to:
  /// **'{host} is already open in another session on this device. Connecting here ends that session.'**
  String sessionOpenHereBody(String host);

  /// No description provided for @sessionConnectAnyway.
  ///
  /// In en, this message translates to:
  /// **'Connect Anyway'**
  String get sessionConnectAnyway;

  /// No description provided for @sessionInUseNow.
  ///
  /// In en, this message translates to:
  /// **'{who} is connected to {host}.'**
  String sessionInUseNow(String who, String host);

  /// No description provided for @sessionOpenHereNow.
  ///
  /// In en, this message translates to:
  /// **'{host} is open in another session on this device.'**
  String sessionOpenHereNow(String host);

  /// No description provided for @sessionInUseWait.
  ///
  /// In en, this message translates to:
  /// **'{who} is connected to {host}, and can do more there than you can, so you can\'t take over. You\'re connected once they leave.'**
  String sessionInUseWait(String who, String host);

  /// No description provided for @sessionUnanswered.
  ///
  /// In en, this message translates to:
  /// **'Nobody answered in time, so you weren\'t connected.'**
  String get sessionUnanswered;

  /// No description provided for @sessionConnectHere.
  ///
  /// In en, this message translates to:
  /// **'Connect Here'**
  String get sessionConnectHere;

  /// No description provided for @agentNoScreen.
  ///
  /// In en, this message translates to:
  /// **'{host} couldn\'t share its screen.'**
  String agentNoScreen(String host);

  /// No description provided for @sessionViewOnlyOn.
  ///
  /// In en, this message translates to:
  /// **'View only: your mouse, keyboard and clipboard stay on this device.'**
  String get sessionViewOnlyOn;

  /// No description provided for @sessionViewOnlyOff.
  ///
  /// In en, this message translates to:
  /// **'Your mouse, keyboard and clipboard reach the remote again.'**
  String get sessionViewOnlyOff;

  /// No description provided for @sessionViewOnlyBadge.
  ///
  /// In en, this message translates to:
  /// **'View Only (Select to Take Control)'**
  String get sessionViewOnlyBadge;

  /// No description provided for @editorViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View Only'**
  String get editorViewOnly;

  /// No description provided for @editorViewOnlyBody.
  ///
  /// In en, this message translates to:
  /// **'Watch the screen without sending your mouse, keyboard or clipboard. Switch it any time from the session\'s menu.'**
  String get editorViewOnlyBody;

  /// No description provided for @editorResolutionServer.
  ///
  /// In en, this message translates to:
  /// **'Server\'s Own Size'**
  String get editorResolutionServer;

  /// No description provided for @editorResolutionServerBody.
  ///
  /// In en, this message translates to:
  /// **'The desktop stays the size the server has; the window scales it to fit.'**
  String get editorResolutionServerBody;

  /// No description provided for @editorResolutionMatchVncBody.
  ///
  /// In en, this message translates to:
  /// **'Where the server allows it (a virtual desktop, such as TigerVNC\'s), the desktop is sized to this window and follows it. A real screen keeps its own size.'**
  String get editorResolutionMatchVncBody;

  /// No description provided for @editorResolutionFixedVncBody.
  ///
  /// In en, this message translates to:
  /// **'Asked for this size where the server allows it (a virtual desktop); the window scales it to fit.'**
  String get editorResolutionFixedVncBody;

  /// No description provided for @editorWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get editorWallpaper;

  /// No description provided for @editorAnimations.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get editorAnimations;

  /// No description provided for @editorVisualStyles.
  ///
  /// In en, this message translates to:
  /// **'Visual Styles'**
  String get editorVisualStyles;

  /// No description provided for @editorFontSmoothing.
  ///
  /// In en, this message translates to:
  /// **'Font Smoothing'**
  String get editorFontSmoothing;

  /// No description provided for @editorDesktopEffects.
  ///
  /// In en, this message translates to:
  /// **'Desktop Effects'**
  String get editorDesktopEffects;

  /// No description provided for @editorEffectByQuality.
  ///
  /// In en, this message translates to:
  /// **'Set by Quality'**
  String get editorEffectByQuality;

  /// No description provided for @sessionInfoDesktopName.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get sessionInfoDesktopName;

  /// No description provided for @editorAllMonitors.
  ///
  /// In en, this message translates to:
  /// **'Use All Monitors'**
  String get editorAllMonitors;

  /// No description provided for @editorAllMonitorsBody.
  ///
  /// In en, this message translates to:
  /// **'Spread the session across every monitor here, one remote screen each, as Windows\' own Remote Desktop client does. F11 gives the window back.'**
  String get editorAllMonitorsBody;

  /// No description provided for @sessionPictureInPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture-in-Picture'**
  String get sessionPictureInPicture;

  /// No description provided for @sessionBackToFullSize.
  ///
  /// In en, this message translates to:
  /// **'Back to Full Size'**
  String get sessionBackToFullSize;

  /// No description provided for @settingsPictureInPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture-in-Picture'**
  String get settingsPictureInPicture;

  /// No description provided for @settingsPictureInPictureBody.
  ///
  /// In en, this message translates to:
  /// **'Leaving the app during a session shrinks it into a small window that stays on screen, to watch while you do something else.'**
  String get settingsPictureInPictureBody;

  /// No description provided for @serverAnswered.
  ///
  /// In en, this message translates to:
  /// **'The server answered {code}.'**
  String serverAnswered(int code);

  /// No description provided for @serverNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'The server didn\'t answer.'**
  String get serverNoAnswer;

  /// No description provided for @serverUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server: {error}'**
  String serverUnreachable(String error);

  /// No description provided for @serverBadAddress.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a server address.'**
  String get serverBadAddress;

  /// No description provided for @serverPlainHttp.
  ///
  /// In en, this message translates to:
  /// **'Not encrypted: your password and everything after it can be read on the way to this server. Use https:// unless it\'s on your own network.'**
  String get serverPlainHttp;

  /// No description provided for @serverCertUntrusted.
  ///
  /// In en, this message translates to:
  /// **'This device doesn\'t trust the server\'s certificate (it\'s self-signed, expired, or for another name). Give the server a certificate from a public authority (Caddy and most reverse proxies get one from Let\'s Encrypt by themselves), or use its http:// address on your own network.'**
  String get serverCertUntrusted;

  /// No description provided for @serverNotHttps.
  ///
  /// In en, this message translates to:
  /// **'The server didn\'t answer over HTTPS. If it isn\'t set up for HTTPS, start its address with http://.'**
  String get serverNotHttps;

  /// No description provided for @serverNotPeriscope.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a Periscope Server.'**
  String get serverNotPeriscope;

  /// No description provided for @serverTooOld.
  ///
  /// In en, this message translates to:
  /// **'The server doesn\'t have this yet. Update Periscope Server, then try again.'**
  String get serverTooOld;

  /// No description provided for @serverSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Signed out on the server. Sign in again in Settings.'**
  String get serverSignedOut;

  /// No description provided for @serverInUseBy.
  ///
  /// In en, this message translates to:
  /// **'In use by {name}'**
  String serverInUseBy(String name);

  /// No description provided for @serverFooter.
  ///
  /// In en, this message translates to:
  /// **'A Periscope Server keeps your computers in one place, and connects you to them from anywhere, even when you\'re not on the same network.'**
  String get serverFooter;

  /// No description provided for @serverNotSignedIn.
  ///
  /// In en, this message translates to:
  /// **'Not Signed In'**
  String get serverNotSignedIn;

  /// No description provided for @serverNotSignedInBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in to your Periscope Server to see its computers here, connect from anywhere and keep your hosts and settings in step on every device.'**
  String get serverNotSignedInBody;

  /// No description provided for @serverSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get serverSignIn;

  /// No description provided for @serverSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign Out'**
  String get serverSignOut;

  /// No description provided for @serverSignOutTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign Out?'**
  String get serverSignOutTitle;

  /// No description provided for @serverSignOutBody.
  ///
  /// In en, this message translates to:
  /// **'Its computers leave your list here until you sign in again. Nothing changes on {server}.'**
  String serverSignOutBody(String server);

  /// No description provided for @serverAccountOn.
  ///
  /// In en, this message translates to:
  /// **'{username} on {server}'**
  String serverAccountOn(String username, String server);

  /// No description provided for @serverOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open Web Console'**
  String get serverOpenInBrowser;

  /// No description provided for @serverOpenInBrowserBody.
  ///
  /// In en, this message translates to:
  /// **'Add computers and choose who can reach them, in your browser'**
  String get serverOpenInBrowserBody;

  /// No description provided for @serverSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign In to a Server'**
  String get serverSignInTitle;

  /// No description provided for @serverTwoStepTitle.
  ///
  /// In en, this message translates to:
  /// **'Two-Step Verification'**
  String get serverTwoStepTitle;

  /// No description provided for @serverTwoStepBody.
  ///
  /// In en, this message translates to:
  /// **'Enter the 6-digit code from your authenticator app.'**
  String get serverTwoStepBody;

  /// No description provided for @serverTwoStepRecoveryBody.
  ///
  /// In en, this message translates to:
  /// **'Enter one of the recovery codes you kept when you turned this on. Each works once.'**
  String get serverTwoStepRecoveryBody;

  /// No description provided for @serverTwoStepCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get serverTwoStepCode;

  /// No description provided for @serverRecoveryCode.
  ///
  /// In en, this message translates to:
  /// **'Recovery Code'**
  String get serverRecoveryCode;

  /// No description provided for @serverUseRecoveryCode.
  ///
  /// In en, this message translates to:
  /// **'Use a Recovery Code'**
  String get serverUseRecoveryCode;

  /// No description provided for @serverUseAuthenticator.
  ///
  /// In en, this message translates to:
  /// **'Use the Authenticator App'**
  String get serverUseAuthenticator;

  /// No description provided for @serverVerify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get serverVerify;

  /// No description provided for @serverSignInBody.
  ///
  /// In en, this message translates to:
  /// **'Your Periscope Server\'s address, and your account there.'**
  String get serverSignInBody;

  /// No description provided for @serverSsoContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue with {provider}'**
  String serverSsoContinue(String provider);

  /// No description provided for @serverSsoWaiting.
  ///
  /// In en, this message translates to:
  /// **'Finish signing in in your browser, then come back here.'**
  String get serverSsoWaiting;

  /// No description provided for @serverSsoOr.
  ///
  /// In en, this message translates to:
  /// **'or'**
  String get serverSsoOr;

  /// No description provided for @serverSsoNoBrowser.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the browser.'**
  String get serverSsoNoBrowser;

  /// No description provided for @serverSsoTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Single sign-on ran out of time. Try again.'**
  String get serverSsoTimedOut;

  /// No description provided for @serverSsoFailed.
  ///
  /// In en, this message translates to:
  /// **'Single sign-on didn\'t finish. Try again.'**
  String get serverSsoFailed;

  /// No description provided for @serverSsoCanceled.
  ///
  /// In en, this message translates to:
  /// **'Single sign-on was canceled.'**
  String get serverSsoCanceled;

  /// No description provided for @serverSsoPageDone.
  ///
  /// In en, this message translates to:
  /// **'You\'re signed in'**
  String get serverSsoPageDone;

  /// No description provided for @serverSsoPageDoneBody.
  ///
  /// In en, this message translates to:
  /// **'You can close this tab and go back to Periscope.'**
  String get serverSsoPageDoneBody;

  /// No description provided for @serverSsoPageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign you in'**
  String get serverSsoPageFailed;

  /// No description provided for @serverSsoPageFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Go back to Periscope to see why.'**
  String get serverSsoPageFailedBody;

  /// No description provided for @serverForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot Password?'**
  String get serverForgotPassword;

  /// No description provided for @serverForgotTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset Your Password'**
  String get serverForgotTitle;

  /// No description provided for @serverForgotBody.
  ///
  /// In en, this message translates to:
  /// **'Enter your username or email address. If there\'s an account with an email address, the server sends a link.'**
  String get serverForgotBody;

  /// No description provided for @serverForgotWho.
  ///
  /// In en, this message translates to:
  /// **'Username or Email'**
  String get serverForgotWho;

  /// No description provided for @serverForgotSend.
  ///
  /// In en, this message translates to:
  /// **'Send Link'**
  String get serverForgotSend;

  /// No description provided for @serverResetSent.
  ///
  /// In en, this message translates to:
  /// **'If there\'s an account with an email address, a link is on its way.'**
  String get serverResetSent;

  /// No description provided for @serverAddress.
  ///
  /// In en, this message translates to:
  /// **'Server Address'**
  String get serverAddress;

  /// No description provided for @serverUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get serverUsername;

  /// No description provided for @serverHelpSession.
  ///
  /// In en, this message translates to:
  /// **'Help Session'**
  String get serverHelpSession;

  /// No description provided for @serverHelpSomeone.
  ///
  /// In en, this message translates to:
  /// **'Help Someone'**
  String get serverHelpSomeone;

  /// No description provided for @serverHelpSomeoneBody.
  ///
  /// In en, this message translates to:
  /// **'A link for someone who isn\'t on your server'**
  String get serverHelpSomeoneBody;

  /// No description provided for @helpTitle.
  ///
  /// In en, this message translates to:
  /// **'Help Someone'**
  String get helpTitle;

  /// No description provided for @helpGetCode.
  ///
  /// In en, this message translates to:
  /// **'Get a Code'**
  String get helpGetCode;

  /// No description provided for @helpCodeAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask them to open {page} and type this code:'**
  String helpCodeAsk(String page);

  /// No description provided for @helpCodeHint.
  ///
  /// In en, this message translates to:
  /// **'It works once, within the hour. Nothing is installed, and it ends when they close it.'**
  String get helpCodeHint;

  /// No description provided for @helpQrHint.
  ///
  /// In en, this message translates to:
  /// **'Or they point their phone\'s camera at this code: it opens the link, with nothing to type.'**
  String get helpQrHint;

  /// No description provided for @helpOrLink.
  ///
  /// In en, this message translates to:
  /// **'Or Send a Link'**
  String get helpOrLink;

  /// No description provided for @helpLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Help Link'**
  String get helpLinkLabel;

  /// No description provided for @helpCommandLabel.
  ///
  /// In en, this message translates to:
  /// **'Or the Command'**
  String get helpCommandLabel;

  /// No description provided for @helpWaitingOpen.
  ///
  /// In en, this message translates to:
  /// **'Waiting for them to open the page…'**
  String get helpWaitingOpen;

  /// No description provided for @helpWaitingRun.
  ///
  /// In en, this message translates to:
  /// **'They\'ve opened the page. Waiting for them to run it…'**
  String get helpWaitingRun;

  /// No description provided for @helpIntro.
  ///
  /// In en, this message translates to:
  /// **'For someone who isn\'t on this server: a friend, or a relative. You read them a code to type at this server\'s help page (or send a link), they run what it shows, allow you in when their computer asks, and it\'s over when they close it.'**
  String get helpIntro;

  /// No description provided for @helpShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get helpShare;

  /// No description provided for @helpCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get helpCopy;

  /// No description provided for @helpCopied.
  ///
  /// In en, this message translates to:
  /// **'Help link copied'**
  String get helpCopied;

  /// No description provided for @helpClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get helpClose;

  /// No description provided for @helpWorksUntil.
  ///
  /// In en, this message translates to:
  /// **'The code works {until}.'**
  String helpWorksUntil(String until);

  /// No description provided for @helpCodeRanOut.
  ///
  /// In en, this message translates to:
  /// **'This code has run out. Get a new one to read out.'**
  String get helpCodeRanOut;

  /// No description provided for @helpNewCode.
  ///
  /// In en, this message translates to:
  /// **'Get a New Code'**
  String get helpNewCode;

  /// No description provided for @helpCancelCode.
  ///
  /// In en, this message translates to:
  /// **'Cancel Code'**
  String get helpCancelCode;

  /// No description provided for @helpLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get helpLater;

  /// No description provided for @helpReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} Is Ready'**
  String helpReadyTitle(String name);

  /// No description provided for @helpReadyBody.
  ///
  /// In en, this message translates to:
  /// **'{name} is waiting for you. When you connect, their computer asks them to allow you. It\'s in your computers until they close it.'**
  String helpReadyBody(String name);

  /// No description provided for @helpShareSubject.
  ///
  /// In en, this message translates to:
  /// **'Help with your computer'**
  String get helpShareSubject;

  /// No description provided for @helpShareText.
  ///
  /// In en, this message translates to:
  /// **'Open this on the computer you need help with, and follow the steps: {url}'**
  String helpShareText(String url);

  /// No description provided for @manageAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get manageAccount;

  /// No description provided for @managePeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get managePeople;

  /// No description provided for @manageDeploy.
  ///
  /// In en, this message translates to:
  /// **'Deploy'**
  String get manageDeploy;

  /// No description provided for @manageActivity.
  ///
  /// In en, this message translates to:
  /// **'Activity'**
  String get manageActivity;

  /// No description provided for @manageServerSettings.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get manageServerSettings;

  /// No description provided for @manageSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get manageSaved;

  /// No description provided for @manageSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get manageSave;

  /// No description provided for @manageDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get manageDone;

  /// No description provided for @manageCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get manageCopy;

  /// No description provided for @manageCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get manageCopied;

  /// No description provided for @manageRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get manageRemove;

  /// No description provided for @manageChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get manageChange;

  /// No description provided for @manageAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get manageAdd;

  /// No description provided for @manageTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn On'**
  String get manageTurnOn;

  /// No description provided for @manageTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off'**
  String get manageTurnOff;

  /// No description provided for @manageNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get manageNotSet;

  /// No description provided for @manageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load this: {error}'**
  String manageLoadFailed(String error);

  /// No description provided for @manageTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get manageTryAgain;

  /// No description provided for @manageNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get manageNever;

  /// No description provided for @manageNeedsNewerServer.
  ///
  /// In en, this message translates to:
  /// **'{server} doesn\'t have this yet: it needs a newer Periscope Server. Update the server, then Try Again.'**
  String manageNeedsNewerServer(String server);

  /// No description provided for @accountName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get accountName;

  /// No description provided for @accountNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Name'**
  String get accountNameTitle;

  /// No description provided for @accountEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get accountEmail;

  /// No description provided for @accountEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Email'**
  String get accountEmailTitle;

  /// No description provided for @accountEmailBody.
  ///
  /// In en, this message translates to:
  /// **'Used to reset a forgotten password and to match you to a single sign-on account.'**
  String get accountEmailBody;

  /// No description provided for @accountEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email Address'**
  String get accountEmailLabel;

  /// No description provided for @accountPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get accountPassword;

  /// No description provided for @accountPasswordChange.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get accountPasswordChange;

  /// No description provided for @accountPasswordBody.
  ///
  /// In en, this message translates to:
  /// **'Changing it signs you out everywhere else.'**
  String get accountPasswordBody;

  /// No description provided for @accountPasswordCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current Password'**
  String get accountPasswordCurrent;

  /// No description provided for @accountPasswordNew.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get accountPasswordNew;

  /// No description provided for @strengthVeryWeak.
  ///
  /// In en, this message translates to:
  /// **'Very Weak'**
  String get strengthVeryWeak;

  /// No description provided for @strengthWeak.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get strengthWeak;

  /// No description provided for @strengthFair.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get strengthFair;

  /// No description provided for @strengthStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get strengthStrong;

  /// No description provided for @strengthVeryStrong.
  ///
  /// In en, this message translates to:
  /// **'Very Strong'**
  String get strengthVeryStrong;

  /// No description provided for @strengthChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get strengthChecking;

  /// No description provided for @strengthRequired.
  ///
  /// In en, this message translates to:
  /// **'This server asks for Strong or better.'**
  String get strengthRequired;

  /// No description provided for @accountPasswordChanged.
  ///
  /// In en, this message translates to:
  /// **'Password changed. Other devices were signed out.'**
  String get accountPasswordChanged;

  /// No description provided for @accountPasswordNone.
  ///
  /// In en, this message translates to:
  /// **'No password. You sign in with a provider.'**
  String get accountPasswordNone;

  /// No description provided for @accountTwoStep.
  ///
  /// In en, this message translates to:
  /// **'Two-Step Verification'**
  String get accountTwoStep;

  /// No description provided for @accountTwoStepOn.
  ///
  /// In en, this message translates to:
  /// **'{left, plural, =1{On. 1 recovery code left.} other{On. {left} recovery codes left.}}'**
  String accountTwoStepOn(int left);

  /// No description provided for @accountTwoStepOff.
  ///
  /// In en, this message translates to:
  /// **'Off. Ask for a code from an authenticator app when you sign in.'**
  String get accountTwoStepOff;

  /// No description provided for @accountTwoStepSetup.
  ///
  /// In en, this message translates to:
  /// **'Set Up Two-Step Verification'**
  String get accountTwoStepSetup;

  /// No description provided for @accountTwoStepScan.
  ///
  /// In en, this message translates to:
  /// **'Scan this with an authenticator app, or type the key in. Then enter the 6-digit code it shows.'**
  String get accountTwoStepScan;

  /// No description provided for @accountTwoStepKey.
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get accountTwoStepKey;

  /// No description provided for @accountTwoStepConfirm.
  ///
  /// In en, this message translates to:
  /// **'Turn On'**
  String get accountTwoStepConfirm;

  /// No description provided for @accountRecoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery Codes'**
  String get accountRecoveryTitle;

  /// No description provided for @accountRecoveryBody.
  ///
  /// In en, this message translates to:
  /// **'Keep these somewhere safe. Each works once if you lose your authenticator app. They are shown only now.'**
  String get accountRecoveryBody;

  /// No description provided for @accountRecoveryNew.
  ///
  /// In en, this message translates to:
  /// **'New Recovery Codes'**
  String get accountRecoveryNew;

  /// No description provided for @accountRecoveryAsk.
  ///
  /// In en, this message translates to:
  /// **'Enter your password to make new codes. The old ones stop working.'**
  String get accountRecoveryAsk;

  /// No description provided for @accountTurnOffAsk.
  ///
  /// In en, this message translates to:
  /// **'Enter your password to turn off two-step verification.'**
  String get accountTurnOffAsk;

  /// No description provided for @accountPasswordSetTitle.
  ///
  /// In en, this message translates to:
  /// **'Set a Password'**
  String get accountPasswordSetTitle;

  /// No description provided for @accountPasswordSetBody.
  ///
  /// In en, this message translates to:
  /// **'A password lets you sign in here without your provider too. To keep it yours, it can be set within 10 minutes of signing in with your provider.'**
  String get accountPasswordSetBody;

  /// No description provided for @accountPasswordSetAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign In Again with {provider}'**
  String accountPasswordSetAgain(String provider);

  /// No description provided for @accountPasswordSetSave.
  ///
  /// In en, this message translates to:
  /// **'Set Password'**
  String get accountPasswordSetSave;

  /// No description provided for @accountPasswordSetDone.
  ///
  /// In en, this message translates to:
  /// **'Password set.'**
  String get accountPasswordSetDone;

  /// No description provided for @accountPasswordSetOff.
  ///
  /// In en, this message translates to:
  /// **'Password sign-in is turned off on this server, so a password can\'t be used to sign in. An admin can turn it on in Server > Sign-In.'**
  String get accountPasswordSetOff;

  /// No description provided for @accountTwoStepNoPassword.
  ///
  /// In en, this message translates to:
  /// **'Asked for at password sign-in. You sign in with a provider, which asks for its own: set a password to turn this on.'**
  String get accountTwoStepNoPassword;

  /// No description provided for @accountTwoStepOffNoPassword.
  ///
  /// In en, this message translates to:
  /// **'Turn off two-step verification? You sign in with a provider, so it isn\'t asked for.'**
  String get accountTwoStepOffNoPassword;

  /// No description provided for @evPasswordSet.
  ///
  /// In en, this message translates to:
  /// **'{who} set a password'**
  String evPasswordSet(String who);

  /// No description provided for @evResetLinkOnServer.
  ///
  /// In en, this message translates to:
  /// **'A password reset link for {person} was made on the server itself'**
  String evResetLinkOnServer(String person);

  /// No description provided for @evTwoStepResetOnServer.
  ///
  /// In en, this message translates to:
  /// **'Two-step verification for {person} was turned off on the server itself'**
  String evTwoStepResetOnServer(String person);

  /// No description provided for @evPasswordLoginOnServer.
  ///
  /// In en, this message translates to:
  /// **'Password sign-in was turned on again on the server itself'**
  String get evPasswordLoginOnServer;

  /// No description provided for @serverForgotNoEmail.
  ///
  /// In en, this message translates to:
  /// **'This server can\'t send email, so ask an admin for a reset link: they make one from your page in People.'**
  String get serverForgotNoEmail;

  /// No description provided for @serverForgotOwner.
  ///
  /// In en, this message translates to:
  /// **'The only admin? Whoever runs the server can make one on it with: periscope-server reset-password <username>'**
  String get serverForgotOwner;

  /// No description provided for @accountSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign-In Methods'**
  String get accountSignIn;

  /// No description provided for @accountSignInAdd.
  ///
  /// In en, this message translates to:
  /// **'Add {provider}'**
  String accountSignInAdd(String provider);

  /// No description provided for @accountSignInAdded.
  ///
  /// In en, this message translates to:
  /// **'{provider} added.'**
  String accountSignInAdded(String provider);

  /// No description provided for @accountSignInRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed.'**
  String get accountSignInRemoved;

  /// No description provided for @accountSignInRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {provider}?'**
  String accountSignInRemoveTitle(String provider);

  /// No description provided for @accountSignInRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'You won\'t be able to sign in with it any more.'**
  String get accountSignInRemoveBody;

  /// No description provided for @accountDevices.
  ///
  /// In en, this message translates to:
  /// **'Signed-In Devices'**
  String get accountDevices;

  /// No description provided for @accountSectionData.
  ///
  /// In en, this message translates to:
  /// **'Your Data'**
  String get accountSectionData;

  /// No description provided for @accountDevicesBody.
  ///
  /// In en, this message translates to:
  /// **'Everywhere your account is signed in. Ending one signs that device out the next time it\'s used.'**
  String get accountDevicesBody;

  /// No description provided for @accountDeviceOn.
  ///
  /// In en, this message translates to:
  /// **'{client} on {system}'**
  String accountDeviceOn(String client, String system);

  /// No description provided for @accountDeviceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown device'**
  String get accountDeviceUnknown;

  /// No description provided for @accountDeviceThis.
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get accountDeviceThis;

  /// No description provided for @accountDeviceUsed.
  ///
  /// In en, this message translates to:
  /// **'Last used: {when}'**
  String accountDeviceUsed(String when);

  /// No description provided for @accountDeviceUsedFrom.
  ///
  /// In en, this message translates to:
  /// **'Last used: {when}, from {address}'**
  String accountDeviceUsedFrom(String when, String address);

  /// No description provided for @accountDeviceMade.
  ///
  /// In en, this message translates to:
  /// **'Signed in: {when}'**
  String accountDeviceMade(String when);

  /// No description provided for @accountDeviceEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get accountDeviceEnd;

  /// No description provided for @accountDeviceEndAll.
  ///
  /// In en, this message translates to:
  /// **'End All Others'**
  String get accountDeviceEndAll;

  /// No description provided for @accountDeviceEndTitle.
  ///
  /// In en, this message translates to:
  /// **'End This Sign-In?'**
  String get accountDeviceEndTitle;

  /// No description provided for @accountDeviceEndBody.
  ///
  /// In en, this message translates to:
  /// **'{device} is signed out the next time it\'s used, and what it has open ends now: a session to a computer, a web terminal or remote desktop.'**
  String accountDeviceEndBody(String device);

  /// No description provided for @accountDeviceEndAllTitle.
  ///
  /// In en, this message translates to:
  /// **'End All Other Sign-Ins?'**
  String get accountDeviceEndAllTitle;

  /// No description provided for @accountDeviceEndAllBody.
  ///
  /// In en, this message translates to:
  /// **'Every device but this one is signed out the next time it\'s used, and what they have open ends now: sessions to computers, web terminals and remote desktops.'**
  String get accountDeviceEndAllBody;

  /// No description provided for @accountDeviceEnded.
  ///
  /// In en, this message translates to:
  /// **'Signed out {device}.'**
  String accountDeviceEnded(String device);

  /// No description provided for @accountDevicesEnded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 other device signed out.} other{{count} other devices signed out.}}'**
  String accountDevicesEnded(int count);

  /// No description provided for @evDeviceSignedOut.
  ///
  /// In en, this message translates to:
  /// **'{who} signed out {device}'**
  String evDeviceSignedOut(String who, String device);

  /// No description provided for @evDeviceSignedOutAt.
  ///
  /// In en, this message translates to:
  /// **'{who} signed out {device} ({address})'**
  String evDeviceSignedOutAt(String who, String device, String address);

  /// No description provided for @evDevicesSignedOut.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{who} signed out 1 other device} other{{who} signed out {count} other devices}}'**
  String evDevicesSignedOut(String who, int count);

  /// No description provided for @evConnect.
  ///
  /// In en, this message translates to:
  /// **'{from} connected to {pc}'**
  String evConnect(String from, String pc);

  /// No description provided for @evConnectRelay.
  ///
  /// In en, this message translates to:
  /// **'{from} connected to {pc}, through the server'**
  String evConnectRelay(String from, String pc);

  /// No description provided for @evConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'{from} couldn\'t connect to {pc}: {reason}'**
  String evConnectFailed(String from, String pc, String reason);

  /// No description provided for @evSessionStart.
  ///
  /// In en, this message translates to:
  /// **'{pc} in use by {viewer}'**
  String evSessionStart(String pc, String viewer);

  /// No description provided for @evSessionEnd.
  ///
  /// In en, this message translates to:
  /// **'{viewer} stopped using {pc}, after {time}'**
  String evSessionEnd(String viewer, String pc, String time);

  /// No description provided for @evSignIn.
  ///
  /// In en, this message translates to:
  /// **'{who} signed in{extra}'**
  String evSignIn(String who, String extra);

  /// No description provided for @evSignInWith.
  ///
  /// In en, this message translates to:
  /// **' with {sso}'**
  String evSignInWith(String sso);

  /// No description provided for @evSignInApp.
  ///
  /// In en, this message translates to:
  /// **' from the app'**
  String get evSignInApp;

  /// No description provided for @evSignInRecovery.
  ///
  /// In en, this message translates to:
  /// **' with a recovery code'**
  String get evSignInRecovery;

  /// No description provided for @evSignInNew.
  ///
  /// In en, this message translates to:
  /// **', a new person'**
  String get evSignInNew;

  /// No description provided for @evSignInEmail.
  ///
  /// In en, this message translates to:
  /// **', found by email'**
  String get evSignInEmail;

  /// No description provided for @evSignInFailedSso.
  ///
  /// In en, this message translates to:
  /// **'{sso} sign-in for “{username}” wasn\'t let in: nobody here is linked to it'**
  String evSignInFailedSso(String sso, String username);

  /// No description provided for @evWrongCode.
  ///
  /// In en, this message translates to:
  /// **'Wrong two-step code for “{username}”'**
  String evWrongCode(String username);

  /// No description provided for @evWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Wrong password for “{username}”'**
  String evWrongPassword(String username);

  /// No description provided for @evTwoStepOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on two-step verification'**
  String evTwoStepOn(String who);

  /// No description provided for @evTwoStepOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off two-step verification'**
  String evTwoStepOff(String who);

  /// No description provided for @evTwoStepReset.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off two-step verification for {person}'**
  String evTwoStepReset(String who, String person);

  /// No description provided for @evRecoveryCodes.
  ///
  /// In en, this message translates to:
  /// **'{who} made new recovery codes'**
  String evRecoveryCodes(String who);

  /// No description provided for @evSignOut.
  ///
  /// In en, this message translates to:
  /// **'{who} signed out'**
  String evSignOut(String who);

  /// No description provided for @evPasswordChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} changed their password'**
  String evPasswordChanged(String who);

  /// No description provided for @evPasswordReset.
  ///
  /// In en, this message translates to:
  /// **'{who} set a new password with a reset link'**
  String evPasswordReset(String who);

  /// No description provided for @evResetLinkMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made a password reset link for {person}'**
  String evResetLinkMade(String who, String person);

  /// No description provided for @evDeviceLeft.
  ///
  /// In en, this message translates to:
  /// **'{pc} uninstalled Periscope Agent, and left'**
  String evDeviceLeft(String pc);

  /// No description provided for @evDeviceKept.
  ///
  /// In en, this message translates to:
  /// **'{pc} kept Periscope Agent after being helped, for {who}'**
  String evDeviceKept(String pc, String who);

  /// No description provided for @evDeviceAdded.
  ///
  /// In en, this message translates to:
  /// **'{pc} joined, for {who}{extra}'**
  String evDeviceAdded(String pc, String who, String extra);

  /// No description provided for @evInGroup.
  ///
  /// In en, this message translates to:
  /// **', in {group}'**
  String evInGroup(String group);

  /// No description provided for @evWithKey.
  ///
  /// In en, this message translates to:
  /// **', with the deploy key “{key}”'**
  String evWithKey(String key);

  /// No description provided for @evDeployKeyMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made the deploy key “{name}”{extra}'**
  String evDeployKeyMade(String who, String name, String extra);

  /// No description provided for @evForGroup.
  ///
  /// In en, this message translates to:
  /// **' for {group}'**
  String evForGroup(String group);

  /// No description provided for @evDeployKeyRevoked.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off the deploy key “{name}”'**
  String evDeployKeyRevoked(String who, String name);

  /// No description provided for @evAgentUpdate.
  ///
  /// In en, this message translates to:
  /// **'{who} told {pc} to update its agent'**
  String evAgentUpdate(String who, String pc);

  /// No description provided for @evRejoined.
  ///
  /// In en, this message translates to:
  /// **'{pc} joined again, for {who}'**
  String evRejoined(String pc, String who);

  /// No description provided for @evRemoved.
  ///
  /// In en, this message translates to:
  /// **'{who} removed {pc}{extra}'**
  String evRemoved(String who, String pc, String extra);

  /// No description provided for @evUninstalling.
  ///
  /// In en, this message translates to:
  /// **', uninstalling its agent'**
  String get evUninstalling;

  /// No description provided for @evChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} changed {pc}: {what}'**
  String evChanged(String who, String pc, String what);

  /// No description provided for @evChgName.
  ///
  /// In en, this message translates to:
  /// **'named it “{name}”'**
  String evChgName(String name);

  /// No description provided for @evChgGroup.
  ///
  /// In en, this message translates to:
  /// **'put it in {group}'**
  String evChgGroup(String group);

  /// No description provided for @evChgAsk.
  ///
  /// In en, this message translates to:
  /// **'set it to ask every time'**
  String get evChgAsk;

  /// No description provided for @evChgNow.
  ///
  /// In en, this message translates to:
  /// **'set it to connect right away'**
  String get evChgNow;

  /// No description provided for @evChgNotes.
  ///
  /// In en, this message translates to:
  /// **'changed its notes'**
  String get evChgNotes;

  /// No description provided for @evChgTags.
  ///
  /// In en, this message translates to:
  /// **'tagged it {tags}'**
  String evChgTags(String tags);

  /// No description provided for @evChgNoTags.
  ///
  /// In en, this message translates to:
  /// **'took off its tags'**
  String get evChgNoTags;

  /// No description provided for @evChgNone.
  ///
  /// In en, this message translates to:
  /// **'no change'**
  String get evChgNone;

  /// No description provided for @evSsoAdded.
  ///
  /// In en, this message translates to:
  /// **'{who} added {sso} as a way to sign in'**
  String evSsoAdded(String who, String sso);

  /// No description provided for @evSsoChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} changed the {sso} sign-in'**
  String evSsoChanged(String who, String sso);

  /// No description provided for @evSsoRemoved.
  ///
  /// In en, this message translates to:
  /// **'{who} removed the {sso} sign-in'**
  String evSsoRemoved(String who, String sso);

  /// No description provided for @evSsoLinked.
  ///
  /// In en, this message translates to:
  /// **'{who} added {sso} to their sign-ins'**
  String evSsoLinked(String who, String sso);

  /// No description provided for @evSsoUnlinked.
  ///
  /// In en, this message translates to:
  /// **'{who} took a provider off their sign-ins'**
  String evSsoUnlinked(String who);

  /// No description provided for @evPasswordLoginOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off password sign-in'**
  String evPasswordLoginOff(String who);

  /// No description provided for @evPasswordLoginOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned password sign-in back on'**
  String evPasswordLoginOn(String who);

  /// No description provided for @evEmailChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} changed the email settings'**
  String evEmailChanged(String who);

  /// No description provided for @evEmailTest.
  ///
  /// In en, this message translates to:
  /// **'{who} sent a test email'**
  String evEmailTest(String who);

  /// No description provided for @evAddressChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} changed their email address to {email}'**
  String evAddressChanged(String who, String email);

  /// No description provided for @evAddressRemoved.
  ///
  /// In en, this message translates to:
  /// **'{who} removed their email address'**
  String evAddressRemoved(String who);

  /// No description provided for @evResetEmailed.
  ///
  /// In en, this message translates to:
  /// **'{who} asked for a password reset link by email'**
  String evResetEmailed(String who);

  /// No description provided for @evWake.
  ///
  /// In en, this message translates to:
  /// **'{who} woke {pc}{extra}'**
  String evWake(String who, String pc, String extra);

  /// No description provided for @evWakeRelayed.
  ///
  /// In en, this message translates to:
  /// **', through a computer on its network'**
  String get evWakeRelayed;

  /// No description provided for @evWakeDirect.
  ///
  /// In en, this message translates to:
  /// **', from the server'**
  String get evWakeDirect;

  /// No description provided for @evWakeUnicast.
  ///
  /// In en, this message translates to:
  /// **', straight to its address'**
  String get evWakeUnicast;

  /// No description provided for @evWakeAcross.
  ///
  /// In en, this message translates to:
  /// **', to its network and straight to its address'**
  String get evWakeAcross;

  /// No description provided for @evWakeThrough.
  ///
  /// In en, this message translates to:
  /// **', through {via}'**
  String evWakeThrough(String via);

  /// No description provided for @evWakeThroughFailed.
  ///
  /// In en, this message translates to:
  /// **', through {via}, but it couldn\'t send it'**
  String evWakeThroughFailed(String via);

  /// No description provided for @evWakeNotSent.
  ///
  /// In en, this message translates to:
  /// **', but nothing on its network could send it'**
  String get evWakeNotSent;

  /// No description provided for @evDiagOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on detailed logging on {pc}, for an hour'**
  String evDiagOn(String who, String pc);

  /// No description provided for @evDiagKeep.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on detailed logging on {pc}, until turned off'**
  String evDiagKeep(String who, String pc);

  /// No description provided for @evDiagOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off detailed logging on {pc}'**
  String evDiagOff(String who, String pc);

  /// No description provided for @evLogs.
  ///
  /// In en, this message translates to:
  /// **'{who} fetched the log of {pc}'**
  String evLogs(String who, String pc);

  /// No description provided for @evShared.
  ///
  /// In en, this message translates to:
  /// **'{who} shared {pc} with {people}{extra}'**
  String evShared(String who, String pc, String people, String extra);

  /// No description provided for @evSharedLimited.
  ///
  /// In en, this message translates to:
  /// **' ({people} with limits)'**
  String evSharedLimited(String people);

  /// No description provided for @evUnshared.
  ///
  /// In en, this message translates to:
  /// **'{who} stopped sharing {pc}'**
  String evUnshared(String who, String pc);

  /// No description provided for @evInstallLink.
  ///
  /// In en, this message translates to:
  /// **'{who} made an install link{extra}'**
  String evInstallLink(String who, String extra);

  /// No description provided for @evPolicy.
  ///
  /// In en, this message translates to:
  /// **'{who} set the password policy to {policy}'**
  String evPolicy(String who, String policy);

  /// No description provided for @evPolicyStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get evPolicyStrong;

  /// No description provided for @evPolicyStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get evPolicyStandard;

  /// No description provided for @evServerNamed.
  ///
  /// In en, this message translates to:
  /// **'{who} named this server “{name}”'**
  String evServerNamed(String who, String name);

  /// No description provided for @evServerUnnamed.
  ///
  /// In en, this message translates to:
  /// **'{who} took this server\'s name off'**
  String evServerUnnamed(String who);

  /// No description provided for @evHelpLink.
  ///
  /// In en, this message translates to:
  /// **'{who} made a help link'**
  String evHelpLink(String who);

  /// No description provided for @evHelpLinkCanceled.
  ///
  /// In en, this message translates to:
  /// **'{who} canceled a help code'**
  String evHelpLinkCanceled(String who);

  /// No description provided for @evHelpStarted.
  ///
  /// In en, this message translates to:
  /// **'{pc} is ready for {who} to help{extra}'**
  String evHelpStarted(String pc, String who, String extra);

  /// No description provided for @evHelpSystem.
  ///
  /// In en, this message translates to:
  /// **' ({system})'**
  String evHelpSystem(String system);

  /// No description provided for @evHelpEnded.
  ///
  /// In en, this message translates to:
  /// **'The help session with {pc} ended, after {time}'**
  String evHelpEnded(String pc, String time);

  /// No description provided for @evSetup.
  ///
  /// In en, this message translates to:
  /// **'{who} set up this server'**
  String evSetup(String who);

  /// No description provided for @evInviteMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made an invite for {role}'**
  String evInviteMade(String who, String role);

  /// No description provided for @evInviteCanceled.
  ///
  /// In en, this message translates to:
  /// **'{who} canceled an invite'**
  String evInviteCanceled(String who);

  /// No description provided for @evJoined.
  ///
  /// In en, this message translates to:
  /// **'{who} joined, as {role}'**
  String evJoined(String who, String role);

  /// No description provided for @evPersonRemoved.
  ///
  /// In en, this message translates to:
  /// **'{who} removed {person}{extra}'**
  String evPersonRemoved(String who, String person, String extra);

  /// No description provided for @evMovedOne.
  ///
  /// In en, this message translates to:
  /// **'; their computer is {who}\'s now'**
  String evMovedOne(String who);

  /// No description provided for @evMovedMany.
  ///
  /// In en, this message translates to:
  /// **'; their {count} computers are {who}\'s now'**
  String evMovedMany(int count, String who);

  /// No description provided for @evRoleChanged.
  ///
  /// In en, this message translates to:
  /// **'{who} made {person} {role}'**
  String evRoleChanged(String who, String person, String role);

  /// No description provided for @evRenamed.
  ///
  /// In en, this message translates to:
  /// **'{who} is {name} now'**
  String evRenamed(String who, String name);

  /// No description provided for @evOther.
  ///
  /// In en, this message translates to:
  /// **'{who}: {kind}'**
  String evOther(String who, String kind);

  /// No description provided for @evSomeone.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get evSomeone;

  /// No description provided for @evAComputer.
  ///
  /// In en, this message translates to:
  /// **'a computer'**
  String get evAComputer;

  /// No description provided for @evRoleAdmin.
  ///
  /// In en, this message translates to:
  /// **'an admin'**
  String get evRoleAdmin;

  /// No description provided for @evRoleMember.
  ///
  /// In en, this message translates to:
  /// **'a member'**
  String get evRoleMember;

  /// No description provided for @evSeconds.
  ///
  /// In en, this message translates to:
  /// **'{n} s'**
  String evSeconds(int n);

  /// No description provided for @evMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n} min'**
  String evMinutes(int n);

  /// No description provided for @evHours.
  ///
  /// In en, this message translates to:
  /// **'{h} h'**
  String evHours(int h);

  /// No description provided for @evHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{h} h {m} min'**
  String evHoursMinutes(int h, int m);

  /// No description provided for @computersSearch.
  ///
  /// In en, this message translates to:
  /// **'Search computers, tags, people'**
  String get computersSearch;

  /// No description provided for @computersNone.
  ///
  /// In en, this message translates to:
  /// **'No computers yet'**
  String get computersNone;

  /// No description provided for @computersNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No Computers Match'**
  String get computersNoMatch;

  /// No description provided for @computersAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Computer'**
  String get computersAdd;

  /// No description provided for @computerOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get computerOnline;

  /// No description provided for @computerOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get computerOffline;

  /// No description provided for @computerInUse.
  ///
  /// In en, this message translates to:
  /// **'In Use by {who}'**
  String computerInUse(String who);

  /// A computer that's off, on its page: Asleep or Offline, then how long ago it was last on (16 min ago, yesterday, Oct 5).
  ///
  /// In en, this message translates to:
  /// **'{status}, last seen {when}'**
  String computerStatusSeen(String status, String when);

  /// No description provided for @computerAbout.
  ///
  /// In en, this message translates to:
  /// **'About This Computer'**
  String get computerAbout;

  /// No description provided for @computerNotKnown.
  ///
  /// In en, this message translates to:
  /// **'Not known yet'**
  String get computerNotKnown;

  /// No description provided for @deviceComputerName.
  ///
  /// In en, this message translates to:
  /// **'Computer Name'**
  String get deviceComputerName;

  /// No description provided for @deviceArchitecture.
  ///
  /// In en, this message translates to:
  /// **'Architecture'**
  String get deviceArchitecture;

  /// No description provided for @deviceConnectsFrom.
  ///
  /// In en, this message translates to:
  /// **'Connects From'**
  String get deviceConnectsFrom;

  /// No description provided for @deviceLastSeen.
  ///
  /// In en, this message translates to:
  /// **'Last Seen'**
  String get deviceLastSeen;

  /// No description provided for @computerNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get computerNow;

  /// No description provided for @deviceAccessAskBody.
  ///
  /// In en, this message translates to:
  /// **'Someone at the computer lets each connection in.'**
  String get deviceAccessAskBody;

  /// No description provided for @deviceAccessNowBody.
  ///
  /// In en, this message translates to:
  /// **'Nobody needs to be there.'**
  String get deviceAccessNowBody;

  /// No description provided for @computerRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove This Computer'**
  String get computerRemoveTitle;

  /// No description provided for @computerEndHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'End This Help Session'**
  String get computerEndHelpTitle;

  /// No description provided for @computerEndHelpBody.
  ///
  /// In en, this message translates to:
  /// **'It goes from the list, and nobody can connect to it again.'**
  String get computerEndHelpBody;

  /// No description provided for @computerEndHelpAsk.
  ///
  /// In en, this message translates to:
  /// **'End the Help Session with {name}?'**
  String computerEndHelpAsk(String name);

  /// No description provided for @computerEndHelpAskBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re disconnected, and Periscope closes on their computer. They\'d need a new help link to get help again.'**
  String get computerEndHelpAskBody;

  /// No description provided for @computerHelpSession.
  ///
  /// In en, this message translates to:
  /// **'Help Session'**
  String get computerHelpSession;

  /// No description provided for @computersSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String computersSelected(int count);

  /// No description provided for @computersClearSelection.
  ///
  /// In en, this message translates to:
  /// **'Clear Selection'**
  String get computersClearSelection;

  /// No description provided for @bulkWake.
  ///
  /// In en, this message translates to:
  /// **'Wake'**
  String get bulkWake;

  /// No description provided for @bulkMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get bulkMove;

  /// No description provided for @bulkTag.
  ///
  /// In en, this message translates to:
  /// **'Add Tag'**
  String get bulkTag;

  /// No description provided for @bulkUntag.
  ///
  /// In en, this message translates to:
  /// **'Remove Tag'**
  String get bulkUntag;

  /// No description provided for @bulkUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update Agent'**
  String get bulkUpdate;

  /// No description provided for @bulkRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get bulkRemove;

  /// No description provided for @bulkTagTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a Tag'**
  String get bulkTagTitle;

  /// No description provided for @bulkUntagTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove a Tag'**
  String get bulkUntagTitle;

  /// No description provided for @bulkRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 Computer?} other{Remove {count} Computers?}}'**
  String bulkRemoveTitle(int count);

  /// No description provided for @bulkRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'They leave the server and everyone they\'re shared with. Their agents stop connecting.'**
  String get bulkRemoveBody;

  /// No description provided for @bulkUninstall.
  ///
  /// In en, this message translates to:
  /// **'Also uninstall Periscope Agent from them'**
  String get bulkUninstall;

  /// No description provided for @bulkResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Done: {ok} of {total}. {failed} failed.'**
  String bulkResultTitle(int ok, int total, int failed);

  /// No description provided for @bulkAllDone.
  ///
  /// In en, this message translates to:
  /// **'Done: {count} of {count}.'**
  String bulkAllDone(int count);

  /// No description provided for @bulkMovePickedTitle.
  ///
  /// In en, this message translates to:
  /// **'Move {what} to a Group'**
  String bulkMovePickedTitle(String what);

  /// No description provided for @bulkMovedTo.
  ///
  /// In en, this message translates to:
  /// **'Moved to {group}.'**
  String bulkMovedTo(String group);

  /// No description provided for @bulkMovedOut.
  ///
  /// In en, this message translates to:
  /// **'Moved out of their group.'**
  String get bulkMovedOut;

  /// No description provided for @bulkDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get bulkDelete;

  /// No description provided for @bulkDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {what}?'**
  String bulkDeleteTitle(String what);

  /// No description provided for @bulkDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Their trusted keys, notes and tags go with them. This can\'t be undone.'**
  String get bulkDeleteBody;

  /// No description provided for @bulkDeleteBodySynced.
  ///
  /// In en, this message translates to:
  /// **'Their trusted keys, notes and tags go with them, and they\'re deleted from the Periscope app too, the next time it syncs. This can\'t be undone.'**
  String get bulkDeleteBodySynced;

  /// No description provided for @bulkDeleteBodyApp.
  ///
  /// In en, this message translates to:
  /// **'Their saved passwords, previews and port forwards go with them, and they\'re deleted from the web console too. This can\'t be undone.'**
  String get bulkDeleteBodyApp;

  /// No description provided for @bulkDeleteBodyLocal.
  ///
  /// In en, this message translates to:
  /// **'Their saved passwords, previews and port forwards go with them. This can\'t be undone.'**
  String get bulkDeleteBodyLocal;

  /// No description provided for @bulkMixedRemove.
  ///
  /// In en, this message translates to:
  /// **'Select only computers, or only hosts, to remove them.'**
  String get bulkMixedRemove;

  /// No description provided for @bulkAndMore.
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String bulkAndMore(int count);

  /// No description provided for @pickedComputers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Computer} other{{count} Computers}}'**
  String pickedComputers(int count);

  /// No description provided for @pickedHosts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Host} other{{count} Hosts}}'**
  String pickedHosts(int count);

  /// No description provided for @pickedBoth.
  ///
  /// In en, this message translates to:
  /// **'{computers} and {hosts}'**
  String pickedBoth(String computers, String hosts);

  /// No description provided for @hostsSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced Hosts'**
  String get hostsSynced;

  /// No description provided for @hostsSyncedBody.
  ///
  /// In en, this message translates to:
  /// **'Your saved hosts are kept in step with the Periscope app (last synced {when}), so changes made here go back to it. Change this in the app, under Account > Synced Connections.'**
  String hostsSyncedBody(String when);

  /// No description provided for @hostsSyncedBodyApp.
  ///
  /// In en, this message translates to:
  /// **'Hosts with the sync mark are kept in step with the web console on {server}, so changes made there come back here. Change this in Account > Synced Connections.'**
  String hostsSyncedBodyApp(String server);

  /// No description provided for @hostSyncedTip.
  ///
  /// In en, this message translates to:
  /// **'Kept in step with the Periscope app'**
  String get hostSyncedTip;

  /// No description provided for @hostSyncedTipApp.
  ///
  /// In en, this message translates to:
  /// **'Kept in step with the web console'**
  String get hostSyncedTipApp;

  /// No description provided for @hostsMoveAll.
  ///
  /// In en, this message translates to:
  /// **'Move All to a Group'**
  String get hostsMoveAll;

  /// No description provided for @addComputerBody.
  ///
  /// In en, this message translates to:
  /// **'Run the command on the computer, and it joins your list.'**
  String get addComputerBody;

  /// No description provided for @addComputerGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get addComputerGroup;

  /// No description provided for @addComputerMake.
  ///
  /// In en, this message translates to:
  /// **'Make Link'**
  String get addComputerMake;

  /// No description provided for @installWindows.
  ///
  /// In en, this message translates to:
  /// **'Windows'**
  String get installWindows;

  /// No description provided for @installLinux.
  ///
  /// In en, this message translates to:
  /// **'Linux'**
  String get installLinux;

  /// No description provided for @installComputer.
  ///
  /// In en, this message translates to:
  /// **'Whole Computer'**
  String get installComputer;

  /// No description provided for @installMe.
  ///
  /// In en, this message translates to:
  /// **'Just Me'**
  String get installMe;

  /// No description provided for @installRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended.'**
  String get installRecommended;

  /// No description provided for @installCommand.
  ///
  /// In en, this message translates to:
  /// **'Install Command'**
  String get installCommand;

  /// No description provided for @installWindowsComputer.
  ///
  /// In en, this message translates to:
  /// **'From startup, at the sign-in and lock screens and admin prompts. Windows asks for an administrator’s approval once; without it, it installs for you only.'**
  String get installWindowsComputer;

  /// No description provided for @installWindowsMe.
  ///
  /// In en, this message translates to:
  /// **'Only while you’re signed in, with no sign-in screen, lock screen or admin prompts. No administrator needed; upgrade it later from its page.'**
  String get installWindowsMe;

  /// No description provided for @installLinuxComputer.
  ///
  /// In en, this message translates to:
  /// **'From startup, at the sign-in screen and for every account. Asks for your password (sudo). The clipboard isn\'t shared this way, and Wayland is read from the graphics card.'**
  String get installLinuxComputer;

  /// No description provided for @installLinuxMe.
  ///
  /// In en, this message translates to:
  /// **'Starts with your desktop and shares it (your desktop asks once). No sign-in or lock screen; upgrade later at the computer.'**
  String get installLinuxMe;

  /// No description provided for @installWhereWindows.
  ///
  /// In en, this message translates to:
  /// **'Paste it into Windows PowerShell.'**
  String get installWhereWindows;

  /// No description provided for @installWhereLinux.
  ///
  /// In en, this message translates to:
  /// **'Paste it into a terminal.'**
  String get installWhereLinux;

  /// No description provided for @addComputerLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get addComputerLink;

  /// No description provided for @addComputerWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for it to join…'**
  String get addComputerWaiting;

  /// No description provided for @addComputerJoined.
  ///
  /// In en, this message translates to:
  /// **'{name} joined.'**
  String addComputerJoined(String name);

  /// No description provided for @addComputerExpires.
  ///
  /// In en, this message translates to:
  /// **'The link works for 24 hours.'**
  String get addComputerExpires;

  /// No description provided for @addComputerExpired.
  ///
  /// In en, this message translates to:
  /// **'This link has expired. Make a new one to add a computer.'**
  String get addComputerExpired;

  /// No description provided for @addComputerMakeNew.
  ///
  /// In en, this message translates to:
  /// **'Make a New Link'**
  String get addComputerMakeNew;

  /// No description provided for @deviceName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get deviceName;

  /// No description provided for @deviceNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Computer Name'**
  String get deviceNameTitle;

  /// No description provided for @deviceGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get deviceGroup;

  /// No description provided for @deviceGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get deviceGroupTitle;

  /// No description provided for @deviceTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get deviceTags;

  /// No description provided for @deviceTagsNone.
  ///
  /// In en, this message translates to:
  /// **'No tags'**
  String get deviceTagsNone;

  /// No description provided for @deviceTagAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a Tag'**
  String get deviceTagAdd;

  /// No description provided for @deviceTagHint.
  ///
  /// In en, this message translates to:
  /// **'office, laptop'**
  String get deviceTagHint;

  /// No description provided for @deviceTagLabel.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get deviceTagLabel;

  /// No description provided for @deviceConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get deviceConnecting;

  /// No description provided for @deviceAccessNow.
  ///
  /// In en, this message translates to:
  /// **'Connect Right Away'**
  String get deviceAccessNow;

  /// No description provided for @deviceAccessAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask Every Time'**
  String get deviceAccessAsk;

  /// No description provided for @deviceConnectionNotices.
  ///
  /// In en, this message translates to:
  /// **'Connection Notices'**
  String get deviceConnectionNotices;

  /// No description provided for @deviceConnectionNoticesOn.
  ///
  /// In en, this message translates to:
  /// **'Whoever\'s at the computer gets a notification when someone connects and leaves.'**
  String get deviceConnectionNoticesOn;

  /// No description provided for @deviceConnectionNoticesOff.
  ///
  /// In en, this message translates to:
  /// **'No notification. Its tray icon still shows who\'s connected.'**
  String get deviceConnectionNoticesOff;

  /// No description provided for @deviceConnectionNoticesOffline.
  ///
  /// In en, this message translates to:
  /// **'It can be changed when it\'s online.'**
  String get deviceConnectionNoticesOffline;

  /// No description provided for @evConnectionNoticesOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on connection notices on {pc}'**
  String evConnectionNoticesOn(String who, String pc);

  /// No description provided for @evConnectionNoticesOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off connection notices on {pc}'**
  String evConnectionNoticesOff(String who, String pc);

  /// No description provided for @deviceNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get deviceNotes;

  /// No description provided for @deviceNotesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Notes'**
  String get deviceNotesEdit;

  /// No description provided for @deviceNotesNone.
  ///
  /// In en, this message translates to:
  /// **'Where it is, what it\'s for, what to know before connecting.'**
  String get deviceNotesNone;

  /// No description provided for @deviceSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get deviceSystem;

  /// No description provided for @deviceKernel.
  ///
  /// In en, this message translates to:
  /// **'Kernel'**
  String get deviceKernel;

  /// No description provided for @deviceDesktop.
  ///
  /// In en, this message translates to:
  /// **'Desktop'**
  String get deviceDesktop;

  /// No description provided for @deviceGraphics.
  ///
  /// In en, this message translates to:
  /// **'Graphics'**
  String get deviceGraphics;

  /// No description provided for @deviceModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get deviceModel;

  /// No description provided for @deviceProcessor.
  ///
  /// In en, this message translates to:
  /// **'Processor'**
  String get deviceProcessor;

  /// No description provided for @deviceCores.
  ///
  /// In en, this message translates to:
  /// **'{count} cores'**
  String deviceCores(int count);

  /// No description provided for @deviceMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get deviceMemory;

  /// No description provided for @deviceMemoryUsed.
  ///
  /// In en, this message translates to:
  /// **'{free} free of {total}'**
  String deviceMemoryUsed(String free, String total);

  /// No description provided for @deviceDiskSystem.
  ///
  /// In en, this message translates to:
  /// **'System Disk'**
  String get deviceDiskSystem;

  /// No description provided for @deviceDiskHome.
  ///
  /// In en, this message translates to:
  /// **'Home Disk'**
  String get deviceDiskHome;

  /// No description provided for @deviceUptime.
  ///
  /// In en, this message translates to:
  /// **'Up For'**
  String get deviceUptime;

  /// No description provided for @deviceSignedInUser.
  ///
  /// In en, this message translates to:
  /// **'Signed In'**
  String get deviceSignedInUser;

  /// No description provided for @deviceBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery'**
  String get deviceBattery;

  /// No description provided for @deviceBatteryCharging.
  ///
  /// In en, this message translates to:
  /// **'{level}%, charging'**
  String deviceBatteryCharging(String level);

  /// No description provided for @deviceBatteryLevel.
  ///
  /// In en, this message translates to:
  /// **'{level}%'**
  String deviceBatteryLevel(String level);

  /// No description provided for @computerSectionSoftware.
  ///
  /// In en, this message translates to:
  /// **'Software'**
  String get computerSectionSoftware;

  /// No description provided for @computerSectionHardware.
  ///
  /// In en, this message translates to:
  /// **'Hardware'**
  String get computerSectionHardware;

  /// No description provided for @computerSectionStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get computerSectionStorage;

  /// No description provided for @computerSectionNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get computerSectionNetwork;

  /// No description provided for @computerSectionStreaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming'**
  String get computerSectionStreaming;

  /// No description provided for @deviceBuild.
  ///
  /// In en, this message translates to:
  /// **'Build'**
  String get deviceBuild;

  /// No description provided for @deviceSignedInNobody.
  ///
  /// In en, this message translates to:
  /// **'No One'**
  String get deviceSignedInNobody;

  /// No description provided for @deviceVideoEncoder.
  ///
  /// In en, this message translates to:
  /// **'Video Encoder'**
  String get deviceVideoEncoder;

  /// No description provided for @deviceEncoderHardware.
  ///
  /// In en, this message translates to:
  /// **'{codecs} on the graphics card ({via})'**
  String deviceEncoderHardware(String codecs, String via);

  /// No description provided for @deviceEncoderSoftware.
  ///
  /// In en, this message translates to:
  /// **'{codecs} in software ({via})'**
  String deviceEncoderSoftware(String codecs, String via);

  /// No description provided for @devicePublicAddress.
  ///
  /// In en, this message translates to:
  /// **'Public Address'**
  String get devicePublicAddress;

  /// No description provided for @deviceDiskSystemBadge.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get deviceDiskSystemBadge;

  /// No description provided for @deviceNetWired.
  ///
  /// In en, this message translates to:
  /// **'Wired'**
  String get deviceNetWired;

  /// No description provided for @deviceNetWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi'**
  String get deviceNetWifi;

  /// No description provided for @deviceNetVpn.
  ///
  /// In en, this message translates to:
  /// **'VPN'**
  String get deviceNetVpn;

  /// No description provided for @deviceNetVirtual.
  ///
  /// In en, this message translates to:
  /// **'Virtual'**
  String get deviceNetVirtual;

  /// No description provided for @deviceUptimeDays.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}, {hours} h'**
  String deviceUptimeDays(int days, int hours);

  /// No description provided for @deviceUptimeHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String deviceUptimeHours(int hours, int minutes);

  /// No description provided for @deviceUptimeMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String deviceUptimeMinutes(int minutes);

  /// No description provided for @deviceResponseTime.
  ///
  /// In en, this message translates to:
  /// **'Response Time'**
  String get deviceResponseTime;

  /// No description provided for @deviceResponseMs.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String deviceResponseMs(String ms);

  /// No description provided for @deviceResponseNone.
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get deviceResponseNone;

  /// No description provided for @deviceResponseHint.
  ///
  /// In en, this message translates to:
  /// **'How long it takes to answer the server, the last hour'**
  String get deviceResponseHint;

  /// No description provided for @pingAction.
  ///
  /// In en, this message translates to:
  /// **'Ping'**
  String get pingAction;

  /// No description provided for @pingTitle.
  ///
  /// In en, this message translates to:
  /// **'Ping {name}'**
  String pingTitle(String name);

  /// No description provided for @pingBody.
  ///
  /// In en, this message translates to:
  /// **'Ten pings through its connection to the server, a moment apart.'**
  String get pingBody;

  /// No description provided for @pingRunning.
  ///
  /// In en, this message translates to:
  /// **'Pinging'**
  String get pingRunning;

  /// No description provided for @pingSummary.
  ///
  /// In en, this message translates to:
  /// **'Lowest {low}, average {average}, highest {high}'**
  String pingSummary(String low, String average, String high);

  /// No description provided for @pingLost.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{None lost} other{{count} of {total} lost}}'**
  String pingLost(int count, int total);

  /// No description provided for @pingNoAnswers.
  ///
  /// In en, this message translates to:
  /// **'None of them were answered.'**
  String get pingNoAnswers;

  /// No description provided for @pingAgain.
  ///
  /// In en, this message translates to:
  /// **'Ping Again'**
  String get pingAgain;

  /// No description provided for @deviceResponseOffline.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get deviceResponseOffline;

  /// No description provided for @probeAction.
  ///
  /// In en, this message translates to:
  /// **'Check From the Network'**
  String get probeAction;

  /// No description provided for @probeTitle.
  ///
  /// In en, this message translates to:
  /// **'Check {name} From Its Network'**
  String probeTitle(String name);

  /// No description provided for @probeBody.
  ///
  /// In en, this message translates to:
  /// **'Something on its network pings its address ({address}): its Wake Through, one of your computers there, or your Wake Router.'**
  String probeBody(String address);

  /// No description provided for @probeRunning.
  ///
  /// In en, this message translates to:
  /// **'Checking'**
  String get probeRunning;

  /// No description provided for @probeAnswered.
  ///
  /// In en, this message translates to:
  /// **'{via} reached it at {address}.'**
  String probeAnswered(String via, String address);

  /// No description provided for @probeAnsweredHint.
  ///
  /// In en, this message translates to:
  /// **'It\'s on, but its agent isn\'t connected to the server. Restart the agent, or check the computer\'s network.'**
  String get probeAnsweredHint;

  /// No description provided for @probeSilent.
  ///
  /// In en, this message translates to:
  /// **'{via} got no answer from {address}.'**
  String probeSilent(String via, String address);

  /// No description provided for @probeSilentHint.
  ///
  /// In en, this message translates to:
  /// **'It\'s asleep, turned off, or not at that address any more.'**
  String get probeSilentHint;

  /// No description provided for @probeSignInNote.
  ///
  /// In en, this message translates to:
  /// **'{via} checks it from its own network. Sign in to it; this isn\'t saved.'**
  String probeSignInNote(String via);

  /// No description provided for @probeCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get probeCheck;

  /// No description provided for @probeTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust and Check'**
  String get probeTrust;

  /// No description provided for @probeAgain.
  ///
  /// In en, this message translates to:
  /// **'Check Again'**
  String get probeAgain;

  /// No description provided for @accountPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get accountPhoto;

  /// No description provided for @accountPhotoBody.
  ///
  /// In en, this message translates to:
  /// **'Shown beside your name to everyone here, in the app and the web console.'**
  String get accountPhotoBody;

  /// No description provided for @accountChangePhoto.
  ///
  /// In en, this message translates to:
  /// **'Change Photo'**
  String get accountChangePhoto;

  /// No description provided for @accountRemovePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove Photo'**
  String get accountRemovePhoto;

  /// No description provided for @accountPhotoSaved.
  ///
  /// In en, this message translates to:
  /// **'Photo saved.'**
  String get accountPhotoSaved;

  /// No description provided for @accountPhotoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Photo removed.'**
  String get accountPhotoRemoved;

  /// No description provided for @accountPhotoUnreadable.
  ///
  /// In en, this message translates to:
  /// **'That file isn\'t a picture this can read.'**
  String get accountPhotoUnreadable;

  /// No description provided for @accountPhotoFileType.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get accountPhotoFileType;

  /// No description provided for @probeSignInFirst.
  ///
  /// In en, this message translates to:
  /// **'Sign in to check it.'**
  String get probeSignInFirst;

  /// No description provided for @probeRouterNoPing.
  ///
  /// In en, this message translates to:
  /// **'{router} couldn\'t run ping.'**
  String probeRouterNoPing(String router);

  /// No description provided for @probeRouterNotHere.
  ///
  /// In en, this message translates to:
  /// **'It\'s checked through {router}, which isn\'t saved on this device. Check it from the web console, or save {router} here too.'**
  String probeRouterNotHere(String router);

  /// No description provided for @probeRouterUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in to {router} to check it.'**
  String probeRouterUnreachable(String router);

  /// No description provided for @deviceAgent.
  ///
  /// In en, this message translates to:
  /// **'Periscope Agent'**
  String get deviceAgent;

  /// No description provided for @deviceAgentVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get deviceAgentVersion;

  /// No description provided for @deviceAgentBuild.
  ///
  /// In en, this message translates to:
  /// **'Build'**
  String get deviceAgentBuild;

  /// No description provided for @deviceRunsAs.
  ///
  /// In en, this message translates to:
  /// **'Runs As'**
  String get deviceRunsAs;

  /// No description provided for @deviceRunsAsService.
  ///
  /// In en, this message translates to:
  /// **'Service: from startup, including the sign-in and lock screens and admin prompts.'**
  String get deviceRunsAsService;

  /// No description provided for @sessionSignInOutOfReach.
  ///
  /// In en, this message translates to:
  /// **'The sign-in screen, lock screen or an admin prompt is up on {host}, and its agent can\'t show it: it runs for one person. An admin can upgrade it to full access on its page.'**
  String sessionSignInOutOfReach(String host);

  /// No description provided for @deviceUpgrade.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to Full Access'**
  String get deviceUpgrade;

  /// No description provided for @deviceUpgradeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Approval…'**
  String get deviceUpgradeWaiting;

  /// No description provided for @deviceUpgradeAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked it to upgrade to full access.'**
  String get deviceUpgradeAsked;

  /// No description provided for @deviceUpgradeApproval.
  ///
  /// In en, this message translates to:
  /// **'Someone at {name} approves it in Windows\' prompt. The computer then reconnects as the service.'**
  String deviceUpgradeApproval(String name);

  /// No description provided for @deviceUpgradeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t upgrade: {why}.'**
  String deviceUpgradeFailed(String why);

  /// No description provided for @deviceUpgradeFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t upgrade.'**
  String get deviceUpgradeFailedPlain;

  /// No description provided for @deviceUpgradeLinux.
  ///
  /// In en, this message translates to:
  /// **'To upgrade, run this in a terminal at the computer'**
  String get deviceUpgradeLinux;

  /// No description provided for @evUpgradeAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to upgrade to full access'**
  String evUpgradeAsked(String who, String pc);

  /// No description provided for @evRestartAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to restart'**
  String evRestartAsked(String who, String pc);

  /// No description provided for @evUpgradeDone.
  ///
  /// In en, this message translates to:
  /// **'{pc} upgraded to full access: its agent runs as the service now'**
  String evUpgradeDone(String pc);

  /// No description provided for @evUpgradeFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'Upgrading {pc} to full access failed.'**
  String evUpgradeFailedPlain(String pc);

  /// No description provided for @evUpgradeFailed.
  ///
  /// In en, this message translates to:
  /// **'Upgrading {pc} to full access failed: {why}'**
  String evUpgradeFailed(String pc, String why);

  /// No description provided for @deviceRunsAsPerson.
  ///
  /// In en, this message translates to:
  /// **'This Person: limited, only while someone is signed in, with no sign-in screen, lock screen or admin prompts.'**
  String get deviceRunsAsPerson;

  /// No description provided for @agentCurrent.
  ///
  /// In en, this message translates to:
  /// **'Up to Date'**
  String get agentCurrent;

  /// No description provided for @agentBehind.
  ///
  /// In en, this message translates to:
  /// **'Out of Date'**
  String get agentBehind;

  /// No description provided for @agentUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not Known Yet'**
  String get agentUnknown;

  /// No description provided for @agentNoBuild.
  ///
  /// In en, this message translates to:
  /// **'No Build on This Server'**
  String get agentNoBuild;

  /// No description provided for @deviceUpdateAgent.
  ///
  /// In en, this message translates to:
  /// **'Update Agent'**
  String get deviceUpdateAgent;

  /// No description provided for @deviceUpdateSent.
  ///
  /// In en, this message translates to:
  /// **'Told to update when nobody\'s connected.'**
  String get deviceUpdateSent;

  /// No description provided for @deviceCanFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get deviceCanFiles;

  /// No description provided for @deviceCanGamepads.
  ///
  /// In en, this message translates to:
  /// **'Game Controllers'**
  String get deviceCanGamepads;

  /// No description provided for @deviceCanVirtualDisplay.
  ///
  /// In en, this message translates to:
  /// **'Virtual Display'**
  String get deviceCanVirtualDisplay;

  /// No description provided for @deviceAccess.
  ///
  /// In en, this message translates to:
  /// **'Access'**
  String get deviceAccess;

  /// No description provided for @deviceOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get deviceOwner;

  /// No description provided for @deviceSharedWith.
  ///
  /// In en, this message translates to:
  /// **'Shared With'**
  String get deviceSharedWith;

  /// No description provided for @deviceNobody.
  ///
  /// In en, this message translates to:
  /// **'Nobody'**
  String get deviceNobody;

  /// No description provided for @shareTitle.
  ///
  /// In en, this message translates to:
  /// **'Share {name}'**
  String shareTitle(String name);

  /// No description provided for @shareBody.
  ///
  /// In en, this message translates to:
  /// **'They see it in their computers and can connect to it. They can\'t share it on or remove it. Choose what each may do: it\'s held to at the computer, whatever their page or app says.'**
  String get shareBody;

  /// No description provided for @shareBodyAsk.
  ///
  /// In en, this message translates to:
  /// **'Someone at it says yes to each connection.'**
  String get shareBodyAsk;

  /// No description provided for @shareFullAccess.
  ///
  /// In en, this message translates to:
  /// **'Full access'**
  String get shareFullAccess;

  /// No description provided for @shareRightsOnly.
  ///
  /// In en, this message translates to:
  /// **'{rights} only'**
  String shareRightsOnly(String rights);

  /// No description provided for @shareSearch.
  ///
  /// In en, this message translates to:
  /// **'Search people'**
  String get shareSearch;

  /// No description provided for @shareNobody.
  ///
  /// In en, this message translates to:
  /// **'There\'s nobody else on this server to share with.'**
  String get shareNobody;

  /// No description provided for @shareNobodyInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite people from People first.'**
  String get shareNobodyInvite;

  /// No description provided for @rightControl.
  ///
  /// In en, this message translates to:
  /// **'Control'**
  String get rightControl;

  /// No description provided for @rightFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get rightFiles;

  /// No description provided for @rightClipboard.
  ///
  /// In en, this message translates to:
  /// **'Clipboard'**
  String get rightClipboard;

  /// No description provided for @shareViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View Only'**
  String get shareViewOnly;

  /// No description provided for @deviceWakeThroughAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get deviceWakeThroughAutomatic;

  /// No description provided for @deviceWakeThroughGone.
  ///
  /// In en, this message translates to:
  /// **'A host that is no longer here'**
  String get deviceWakeThroughGone;

  /// No description provided for @deviceDiag.
  ///
  /// In en, this message translates to:
  /// **'Detailed Logging'**
  String get deviceDiag;

  /// No description provided for @deviceDiagOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get deviceDiagOff;

  /// No description provided for @deviceDiagOn.
  ///
  /// In en, this message translates to:
  /// **'For an Hour'**
  String get deviceDiagOn;

  /// No description provided for @deviceDiagKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep On'**
  String get deviceDiagKeep;

  /// No description provided for @deviceDiagKept.
  ///
  /// In en, this message translates to:
  /// **'On until turned off. Kept to the last 10 MB.'**
  String get deviceDiagKept;

  /// No description provided for @deviceDiagKeptJournal.
  ///
  /// In en, this message translates to:
  /// **'On until turned off. The system journal limits its size.'**
  String get deviceDiagKeptJournal;

  /// No description provided for @deviceDiagUntil.
  ///
  /// In en, this message translates to:
  /// **'On until {when}, then off by itself.'**
  String deviceDiagUntil(String when);

  /// No description provided for @deviceDiagBody.
  ///
  /// In en, this message translates to:
  /// **'Each second\'s numbers (picture, input, sound, network) in its log, for working out a problem.'**
  String get deviceDiagBody;

  /// No description provided for @deviceLog.
  ///
  /// In en, this message translates to:
  /// **'Get Logs'**
  String get deviceLog;

  /// No description provided for @deviceLogBody.
  ///
  /// In en, this message translates to:
  /// **'Its logs, one for each session, to read, copy or save.'**
  String get deviceLogBody;

  /// No description provided for @deviceLogOffline.
  ///
  /// In en, this message translates to:
  /// **'They can be fetched when it\'s online.'**
  String get deviceLogOffline;

  /// No description provided for @deviceLogFileType.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get deviceLogFileType;

  /// No description provided for @deviceRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String deviceRemoveTitle(String name);

  /// No description provided for @deviceRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'It leaves the server and everyone it\'s shared with. Its agent stops connecting. To add it again, make a new install link.'**
  String get deviceRemoveBody;

  /// No description provided for @deviceRemoveUninstall.
  ///
  /// In en, this message translates to:
  /// **'Also uninstall Periscope Agent from it'**
  String get deviceRemoveUninstall;

  /// No description provided for @deviceHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get deviceHistory;

  /// No description provided for @deviceHistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet: connections, updates and changes show here.'**
  String get deviceHistoryEmpty;

  /// No description provided for @deviceShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show All ({count})'**
  String deviceShowAll(int count);

  /// No description provided for @peopleInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite Person'**
  String get peopleInvite;

  /// No description provided for @peopleInvites.
  ///
  /// In en, this message translates to:
  /// **'Invites Waiting'**
  String get peopleInvites;

  /// No description provided for @peopleInviteBody.
  ///
  /// In en, this message translates to:
  /// **'They open the link, choose a name and a password, and join. It works for 7 days.'**
  String get peopleInviteBody;

  /// No description provided for @peopleRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get peopleRole;

  /// No description provided for @peopleRoleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get peopleRoleAdmin;

  /// No description provided for @peopleRoleMember.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get peopleRoleMember;

  /// No description provided for @peopleRoleAdminBody.
  ///
  /// In en, this message translates to:
  /// **'Manages people, computers and settings.'**
  String get peopleRoleAdminBody;

  /// No description provided for @peopleRoleMemberBody.
  ///
  /// In en, this message translates to:
  /// **'Their own computers, and what\'s shared with them.'**
  String get peopleRoleMemberBody;

  /// No description provided for @peopleInviteEmail.
  ///
  /// In en, this message translates to:
  /// **'Email (Optional)'**
  String get peopleInviteEmail;

  /// No description provided for @peopleInviteEmailHint.
  ///
  /// In en, this message translates to:
  /// **'Emails them the link if the server can send email'**
  String get peopleInviteEmailHint;

  /// No description provided for @peopleInviteMake.
  ///
  /// In en, this message translates to:
  /// **'Make Invite Link'**
  String get peopleInviteMake;

  /// No description provided for @peopleInviteEmailed.
  ///
  /// In en, this message translates to:
  /// **'The link was emailed too.'**
  String get peopleInviteEmailed;

  /// No description provided for @peopleInviteLink.
  ///
  /// In en, this message translates to:
  /// **'Invite Link'**
  String get peopleInviteLink;

  /// No description provided for @peopleCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy Link'**
  String get peopleCopyLink;

  /// No description provided for @peopleInviteFor.
  ///
  /// In en, this message translates to:
  /// **'Invite for {role}'**
  String peopleInviteFor(String role);

  /// No description provided for @peopleInviteExpires.
  ///
  /// In en, this message translates to:
  /// **'Made by {by}, works {when}.'**
  String peopleInviteExpires(String by, String when);

  /// No description provided for @peopleInviteCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel Invite'**
  String get peopleInviteCancel;

  /// No description provided for @peopleYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get peopleYou;

  /// No description provided for @peopleLastActive.
  ///
  /// In en, this message translates to:
  /// **'Last active {when}'**
  String peopleLastActive(String when);

  /// No description provided for @peopleTwoStep.
  ///
  /// In en, this message translates to:
  /// **'Two-step on'**
  String get peopleTwoStep;

  /// No description provided for @peopleMakeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Make Admin'**
  String get peopleMakeAdmin;

  /// No description provided for @peopleMakeAdminTitle.
  ///
  /// In en, this message translates to:
  /// **'Make {name} an Admin?'**
  String peopleMakeAdminTitle(String name);

  /// No description provided for @peopleMakeAdminBody.
  ///
  /// In en, this message translates to:
  /// **'Admins manage people, every computer, deploy keys, agent updates, Activity and the server\'s settings.'**
  String get peopleMakeAdminBody;

  /// No description provided for @peopleMakeMember.
  ///
  /// In en, this message translates to:
  /// **'Make Member'**
  String get peopleMakeMember;

  /// No description provided for @peopleRoleChanged.
  ///
  /// In en, this message translates to:
  /// **'Role changed.'**
  String get peopleRoleChanged;

  /// No description provided for @peopleResetLink.
  ///
  /// In en, this message translates to:
  /// **'Make Reset Link'**
  String get peopleResetLink;

  /// No description provided for @peopleResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Password Reset Link'**
  String get peopleResetTitle;

  /// No description provided for @peopleResetBody.
  ///
  /// In en, this message translates to:
  /// **'Give {name} this link to set a new password. It works for 24 hours, and replaces any older one.'**
  String peopleResetBody(String name);

  /// No description provided for @peopleResetEmailed.
  ///
  /// In en, this message translates to:
  /// **'It was also emailed to them.'**
  String get peopleResetEmailed;

  /// No description provided for @peopleTwoStepOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off Two-Step'**
  String get peopleTwoStepOff;

  /// No description provided for @peopleTwoStepOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn Off Two-Step for {name}?'**
  String peopleTwoStepOffTitle(String name);

  /// No description provided for @peopleTwoStepOffBody.
  ///
  /// In en, this message translates to:
  /// **'They sign in with just their password until they set it up again. Use this when they\'ve lost their authenticator app and recovery codes.'**
  String get peopleTwoStepOffBody;

  /// No description provided for @peopleTwoStepTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Two-step verification turned off.'**
  String get peopleTwoStepTurnedOff;

  /// No description provided for @peopleRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove Person'**
  String get peopleRemove;

  /// No description provided for @peopleRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String peopleRemoveTitle(String name);

  /// No description provided for @peopleRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'They\'re signed out and deleted. Their computers become yours.'**
  String get peopleRemoveBody;

  /// No description provided for @peopleRemoved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Removed.} =1{Removed. 1 computer is yours now.} other{Removed. {count} computers are yours now.}}'**
  String peopleRemoved(int count);

  /// No description provided for @peopleRemoveSignedOut.
  ///
  /// In en, this message translates to:
  /// **'They\'re signed out and their account is deleted.'**
  String get peopleRemoveSignedOut;

  /// No description provided for @peopleRemoveComputers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Their computer becomes yours.} other{Their {count} computers become yours.}}'**
  String peopleRemoveComputers(int count);

  /// No description provided for @peopleRemoveKeys.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Their deploy key is revoked, so install links made with it stop working.} other{Their {count} deploy keys are revoked, so install links made with them stop working.}}'**
  String peopleRemoveKeys(int count);

  /// No description provided for @peopleRemoveInvites.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The invite they sent that hasn\'t been taken up stops working.} other{The {count} invites they sent that haven\'t been taken up stop working.}}'**
  String peopleRemoveInvites(int count);

  /// No description provided for @peopleRemoveResets.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The reset link they made for someone else stops working.} other{The {count} reset links they made for others stop working.}}'**
  String peopleRemoveResets(int count);

  /// No description provided for @peopleRemoveLinks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Their share link stops working, and whoever is connected through it is disconnected.} other{Their {count} share links stop working, and whoever is connected through one is disconnected.}}'**
  String peopleRemoveLinks(int count);

  /// No description provided for @peopleInviteCanceled.
  ///
  /// In en, this message translates to:
  /// **'Invite canceled.'**
  String get peopleInviteCanceled;

  /// No description provided for @peopleJoined.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get peopleJoined;

  /// No description provided for @peopleLastActiveLabel.
  ///
  /// In en, this message translates to:
  /// **'Last Active'**
  String get peopleLastActiveLabel;

  /// No description provided for @peopleTwoStepLabel.
  ///
  /// In en, this message translates to:
  /// **'Two-Step Verification'**
  String get peopleTwoStepLabel;

  /// No description provided for @peopleOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get peopleOn;

  /// No description provided for @peopleOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get peopleOff;

  /// No description provided for @peopleComputersLabel.
  ///
  /// In en, this message translates to:
  /// **'Computers'**
  String get peopleComputersLabel;

  /// No description provided for @personComputers.
  ///
  /// In en, this message translates to:
  /// **'Their Computers'**
  String get personComputers;

  /// No description provided for @personNoComputers.
  ///
  /// In en, this message translates to:
  /// **'No computers of their own.'**
  String get personNoComputers;

  /// No description provided for @personActivity.
  ///
  /// In en, this message translates to:
  /// **'Recent Activity'**
  String get personActivity;

  /// No description provided for @personNoActivity.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet.'**
  String get personNoActivity;

  /// No description provided for @personGone.
  ///
  /// In en, this message translates to:
  /// **'This person isn\'t on the server any more.'**
  String get personGone;

  /// No description provided for @peopleOnlyAdmin.
  ///
  /// In en, this message translates to:
  /// **'The only admin. Make someone else an admin first.'**
  String get peopleOnlyAdmin;

  /// No description provided for @peopleMadeMember.
  ///
  /// In en, this message translates to:
  /// **'{name} is a member now.'**
  String peopleMadeMember(String name);

  /// No description provided for @deployNoBuild.
  ///
  /// In en, this message translates to:
  /// **'No build on this server'**
  String get deployNoBuild;

  /// No description provided for @deployBuildInfo.
  ///
  /// In en, this message translates to:
  /// **'{size}, built {when}'**
  String deployBuildInfo(String size, String when);

  /// No description provided for @deployUpdates.
  ///
  /// In en, this message translates to:
  /// **'Agent Updates'**
  String get deployUpdates;

  /// No description provided for @deployUpdateAll.
  ///
  /// In en, this message translates to:
  /// **'Update All ({count})'**
  String deployUpdateAll(int count);

  /// No description provided for @deployUpdateNone.
  ///
  /// In en, this message translates to:
  /// **'Every computer is up to date.'**
  String get deployUpdateNone;

  /// No description provided for @deployUpdateSent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing to update.} =1{1 computer told to update when nobody\'s connected.} other{{count} computers told to update when nobody\'s connected.}}'**
  String deployUpdateSent(int count);

  /// No description provided for @deployComputerInfo.
  ///
  /// In en, this message translates to:
  /// **'{label}, version {version}'**
  String deployComputerInfo(String label, String version);

  /// No description provided for @deployKeys.
  ///
  /// In en, this message translates to:
  /// **'Deploy Keys'**
  String get deployKeys;

  /// No description provided for @deployKeysBody.
  ///
  /// In en, this message translates to:
  /// **'A key lets a script add computers without a person at each one.'**
  String get deployKeysBody;

  /// No description provided for @deployKeyNew.
  ///
  /// In en, this message translates to:
  /// **'New Deploy Key'**
  String get deployKeyNew;

  /// No description provided for @deployKeyName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get deployKeyName;

  /// No description provided for @deployKeyGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get deployKeyGroup;

  /// No description provided for @deployKeyMaxUses.
  ///
  /// In en, this message translates to:
  /// **'Uses (blank for no limit)'**
  String get deployKeyMaxUses;

  /// No description provided for @deployKeyMake.
  ///
  /// In en, this message translates to:
  /// **'Make Deploy Key'**
  String get deployKeyMake;

  /// No description provided for @deployKeyReady.
  ///
  /// In en, this message translates to:
  /// **'Deploy Key'**
  String get deployKeyReady;

  /// No description provided for @deployKeyUsesOf.
  ///
  /// In en, this message translates to:
  /// **'{uses} of {max} computers added'**
  String deployKeyUsesOf(int uses, int max);

  /// No description provided for @deployKeyUses.
  ///
  /// In en, this message translates to:
  /// **'{uses, plural, =1{1 computer added} other{{uses} computers added}}'**
  String deployKeyUses(int uses);

  /// No description provided for @deployKeyExpires.
  ///
  /// In en, this message translates to:
  /// **'Works {when}'**
  String deployKeyExpires(String when);

  /// No description provided for @deployKeyRanOut.
  ///
  /// In en, this message translates to:
  /// **'Ran out'**
  String get deployKeyRanOut;

  /// No description provided for @deployKeyNoEnd.
  ///
  /// In en, this message translates to:
  /// **'No end date'**
  String get deployKeyNoEnd;

  /// No description provided for @deployKeyOff.
  ///
  /// In en, this message translates to:
  /// **'Turned off'**
  String get deployKeyOff;

  /// No description provided for @deployKeyRunBody.
  ///
  /// In en, this message translates to:
  /// **'Run it on each computer: it installs the agent and joins it here. A management tool runs it as SYSTEM or root, which installs for the whole computer without asking.'**
  String get deployKeyRunBody;

  /// No description provided for @deployKeyRevoke.
  ///
  /// In en, this message translates to:
  /// **'Turn Off'**
  String get deployKeyRevoke;

  /// No description provided for @deployKeyRevokeTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn Off {name}?'**
  String deployKeyRevokeTitle(String name);

  /// No description provided for @deployKeyRevokeBody.
  ///
  /// In en, this message translates to:
  /// **'It stops working. Computers already added stay.'**
  String get deployKeyRevokeBody;

  /// No description provided for @activitySearch.
  ///
  /// In en, this message translates to:
  /// **'Search names, computers, addresses'**
  String get activitySearch;

  /// No description provided for @activityAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get activityAll;

  /// No description provided for @activityConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get activityConnections;

  /// No description provided for @activitySignIns.
  ///
  /// In en, this message translates to:
  /// **'Sign-Ins'**
  String get activitySignIns;

  /// No description provided for @activityComputers.
  ///
  /// In en, this message translates to:
  /// **'Computers'**
  String get activityComputers;

  /// No description provided for @activityPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get activityPeople;

  /// No description provided for @activityIntro.
  ///
  /// In en, this message translates to:
  /// **'Sign-ins, connections, computers and people, for the last 90 days.'**
  String get activityIntro;

  /// No description provided for @activityEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing Here Yet'**
  String get activityEmptyTitle;

  /// No description provided for @activityEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Sign-ins, connections and changes show up here as they happen.'**
  String get activityEmptyBody;

  /// No description provided for @activityNoMatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing Matches'**
  String get activityNoMatchTitle;

  /// No description provided for @activityNoMatchBody.
  ///
  /// In en, this message translates to:
  /// **'Try other words, or show everything.'**
  String get activityNoMatchBody;

  /// No description provided for @activityTimes.
  ///
  /// In en, this message translates to:
  /// **'{count} times'**
  String activityTimes(int count);

  /// No description provided for @activityMore.
  ///
  /// In en, this message translates to:
  /// **'Load More'**
  String get activityMore;

  /// No description provided for @activityFrom.
  ///
  /// In en, this message translates to:
  /// **'from {ip}'**
  String activityFrom(String ip);

  /// No description provided for @adminServerName.
  ///
  /// In en, this message translates to:
  /// **'Server Name'**
  String get adminServerName;

  /// No description provided for @adminServerNameBody.
  ///
  /// In en, this message translates to:
  /// **'Shown when people sign in, on invites and install pages, and in the Periscope app.'**
  String get adminServerNameBody;

  /// No description provided for @adminServerNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get adminServerNameLabel;

  /// No description provided for @adminServerNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Leave it empty to show its address instead.'**
  String get adminServerNameEmpty;

  /// No description provided for @adminPolicy.
  ///
  /// In en, this message translates to:
  /// **'Password Policy'**
  String get adminPolicy;

  /// No description provided for @adminPolicyStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get adminPolicyStandard;

  /// No description provided for @adminPolicyStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get adminPolicyStrong;

  /// No description provided for @adminPolicyStandardBody.
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters.'**
  String get adminPolicyStandardBody;

  /// No description provided for @adminPolicyStrongBody.
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters and hard to guess (the strength meter has to say Strong). New passwords only; the ones people have keep working.'**
  String get adminPolicyStrongBody;

  /// No description provided for @adminAbout.
  ///
  /// In en, this message translates to:
  /// **'This Server'**
  String get adminAbout;

  /// No description provided for @adminAboutVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get adminAboutVersion;

  /// No description provided for @adminAboutAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get adminAboutAddress;

  /// No description provided for @adminAboutRelay.
  ///
  /// In en, this message translates to:
  /// **'Relay'**
  String get adminAboutRelay;

  /// No description provided for @adminAboutRelayAt.
  ///
  /// In en, this message translates to:
  /// **'{address}, port {port}'**
  String adminAboutRelayAt(String address, int port);

  /// No description provided for @adminAboutRelayOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get adminAboutRelayOff;

  /// No description provided for @adminAboutPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get adminAboutPeople;

  /// No description provided for @adminAboutComputers.
  ///
  /// In en, this message translates to:
  /// **'Computers'**
  String get adminAboutComputers;

  /// No description provided for @adminEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get adminEmail;

  /// No description provided for @adminEmailBody.
  ///
  /// In en, this message translates to:
  /// **'Lets people reset a forgotten password themselves, and emails invites.'**
  String get adminEmailBody;

  /// No description provided for @adminEmailLocked.
  ///
  /// In en, this message translates to:
  /// **'Set by the server\'s environment (PERISCOPE_SMTP_...), so it can\'t be changed here.'**
  String get adminEmailLocked;

  /// No description provided for @adminEmailHost.
  ///
  /// In en, this message translates to:
  /// **'SMTP Server'**
  String get adminEmailHost;

  /// No description provided for @adminEmailPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get adminEmailPort;

  /// No description provided for @adminEmailSecure.
  ///
  /// In en, this message translates to:
  /// **'Use TLS from the start (port 465)'**
  String get adminEmailSecure;

  /// No description provided for @adminEmailUser.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get adminEmailUser;

  /// No description provided for @adminEmailPass.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get adminEmailPass;

  /// No description provided for @adminEmailPassChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get adminEmailPassChange;

  /// No description provided for @adminEmailPassAgain.
  ///
  /// In en, this message translates to:
  /// **'The server, port, TLS or username changed, so type its password: a saved one only goes to the server it was saved for.'**
  String get adminEmailPassAgain;

  /// No description provided for @adminEmailFrom.
  ///
  /// In en, this message translates to:
  /// **'From Address'**
  String get adminEmailFrom;

  /// No description provided for @adminEmailFromHint.
  ///
  /// In en, this message translates to:
  /// **'Periscope <noreply@example.com>'**
  String get adminEmailFromHint;

  /// No description provided for @adminEmailTest.
  ///
  /// In en, this message translates to:
  /// **'Send Test'**
  String get adminEmailTest;

  /// No description provided for @adminEmailTestTo.
  ///
  /// In en, this message translates to:
  /// **'Send the test to'**
  String get adminEmailTestTo;

  /// No description provided for @adminEmailTestSent.
  ///
  /// In en, this message translates to:
  /// **'Test sent.'**
  String get adminEmailTestSent;

  /// No description provided for @adminEmailSaved.
  ///
  /// In en, this message translates to:
  /// **'Email settings saved.'**
  String get adminEmailSaved;

  /// No description provided for @adminEmailOn.
  ///
  /// In en, this message translates to:
  /// **'On, sending from {from}'**
  String adminEmailOn(String from);

  /// No description provided for @adminEmailOff.
  ///
  /// In en, this message translates to:
  /// **'Not set up'**
  String get adminEmailOff;

  /// No description provided for @adminSso.
  ///
  /// In en, this message translates to:
  /// **'Single Sign-On'**
  String get adminSso;

  /// No description provided for @adminSsoBody.
  ///
  /// In en, this message translates to:
  /// **'Let people sign in with an account they already have. Register {redirect} with the provider.'**
  String adminSsoBody(String redirect);

  /// No description provided for @adminSsoNone.
  ///
  /// In en, this message translates to:
  /// **'No providers yet.'**
  String get adminSsoNone;

  /// No description provided for @adminSsoAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Provider'**
  String get adminSsoAdd;

  /// No description provided for @adminSsoEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit Provider'**
  String get adminSsoEdit;

  /// No description provided for @adminSsoName.
  ///
  /// In en, this message translates to:
  /// **'Name (on the Button)'**
  String get adminSsoName;

  /// No description provided for @adminSsoIssuer.
  ///
  /// In en, this message translates to:
  /// **'Issuer Address'**
  String get adminSsoIssuer;

  /// No description provided for @adminSsoClientId.
  ///
  /// In en, this message translates to:
  /// **'Client ID'**
  String get adminSsoClientId;

  /// No description provided for @adminSsoClientSecret.
  ///
  /// In en, this message translates to:
  /// **'Client Secret'**
  String get adminSsoClientSecret;

  /// No description provided for @adminSsoSecretKeep.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep the saved secret'**
  String get adminSsoSecretKeep;

  /// No description provided for @adminSsoScopes.
  ///
  /// In en, this message translates to:
  /// **'Scopes'**
  String get adminSsoScopes;

  /// No description provided for @adminSsoLinkByEmail.
  ///
  /// In en, this message translates to:
  /// **'Link People by Verified Email'**
  String get adminSsoLinkByEmail;

  /// No description provided for @adminSsoAutoRegister.
  ///
  /// In en, this message translates to:
  /// **'Add New People'**
  String get adminSsoAutoRegister;

  /// No description provided for @adminSsoAdminClaim.
  ///
  /// In en, this message translates to:
  /// **'Admin Claim'**
  String get adminSsoAdminClaim;

  /// No description provided for @adminSsoAdminValue.
  ///
  /// In en, this message translates to:
  /// **'Admin Value'**
  String get adminSsoAdminValue;

  /// No description provided for @adminSsoAdminHint.
  ///
  /// In en, this message translates to:
  /// **'Make people admins when this claim has this value (promotions only). Both or neither.'**
  String get adminSsoAdminHint;

  /// No description provided for @adminSsoEnabled.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get adminSsoEnabled;

  /// No description provided for @adminSsoLocked.
  ///
  /// In en, this message translates to:
  /// **'Set by the environment'**
  String get adminSsoLocked;

  /// No description provided for @adminSsoSaved.
  ///
  /// In en, this message translates to:
  /// **'Provider saved.'**
  String get adminSsoSaved;

  /// No description provided for @adminSsoRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String adminSsoRemoveTitle(String name);

  /// No description provided for @adminSsoRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'People who sign in with it can\'t any more. Their accounts stay.'**
  String get adminSsoRemoveBody;

  /// No description provided for @adminSsoRemoved.
  ///
  /// In en, this message translates to:
  /// **'Provider removed.'**
  String get adminSsoRemoved;

  /// No description provided for @adminSsoChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the provider…'**
  String get adminSsoChecking;

  /// No description provided for @adminPasswordLogin.
  ///
  /// In en, this message translates to:
  /// **'Password Sign-In'**
  String get adminPasswordLogin;

  /// No description provided for @adminPasswordLoginBody.
  ///
  /// In en, this message translates to:
  /// **'Off: a provider is the only way in. An admin has to have signed in with one first; if the provider is ever down, start the server with PERISCOPE_PASSWORD_LOGIN=on.'**
  String get adminPasswordLoginBody;

  /// No description provided for @adminPasswordLoginLocked.
  ///
  /// In en, this message translates to:
  /// **'Set by PERISCOPE_PASSWORD_LOGIN in the server\'s environment.'**
  String get adminPasswordLoginLocked;

  /// No description provided for @statsLoss.
  ///
  /// In en, this message translates to:
  /// **'Loss'**
  String get statsLoss;

  /// No description provided for @statsPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get statsPath;

  /// No description provided for @statsAllowed.
  ///
  /// In en, this message translates to:
  /// **'The network allows {kbps} of {full}'**
  String statsAllowed(String kbps, String full);

  /// No description provided for @statsGood.
  ///
  /// In en, this message translates to:
  /// **'Looks good.'**
  String get statsGood;

  /// No description provided for @statsWhyLoss.
  ///
  /// In en, this message translates to:
  /// **'The network is dropping packets: a closer or wired connection helps.'**
  String get statsWhyLoss;

  /// No description provided for @statsWhyHeld.
  ///
  /// In en, this message translates to:
  /// **'The network can\'t carry the full picture, so it\'s held back to fit.'**
  String get statsWhyHeld;

  /// No description provided for @statsWhyRtt.
  ///
  /// In en, this message translates to:
  /// **'High round trip: the picture is fine, but every click waits for it.'**
  String get statsWhyRtt;

  /// No description provided for @statsWhyRelay.
  ///
  /// In en, this message translates to:
  /// **'Going through the relay: a direct path would be faster.'**
  String get statsWhyRelay;

  /// No description provided for @statsWhyRelayWeb.
  ///
  /// In en, this message translates to:
  /// **'Going through the relay over HTTPS, as this network blocks the usual faster way: a direct path would be quicker.'**
  String get statsWhyRelayWeb;

  /// No description provided for @evSessionEnded.
  ///
  /// In en, this message translates to:
  /// **'{who} ended the session of {viewer} on {pc}'**
  String evSessionEnded(String who, String viewer, String pc);

  /// No description provided for @sessionsOn.
  ///
  /// In en, this message translates to:
  /// **'on {device}'**
  String sessionsOn(String device);

  /// No description provided for @sessionsEnd.
  ///
  /// In en, this message translates to:
  /// **'End Session'**
  String get sessionsEnd;

  /// No description provided for @sessionsEndTitle.
  ///
  /// In en, this message translates to:
  /// **'End This Session?'**
  String get sessionsEndTitle;

  /// No description provided for @sessionsEndBody.
  ///
  /// In en, this message translates to:
  /// **'{viewer} is let go from {device}. They can connect again; this doesn\'t block them.'**
  String sessionsEndBody(String viewer, String device);

  /// No description provided for @sessionsEnded.
  ///
  /// In en, this message translates to:
  /// **'Session ended.'**
  String get sessionsEnded;

  /// No description provided for @adminAlerts.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get adminAlerts;

  /// No description provided for @adminAlertsBody.
  ///
  /// In en, this message translates to:
  /// **'A message when a computer you watch has been offline a while, when backups fail or are overdue, and when the server\'s disk runs low, and again when each recovers. Turn on Offline Alerts on a computer\'s page.'**
  String get adminAlertsBody;

  /// No description provided for @adminAlertsLocked.
  ///
  /// In en, this message translates to:
  /// **'Set by the server\'s environment (PERISCOPE_ALERT_...), so it can\'t be changed here.'**
  String get adminAlertsLocked;

  /// No description provided for @adminAlertsWebhook.
  ///
  /// In en, this message translates to:
  /// **'Webhook'**
  String get adminAlertsWebhook;

  /// No description provided for @adminAlertsWebhookNone.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get adminAlertsWebhookNone;

  /// No description provided for @adminAlertsFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get adminAlertsFormat;

  /// No description provided for @adminAlertsServerNtfy.
  ///
  /// In en, this message translates to:
  /// **'ntfy Server'**
  String get adminAlertsServerNtfy;

  /// No description provided for @adminAlertsServerGotify.
  ///
  /// In en, this message translates to:
  /// **'Gotify Server'**
  String get adminAlertsServerGotify;

  /// No description provided for @adminAlertsServerApprise.
  ///
  /// In en, this message translates to:
  /// **'Apprise Server'**
  String get adminAlertsServerApprise;

  /// No description provided for @adminAlertsEmail.
  ///
  /// In en, this message translates to:
  /// **'Email the Admins'**
  String get adminAlertsEmail;

  /// No description provided for @adminAlertsEmailNeeds.
  ///
  /// In en, this message translates to:
  /// **'Set up Email first.'**
  String get adminAlertsEmailNeeds;

  /// No description provided for @adminAlertsGrace.
  ///
  /// In en, this message translates to:
  /// **'Wait Before Alerting (Minutes)'**
  String get adminAlertsGrace;

  /// No description provided for @adminAlertsTest.
  ///
  /// In en, this message translates to:
  /// **'Send Test'**
  String get adminAlertsTest;

  /// No description provided for @adminAlertsTestSent.
  ///
  /// In en, this message translates to:
  /// **'Test sent.'**
  String get adminAlertsTestSent;

  /// No description provided for @adminAlertsTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Webhook: {why}'**
  String adminAlertsTestFailed(String why);

  /// No description provided for @adminAlertsTestEmailFailed.
  ///
  /// In en, this message translates to:
  /// **'Email: {why}'**
  String adminAlertsTestEmailFailed(String why);

  /// No description provided for @deviceWatch.
  ///
  /// In en, this message translates to:
  /// **'Offline Alerts'**
  String get deviceWatch;

  /// No description provided for @deviceWatchBody.
  ///
  /// In en, this message translates to:
  /// **'A message goes out if it stays offline for a while, and when it\'s back.'**
  String get deviceWatchBody;

  /// No description provided for @evAlertOffline.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: {pc} has been offline a while'**
  String evAlertOffline(String pc);

  /// No description provided for @evAlertOnline.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: {pc} is back online'**
  String evAlertOnline(String pc);

  /// No description provided for @evAlertBackups.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: backups aren\'t being made'**
  String get evAlertBackups;

  /// No description provided for @evAlertBackupsOk.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: backups are being made again'**
  String get evAlertBackupsOk;

  /// No description provided for @evAlertDisk.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: the server\'s disk is nearly full'**
  String get evAlertDisk;

  /// No description provided for @evAlertDiskOk.
  ///
  /// In en, this message translates to:
  /// **'An alert went out: the server\'s disk has room again'**
  String get evAlertDiskOk;

  /// No description provided for @evAlertSettings.
  ///
  /// In en, this message translates to:
  /// **'{who} changed the alert settings'**
  String evAlertSettings(String who);

  /// No description provided for @evAlertTest.
  ///
  /// In en, this message translates to:
  /// **'{who} sent a test alert'**
  String evAlertTest(String who);

  /// No description provided for @adminAlertsTopic.
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get adminAlertsTopic;

  /// No description provided for @adminAlertsTag.
  ///
  /// In en, this message translates to:
  /// **'Tag (Optional)'**
  String get adminAlertsTag;

  /// No description provided for @adminAlertsAppToken.
  ///
  /// In en, this message translates to:
  /// **'Application Token'**
  String get adminAlertsAppToken;

  /// No description provided for @adminAlertsAccessToken.
  ///
  /// In en, this message translates to:
  /// **'Access Token (Optional)'**
  String get adminAlertsAccessToken;

  /// No description provided for @updSent.
  ///
  /// In en, this message translates to:
  /// **'Update sent, waiting for it to start…'**
  String get updSent;

  /// No description provided for @updDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the update {percent}%'**
  String updDownloading(int percent);

  /// No description provided for @updDownloadingNow.
  ///
  /// In en, this message translates to:
  /// **'Downloading the update…'**
  String get updDownloadingNow;

  /// No description provided for @updVerifying.
  ///
  /// In en, this message translates to:
  /// **'Checking the download…'**
  String get updVerifying;

  /// No description provided for @updWaiting.
  ///
  /// In en, this message translates to:
  /// **'Update ready; waiting until nobody is connected'**
  String get updWaiting;

  /// No description provided for @updInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing, then restarting…'**
  String get updInstalling;

  /// No description provided for @updFailed.
  ///
  /// In en, this message translates to:
  /// **'Update failed'**
  String get updFailed;

  /// No description provided for @deviceUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get deviceUpdateTitle;

  /// No description provided for @evUpdateFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'The update of {pc} failed.'**
  String evUpdateFailedPlain(String pc);

  /// No description provided for @evUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'The update of {pc} failed: {why}'**
  String evUpdateFailed(String pc, String why);

  /// No description provided for @evControllerSupport.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to install controller support'**
  String evControllerSupport(String who, String pc);

  /// No description provided for @evControllerSupportUpdate.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to update controller support'**
  String evControllerSupportUpdate(String who, String pc);

  /// No description provided for @evControllerSupportDone.
  ///
  /// In en, this message translates to:
  /// **'{pc} installed controller support'**
  String evControllerSupportDone(String pc);

  /// No description provided for @evControllerSupportFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'Installing controller support on {pc} failed.'**
  String evControllerSupportFailedPlain(String pc);

  /// No description provided for @evControllerSupportFailed.
  ///
  /// In en, this message translates to:
  /// **'Installing controller support on {pc} failed: {why}'**
  String evControllerSupportFailed(String pc, String why);

  /// No description provided for @deviceControllerSupport.
  ///
  /// In en, this message translates to:
  /// **'Controller Support'**
  String get deviceControllerSupport;

  /// No description provided for @deviceControllerSupportNone.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get deviceControllerSupportNone;

  /// No description provided for @deviceControllerSupportInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get deviceControllerSupportInstalled;

  /// No description provided for @deviceControllerSupportVersion.
  ///
  /// In en, this message translates to:
  /// **'ViGEmBus {version}'**
  String deviceControllerSupportVersion(String version);

  /// No description provided for @deviceControllerSupportInstall.
  ///
  /// In en, this message translates to:
  /// **'Install Controller Support'**
  String get deviceControllerSupportInstall;

  /// No description provided for @deviceControllerSupportUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update Controller Support'**
  String get deviceControllerSupportUpdate;

  /// No description provided for @deviceControllerSupportAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked it to install controller support.'**
  String get deviceControllerSupportAsked;

  /// No description provided for @csSent.
  ///
  /// In en, this message translates to:
  /// **'Sent, waiting for it to start…'**
  String get csSent;

  /// No description provided for @csDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the driver…'**
  String get csDownloading;

  /// No description provided for @csApproval.
  ///
  /// In en, this message translates to:
  /// **'Waiting for an administrator to approve it on {pc}…'**
  String csApproval(String pc);

  /// No description provided for @csInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing the driver…'**
  String get csInstalling;

  /// No description provided for @csDone.
  ///
  /// In en, this message translates to:
  /// **'Controller support installed'**
  String get csDone;

  /// No description provided for @csFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t install controller support'**
  String get csFailed;

  /// No description provided for @evDisplaySupport.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to install its virtual display'**
  String evDisplaySupport(String who, String pc);

  /// No description provided for @evDisplaySupportUpdate.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to update its virtual display'**
  String evDisplaySupportUpdate(String who, String pc);

  /// No description provided for @evDisplaySupportDone.
  ///
  /// In en, this message translates to:
  /// **'{pc} installed its virtual display'**
  String evDisplaySupportDone(String pc);

  /// No description provided for @evDisplaySupportFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'Installing the virtual display on {pc} failed.'**
  String evDisplaySupportFailedPlain(String pc);

  /// No description provided for @evDisplaySupportFailed.
  ///
  /// In en, this message translates to:
  /// **'Installing the virtual display on {pc} failed: {why}'**
  String evDisplaySupportFailed(String pc, String why);

  /// No description provided for @deviceVirtualDisplay.
  ///
  /// In en, this message translates to:
  /// **'Virtual Display'**
  String get deviceVirtualDisplay;

  /// No description provided for @deviceVirtualDisplayNone.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get deviceVirtualDisplayNone;

  /// No description provided for @deviceVirtualDisplayNeedsFullAccess.
  ///
  /// In en, this message translates to:
  /// **'Needs Full Access'**
  String get deviceVirtualDisplayNeedsFullAccess;

  /// No description provided for @deviceVirtualDisplayVersion.
  ///
  /// In en, this message translates to:
  /// **'Virtual Display Driver {version}'**
  String deviceVirtualDisplayVersion(String version);

  /// No description provided for @deviceVirtualDisplayInstall.
  ///
  /// In en, this message translates to:
  /// **'Install Virtual Display'**
  String get deviceVirtualDisplayInstall;

  /// No description provided for @deviceVirtualDisplayUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update Virtual Display'**
  String get deviceVirtualDisplayUpdate;

  /// No description provided for @deviceVirtualDisplayAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked it to install the virtual display.'**
  String get deviceVirtualDisplayAsked;

  /// No description provided for @vdDone.
  ///
  /// In en, this message translates to:
  /// **'Virtual display installed'**
  String get vdDone;

  /// No description provided for @vdFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t install the virtual display'**
  String get vdFailed;

  /// No description provided for @activityUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get activityUndo;

  /// No description provided for @activityUndone.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get activityUndone;

  /// No description provided for @activityUndoneToast.
  ///
  /// In en, this message translates to:
  /// **'Undone.'**
  String get activityUndoneToast;

  /// No description provided for @activityUndoTitle.
  ///
  /// In en, this message translates to:
  /// **'Undo This Change?'**
  String get activityUndoTitle;

  /// No description provided for @activityUndoBody.
  ///
  /// In en, this message translates to:
  /// **'It puts things back as they were, if nothing has changed them since.'**
  String get activityUndoBody;

  /// No description provided for @evUndid.
  ///
  /// In en, this message translates to:
  /// **'{who} undid a change'**
  String evUndid(String who);

  /// No description provided for @evUndidDevice.
  ///
  /// In en, this message translates to:
  /// **'{who} undid a change to {pc}'**
  String evUndidDevice(String who, String pc);

  /// No description provided for @updSentSilent.
  ///
  /// In en, this message translates to:
  /// **'Update sent. This agent is too old to report progress; it restarts by itself when done.'**
  String get updSentSilent;

  /// No description provided for @settingsVideoCodec.
  ///
  /// In en, this message translates to:
  /// **'Video Codec'**
  String get settingsVideoCodec;

  /// No description provided for @settingsVideoCodecBody.
  ///
  /// In en, this message translates to:
  /// **'For Periscope computers. H.265 sends the same picture in less bandwidth where this device and the computer both support it; if it won\'t decode here, H.264 takes over by itself.'**
  String get settingsVideoCodecBody;

  /// No description provided for @settingsVideoCodecH264.
  ///
  /// In en, this message translates to:
  /// **'H.264'**
  String get settingsVideoCodecH264;

  /// No description provided for @settingsVideoCodecAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic (H.265 where possible)'**
  String get settingsVideoCodecAuto;

  /// No description provided for @evAgentUpdated.
  ///
  /// In en, this message translates to:
  /// **'{computer} updated its agent (build {build})'**
  String evAgentUpdated(String computer, String build);

  /// No description provided for @sessionSlowHint.
  ///
  /// In en, this message translates to:
  /// **'Taking longer than usual. {computer} might be asleep or offline, or a network between you is blocking direct connections.'**
  String sessionSlowHint(String computer);

  /// No description provided for @serverHaveLink.
  ///
  /// In en, this message translates to:
  /// **'I Have an Invite or Reset Link'**
  String get serverHaveLink;

  /// No description provided for @serverSetupThis.
  ///
  /// In en, this message translates to:
  /// **'Set Up This New Server'**
  String get serverSetupThis;

  /// No description provided for @serverSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Set Up This Server'**
  String get serverSetupTitle;

  /// No description provided for @serverSetupBody.
  ///
  /// In en, this message translates to:
  /// **'This server has no accounts yet. The setup code is in its log; the account you make is its first admin.'**
  String get serverSetupBody;

  /// No description provided for @serverSetupCode.
  ///
  /// In en, this message translates to:
  /// **'Setup Code'**
  String get serverSetupCode;

  /// No description provided for @serverLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Use an Invite or Reset Link'**
  String get serverLinkTitle;

  /// No description provided for @serverLinkResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a New Password'**
  String get serverLinkResetTitle;

  /// No description provided for @serverLinkBody.
  ///
  /// In en, this message translates to:
  /// **'Paste the link you were sent. It looks like https://your-server/invite/… or https://your-server/reset/…, or https://your-server/connect/… for a helper invite.'**
  String get serverLinkBody;

  /// No description provided for @serverLinkField.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get serverLinkField;

  /// No description provided for @serverLinkBad.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t an invite or reset link from a Periscope server. Paste the whole link.'**
  String get serverLinkBad;

  /// No description provided for @serverLinkResetSignIn.
  ///
  /// In en, this message translates to:
  /// **'Your new password is set. Sign in with it and your authenticator code.'**
  String get serverLinkResetSignIn;

  /// No description provided for @serverLinkResetDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Password Set'**
  String get serverLinkResetDoneTitle;

  /// No description provided for @serverLinkUsed.
  ///
  /// In en, this message translates to:
  /// **'This link was used already. Ask {by} for a new one.'**
  String serverLinkUsed(String by);

  /// No description provided for @serverLinkExpired.
  ///
  /// In en, this message translates to:
  /// **'This link has run out. Ask {by} for a new one.'**
  String serverLinkExpired(String by);

  /// No description provided for @serverLinkInvitedBody.
  ///
  /// In en, this message translates to:
  /// **'{by} invited you. Choose how you\'ll sign in.'**
  String serverLinkInvitedBody(String by);

  /// No description provided for @serverLinkResetBody.
  ///
  /// In en, this message translates to:
  /// **'For {person}. You\'re signed out everywhere else once it\'s set.'**
  String serverLinkResetBody(String person);

  /// No description provided for @serverLinkCreateAccount.
  ///
  /// In en, this message translates to:
  /// **'Create Account'**
  String get serverLinkCreateAccount;

  /// No description provided for @serverLinkSetPassword.
  ///
  /// In en, this message translates to:
  /// **'Set Password'**
  String get serverLinkSetPassword;

  /// No description provided for @serverYourName.
  ///
  /// In en, this message translates to:
  /// **'Your Name'**
  String get serverYourName;

  /// No description provided for @serverNewPassword.
  ///
  /// In en, this message translates to:
  /// **'New Password'**
  String get serverNewPassword;

  /// No description provided for @serverPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get serverPasswordLabel;

  /// No description provided for @serverPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters.'**
  String get serverPasswordHint;

  /// No description provided for @commonContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get commonContinue;

  /// No description provided for @adminWebTerminal.
  ///
  /// In en, this message translates to:
  /// **'Web Terminal and Remote Desktops'**
  String get adminWebTerminal;

  /// No description provided for @adminWebTerminalBody.
  ///
  /// In en, this message translates to:
  /// **'Lets people open an SSH terminal, or a VNC or RDP desktop, to their saved hosts from the web console (under Computers). The server makes the connection, so it can reach anything the server can: turn it on only if everyone who signs in may do that.'**
  String get adminWebTerminalBody;

  /// No description provided for @adminWebTerminalLocked.
  ///
  /// In en, this message translates to:
  /// **'Set by PERISCOPE_WEB_TERMINAL on the server.'**
  String get adminWebTerminalLocked;

  /// No description provided for @adminBlockInput.
  ///
  /// In en, this message translates to:
  /// **'Block Keyboard and Mouse'**
  String get adminBlockInput;

  /// No description provided for @adminBlockInputBody.
  ///
  /// In en, this message translates to:
  /// **'Lets a computer\'s owner and admins block its keyboard and mouse while they help. Ctrl+Alt+Del at the computer always takes them back. Never on a computer someone is being helped on.'**
  String get adminBlockInputBody;

  /// No description provided for @adminPrivacyMode.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode'**
  String get adminPrivacyMode;

  /// No description provided for @adminPrivacyModeBody.
  ///
  /// In en, this message translates to:
  /// **'Lets a computer\'s owner and admins hide its screens while they work on it, holding its keyboard, mouse and sound. It locks when they leave, and Ctrl+Alt+Del at the computer always ends it. Windows 10 (2004) and later, with the agent as a service. Never on a computer someone is being helped on.'**
  String get adminPrivacyModeBody;

  /// No description provided for @adminPictures.
  ///
  /// In en, this message translates to:
  /// **'Computer Pictures'**
  String get adminPictures;

  /// No description provided for @adminPicturesBody.
  ///
  /// In en, this message translates to:
  /// **'Keep each computer\'s last picture, from the browser viewer and the app, and show it on the Computers page. Only people who can connect to a computer see its picture. Turning this off deletes them all.'**
  String get adminPicturesBody;

  /// No description provided for @adminAboutData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get adminAboutData;

  /// No description provided for @adminAboutDataValue.
  ///
  /// In en, this message translates to:
  /// **'{folder} ({size})'**
  String adminAboutDataValue(String folder, String size);

  /// No description provided for @adminAboutBuilds.
  ///
  /// In en, this message translates to:
  /// **'Agent Builds'**
  String get adminAboutBuilds;

  /// No description provided for @adminServerLog.
  ///
  /// In en, this message translates to:
  /// **'Server Log'**
  String get adminServerLog;

  /// No description provided for @adminServerLogBody.
  ///
  /// In en, this message translates to:
  /// **'What the server wrote lately, every wake included'**
  String get adminServerLogBody;

  /// No description provided for @serverLogIntro.
  ///
  /// In en, this message translates to:
  /// **'The latest lines the server wrote, newest at the bottom: every wake (who asked, the MAC and address it went to, the route and what came of it), web terminals and desktops, and errors. Kept in memory only, so a restart clears it. Share it when asking for help with something that doesn\'t work.'**
  String get serverLogIntro;

  /// No description provided for @serverLogFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get serverLogFilter;

  /// No description provided for @serverLogWakeOnly.
  ///
  /// In en, this message translates to:
  /// **'Wake Only'**
  String get serverLogWakeOnly;

  /// No description provided for @serverLogRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get serverLogRefresh;

  /// No description provided for @serverLogCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get serverLogCopy;

  /// No description provided for @serverLogShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get serverLogShare;

  /// No description provided for @serverLogSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get serverLogSave;

  /// No description provided for @serverLogCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get serverLogCopied;

  /// No description provided for @serverLogCopiedPart.
  ///
  /// In en, this message translates to:
  /// **'Copied the newest part. The whole log is too big for this device\'s clipboard: use Share or Save for all of it.'**
  String get serverLogCopiedPart;

  /// No description provided for @serverLogCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy the log. Use Share or Save instead.'**
  String get serverLogCopyFailed;

  /// No description provided for @serverLogShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t share the log.'**
  String get serverLogShareFailed;

  /// No description provided for @serverLogSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved: {name}'**
  String serverLogSaved(String name);

  /// No description provided for @serverLogSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the log.'**
  String get serverLogSaveFailed;

  /// No description provided for @serverLogNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged since the server started.'**
  String get serverLogNone;

  /// No description provided for @serverLogNoWakes.
  ///
  /// In en, this message translates to:
  /// **'No wakes since the server started.'**
  String get serverLogNoWakes;

  /// No description provided for @serverLogNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No lines match.'**
  String get serverLogNoMatch;

  /// No description provided for @serverLogLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line} other{{count} lines}}'**
  String serverLogLines(int count);

  /// No description provided for @agentLogTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent Log'**
  String get agentLogTitle;

  /// No description provided for @agentLogNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing logged yet.'**
  String get agentLogNone;

  /// No description provided for @agentLogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent Logs'**
  String get agentLogsTitle;

  /// No description provided for @agentLogsIntro.
  ///
  /// In en, this message translates to:
  /// **'What the agent on {name} logged: one log for each session, and one for the time between them. Pick one to read it.'**
  String agentLogsIntro(String name);

  /// No description provided for @agentLogsNone.
  ///
  /// In en, this message translates to:
  /// **'No logs yet.'**
  String get agentLogsNone;

  /// No description provided for @agentLogReadIntro.
  ///
  /// In en, this message translates to:
  /// **'{detail}. Newest at the bottom. Share it with whoever\'s helping you.'**
  String agentLogReadIntro(String detail);

  /// No description provided for @agentLogSession.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get agentLogSession;

  /// No description provided for @agentLogSessionWith.
  ///
  /// In en, this message translates to:
  /// **'Session with {names}'**
  String agentLogSessionWith(String names);

  /// No description provided for @agentLogBetween.
  ///
  /// In en, this message translates to:
  /// **'Between Sessions'**
  String get agentLogBetween;

  /// No description provided for @agentLogOutput.
  ///
  /// In en, this message translates to:
  /// **'Other Output'**
  String get agentLogOutput;

  /// No description provided for @agentLogToday.
  ///
  /// In en, this message translates to:
  /// **'Today {time}'**
  String agentLogToday(String time);

  /// No description provided for @agentLogYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String agentLogYesterday(String time);

  /// No description provided for @agentLogUnderMinute.
  ///
  /// In en, this message translates to:
  /// **'Under 1 min'**
  String get agentLogUnderMinute;

  /// No description provided for @agentLogMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n} min'**
  String agentLogMinutes(int n);

  /// No description provided for @agentLogHours.
  ///
  /// In en, this message translates to:
  /// **'{h} h'**
  String agentLogHours(int h);

  /// No description provided for @agentLogHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{h} h {m} min'**
  String agentLogHoursMinutes(int h, int m);

  /// No description provided for @agentLogSoFar.
  ///
  /// In en, this message translates to:
  /// **'{length} so far'**
  String agentLogSoFar(String length);

  /// No description provided for @agentLogKb.
  ///
  /// In en, this message translates to:
  /// **'{n} KB'**
  String agentLogKb(int n);

  /// No description provided for @agentLogDetailed.
  ///
  /// In en, this message translates to:
  /// **'Detailed'**
  String get agentLogDetailed;

  /// No description provided for @agentLogNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get agentLogNow;

  /// No description provided for @evSyncDeleted.
  ///
  /// In en, this message translates to:
  /// **'{who} deleted their synced connections'**
  String evSyncDeleted(String who);

  /// No description provided for @syncTitle.
  ///
  /// In en, this message translates to:
  /// **'Synced Connections'**
  String get syncTitle;

  /// No description provided for @syncFooter.
  ///
  /// In en, this message translates to:
  /// **'Your connections are encrypted here with a sync passphrase before they leave this device. The server and its admins can\'t read them. A forgotten passphrase can\'t be recovered.'**
  String get syncFooter;

  /// No description provided for @syncBackUp.
  ///
  /// In en, this message translates to:
  /// **'Sync to the Server'**
  String get syncBackUp;

  /// No description provided for @syncBackUpBody.
  ///
  /// In en, this message translates to:
  /// **'Keep an encrypted copy of your connections on the server.'**
  String get syncBackUpBody;

  /// No description provided for @syncBackUpNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get syncBackUpNow;

  /// No description provided for @syncPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Sync Passphrase'**
  String get syncPassphrase;

  /// No description provided for @syncBackedUp.
  ///
  /// In en, this message translates to:
  /// **'Synced to the server (version {version}).'**
  String syncBackedUp(int version);

  /// No description provided for @syncRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore from the Server'**
  String get syncRestore;

  /// No description provided for @syncRestoreBody.
  ///
  /// In en, this message translates to:
  /// **'Bring your connections back from the server, the latest or an earlier version.'**
  String get syncRestoreBody;

  /// No description provided for @syncNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get syncNewest;

  /// No description provided for @syncNothingTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing on the Server'**
  String get syncNothingTitle;

  /// No description provided for @syncNothingBody.
  ///
  /// In en, this message translates to:
  /// **'No copy of your connections is kept on this server yet. Use Sync to the Server first.'**
  String get syncNothingBody;

  /// No description provided for @syncConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Another Device Backed Up Since'**
  String get syncConflictTitle;

  /// No description provided for @syncConflictBody.
  ///
  /// In en, this message translates to:
  /// **'{device} backed up to the server on {when}. Restoring that first keeps what it has. Overwriting replaces it with this device\'s copy (it stays among the earlier versions).'**
  String syncConflictBody(String device, String when);

  /// No description provided for @syncOverwrite.
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get syncOverwrite;

  /// No description provided for @syncDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete from the Server'**
  String get syncDelete;

  /// No description provided for @syncDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Remove every version kept for you and stop syncing on every device. Each device keeps its own connections; your hosts in the web console and copies in server backups aren\'t touched.'**
  String get syncDeleteBody;

  /// No description provided for @syncDeleteSure.
  ///
  /// In en, this message translates to:
  /// **'Every version of your connections kept on the server is deleted. Syncing stops on this device now and on your other devices at their next sync, so nothing puts it back. The connections on your devices stay. Not deleted: your hosts in the web console (Show My Hosts in the Web Console keeps those; delete them there), and the copies inside the server\'s own backups, until an admin removes those backups.'**
  String get syncDeleteSure;

  /// No description provided for @syncDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted from the server. Syncing is off on this device; your other devices turn it off at their next sync.'**
  String get syncDeleted;

  /// No description provided for @syncDeletedElsewhere.
  ///
  /// In en, this message translates to:
  /// **'Your synced connections were deleted from the server on another device, so syncing was turned off here. This device keeps its connections. Turn it on again to start a new synced copy.'**
  String get syncDeletedElsewhere;

  /// No description provided for @syncPassphraseChanged.
  ///
  /// In en, this message translates to:
  /// **'The sync passphrase was changed on {device} on {when}. Turn syncing off and on again here with the new one.'**
  String syncPassphraseChanged(String device, String when);

  /// No description provided for @syncHeld.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Host Kept} other{{count} Hosts Kept}}'**
  String syncHeld(int count);

  /// No description provided for @syncHeldBody.
  ///
  /// In en, this message translates to:
  /// **'Gone from the server all at once without being deleted on another device (a server restored from an older backup does this), so they stay here and went back to the server: {names}. Delete any you don\'t want.'**
  String syncHeldBody(String names);

  /// No description provided for @syncChangePassphrase.
  ///
  /// In en, this message translates to:
  /// **'Change Sync Passphrase'**
  String get syncChangePassphrase;

  /// No description provided for @syncChangePassphraseBody.
  ///
  /// In en, this message translates to:
  /// **'Encrypt what the server keeps with a new passphrase. Your other devices ask for it at their next sync. Earlier versions on the server are deleted, since the old passphrase opens them.'**
  String get syncChangePassphraseBody;

  /// No description provided for @syncCurrentPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Current Sync Passphrase'**
  String get syncCurrentPassphrase;

  /// No description provided for @syncNewPassphrase.
  ///
  /// In en, this message translates to:
  /// **'New Sync Passphrase'**
  String get syncNewPassphrase;

  /// No description provided for @syncPassphraseChangedHere.
  ///
  /// In en, this message translates to:
  /// **'Sync passphrase changed. Enter the new one on your other devices.'**
  String get syncPassphraseChangedHere;

  /// No description provided for @syncCurrentWrong.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t the passphrase of what the server keeps.'**
  String get syncCurrentWrong;

  /// No description provided for @syncBackUpUsesPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Uses this device\'s sync passphrase. To change it for every device, use Change Sync Passphrase.'**
  String get syncBackUpUsesPassphrase;

  /// No description provided for @syncBackUpNotOpened.
  ///
  /// In en, this message translates to:
  /// **'That passphrase doesn\'t open the copy on the server, which your other devices use. Enter the one they use, or use Change Sync Passphrase to replace it.'**
  String get syncBackUpNotOpened;

  /// No description provided for @syncWrongPassphrase.
  ///
  /// In en, this message translates to:
  /// **'The sync passphrase doesn\'t open what\'s on the server. Enter it again in Account > Synced Connections.'**
  String get syncWrongPassphrase;

  /// No description provided for @syncDamaged.
  ///
  /// In en, this message translates to:
  /// **'What the server keeps couldn\'t be read.'**
  String get syncDamaged;

  /// No description provided for @syncNeedsPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Enter the sync passphrase again in Account > Synced Connections.'**
  String get syncNeedsPassphrase;

  /// No description provided for @syncOff.
  ///
  /// In en, this message translates to:
  /// **'This server doesn\'t keep synced connections.'**
  String get syncOff;

  /// No description provided for @syncAuto.
  ///
  /// In en, this message translates to:
  /// **'Keep in Sync Automatically'**
  String get syncAuto;

  /// No description provided for @syncAutoBody.
  ///
  /// In en, this message translates to:
  /// **'Merge changes with the server after you make them, when the app opens and every few minutes. A host changed on two devices keeps the server\'s version until you choose.'**
  String get syncAutoBody;

  /// No description provided for @syncStatusAt.
  ///
  /// In en, this message translates to:
  /// **'Synced {when}'**
  String syncStatusAt(String when);

  /// No description provided for @syncStatusBusy.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncStatusBusy;

  /// No description provided for @syncStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Not synced: {why}'**
  String syncStatusFailed(String why);

  /// No description provided for @syncTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn On'**
  String get syncTurnOn;

  /// No description provided for @syncOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Connections Are on This Server'**
  String get syncOfferTitle;

  /// No description provided for @syncOfferBody.
  ///
  /// In en, this message translates to:
  /// **'{device} backed them up on {when}. Turn on sync to bring them to this device with your sync passphrase, and keep them in step.'**
  String syncOfferBody(String device, String when);

  /// No description provided for @syncOfferYes.
  ///
  /// In en, this message translates to:
  /// **'Turn On Sync'**
  String get syncOfferYes;

  /// No description provided for @syncOfferNo.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get syncOfferNo;

  /// No description provided for @shareLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Share Link'**
  String get shareLinkTitle;

  /// No description provided for @shareLinkBody.
  ///
  /// In en, this message translates to:
  /// **'A link to watch {name}, for someone with no account. They see the screen, hear its sound and can\'t touch it. It stops working when time is up, and a session made through it ends then.'**
  String shareLinkBody(String name);

  /// No description provided for @shareLinkMake.
  ///
  /// In en, this message translates to:
  /// **'Make a Link'**
  String get shareLinkMake;

  /// No description provided for @shareLinkMakeBody.
  ///
  /// In en, this message translates to:
  /// **'Watch only, for a while. It\'s copied for you to send.'**
  String get shareLinkMakeBody;

  /// No description provided for @shareLinkMakeCopy.
  ///
  /// In en, this message translates to:
  /// **'Make and Copy'**
  String get shareLinkMakeCopy;

  /// No description provided for @shareLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied. Send it to whoever should watch.'**
  String get shareLinkCopied;

  /// No description provided for @shareLinkDialogBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link can watch this computer\'s screen and hear its sound until it runs out, one viewer at a time: while they\'re connected nobody else can be, you included. They can\'t use the mouse, keyboard, files or clipboard.'**
  String get shareLinkDialogBody;

  /// No description provided for @shareLinkWorksFor.
  ///
  /// In en, this message translates to:
  /// **'Works For'**
  String get shareLinkWorksFor;

  /// No description provided for @shareLinkAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask at the computer first'**
  String get shareLinkAsk;

  /// No description provided for @shareLinkAskBody.
  ///
  /// In en, this message translates to:
  /// **'Someone there allows each viewer. Turn it off for a computer nobody sits at.'**
  String get shareLinkAskBody;

  /// No description provided for @shareLinkUntil.
  ///
  /// In en, this message translates to:
  /// **'Until {when}'**
  String shareLinkUntil(String when);

  /// No description provided for @shareLinkUsesLeft.
  ///
  /// In en, this message translates to:
  /// **'{n} opens left'**
  String shareLinkUsesLeft(String n);

  /// No description provided for @shareLinkNoUsesLeft.
  ///
  /// In en, this message translates to:
  /// **'no opens left'**
  String get shareLinkNoUsesLeft;

  /// No description provided for @shareLinkInUse.
  ///
  /// In en, this message translates to:
  /// **'someone is connected now'**
  String get shareLinkInUse;

  /// No description provided for @shareLinkNoAsk.
  ///
  /// In en, this message translates to:
  /// **'no asking'**
  String get shareLinkNoAsk;

  /// No description provided for @shareLinkOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off'**
  String get shareLinkOff;

  /// No description provided for @shareFor15.
  ///
  /// In en, this message translates to:
  /// **'15 minutes'**
  String get shareFor15;

  /// No description provided for @shareFor1h.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get shareFor1h;

  /// No description provided for @shareFor8h.
  ///
  /// In en, this message translates to:
  /// **'8 hours'**
  String get shareFor8h;

  /// No description provided for @shareFor1d.
  ///
  /// In en, this message translates to:
  /// **'1 day'**
  String get shareFor1d;

  /// No description provided for @shareFor7d.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get shareFor7d;

  /// No description provided for @evShareLinkMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made a link to watch {pc}'**
  String evShareLinkMade(String who, String pc);

  /// No description provided for @evShareLinkOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off a link to {pc}'**
  String evShareLinkOff(String who, String pc);

  /// No description provided for @evFileDownloaded.
  ///
  /// In en, this message translates to:
  /// **'{who} downloaded {path} from {pc}'**
  String evFileDownloaded(String who, String path, String pc);

  /// No description provided for @evFileUploaded.
  ///
  /// In en, this message translates to:
  /// **'{who} sent a file to {path} on {pc}'**
  String evFileUploaded(String who, String path, String pc);

  /// No description provided for @evFolderMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made the folder {path} on {pc}'**
  String evFolderMade(String who, String path, String pc);

  /// No description provided for @evFileRenamed.
  ///
  /// In en, this message translates to:
  /// **'{who} renamed {from} to {to} on {pc}'**
  String evFileRenamed(String who, String from, String to, String pc);

  /// No description provided for @evFileDeleted.
  ///
  /// In en, this message translates to:
  /// **'{who} deleted {path} on {pc}'**
  String evFileDeleted(String who, String path, String pc);

  /// No description provided for @evTerminalOpened.
  ///
  /// In en, this message translates to:
  /// **'{who} opened a terminal to {host} ({as}@{address})'**
  String evTerminalOpened(String who, String host, String as, String address);

  /// No description provided for @evFilesOpened.
  ///
  /// In en, this message translates to:
  /// **'{who} opened the files on {host} ({as}@{address})'**
  String evFilesOpened(String who, String host, String as, String address);

  /// No description provided for @evWebTerminalOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on the web terminal'**
  String evWebTerminalOn(String who);

  /// No description provided for @evWebTerminalOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off the web terminal'**
  String evWebTerminalOff(String who);

  /// No description provided for @evInputBlocked.
  ///
  /// In en, this message translates to:
  /// **'{viewer} blocked the keyboard and mouse at {pc}'**
  String evInputBlocked(String viewer, String pc);

  /// No description provided for @evInputUnblocked.
  ///
  /// In en, this message translates to:
  /// **'{viewer} unblocked the keyboard and mouse at {pc}'**
  String evInputUnblocked(String viewer, String pc);

  /// No description provided for @evInputTakenBack.
  ///
  /// In en, this message translates to:
  /// **'Someone at {pc} took back its keyboard and mouse'**
  String evInputTakenBack(String pc);

  /// No description provided for @evInputUnblockedLeft.
  ///
  /// In en, this message translates to:
  /// **'The keyboard and mouse at {pc} work again: {viewer} left'**
  String evInputUnblockedLeft(String viewer, String pc);

  /// No description provided for @evInputUnblockedEnded.
  ///
  /// In en, this message translates to:
  /// **'The keyboard and mouse at {pc} work again'**
  String evInputUnblockedEnded(String pc);

  /// No description provided for @evBlockInputOn.
  ///
  /// In en, this message translates to:
  /// **'{who} let owners and admins block keyboards and mice'**
  String evBlockInputOn(String who);

  /// No description provided for @evBlockInputOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off blocking keyboards and mice'**
  String evBlockInputOff(String who);

  /// No description provided for @evPrivacyStarted.
  ///
  /// In en, this message translates to:
  /// **'{viewer} turned on Privacy Mode at {pc}'**
  String evPrivacyStarted(String viewer, String pc);

  /// No description provided for @evPrivacyEnded.
  ///
  /// In en, this message translates to:
  /// **'{viewer} turned off Privacy Mode at {pc}'**
  String evPrivacyEnded(String viewer, String pc);

  /// No description provided for @evPrivacyEndedThere.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode ended at {pc} with Ctrl+Alt+Del there, and it locked'**
  String evPrivacyEndedThere(String pc);

  /// No description provided for @evPrivacyEndedLeft.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode ended as {viewer} left {pc}, which locked first'**
  String evPrivacyEndedLeft(String viewer, String pc);

  /// No description provided for @evPrivacyEndedDropped.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode ended as {viewer}\'s connection to {pc} dropped and didn\'t come back; it locked first'**
  String evPrivacyEndedDropped(String viewer, String pc);

  /// No description provided for @evPrivacyEndedStopped.
  ///
  /// In en, this message translates to:
  /// **'Privacy Mode ended as the agent on {pc} stopped; it locked first'**
  String evPrivacyEndedStopped(String pc);

  /// No description provided for @evForwardStarted.
  ///
  /// In en, this message translates to:
  /// **'{viewer} forwarded port {local} to {target} on {pc}'**
  String evForwardStarted(
    String viewer,
    String local,
    String target,
    String pc,
  );

  /// No description provided for @evForwardStartedAt.
  ///
  /// In en, this message translates to:
  /// **'{viewer} forwarded port {local} to {target} ({addresses}) on {pc}'**
  String evForwardStartedAt(
    String viewer,
    String local,
    String target,
    String addresses,
    String pc,
  );

  /// No description provided for @evForwardStopped.
  ///
  /// In en, this message translates to:
  /// **'{viewer} stopped forwarding port {local} to {target} on {pc}'**
  String evForwardStopped(
    String viewer,
    String local,
    String target,
    String pc,
  );

  /// No description provided for @evPrinted.
  ///
  /// In en, this message translates to:
  /// **'{viewer} printed {name} from {pc}'**
  String evPrinted(String viewer, String name, String pc);

  /// No description provided for @evPrintedPages.
  ///
  /// In en, this message translates to:
  /// **'{viewer} printed {name} ({count, plural, =1{1 page} other{{count} pages}}) from {pc}'**
  String evPrintedPages(String viewer, String name, int count, String pc);

  /// No description provided for @evSessionJoined.
  ///
  /// In en, this message translates to:
  /// **'{viewer} joined the session on {pc}'**
  String evSessionJoined(String viewer, String pc);

  /// No description provided for @evControlAsked.
  ///
  /// In en, this message translates to:
  /// **'{viewer} asked for control of {pc}'**
  String evControlAsked(String viewer, String pc);

  /// No description provided for @evControlGiven.
  ///
  /// In en, this message translates to:
  /// **'{by} gave control of {pc} to {viewer}'**
  String evControlGiven(String by, String pc, String viewer);

  /// No description provided for @evControlTaken.
  ///
  /// In en, this message translates to:
  /// **'{viewer} took control of {pc}'**
  String evControlTaken(String viewer, String pc);

  /// No description provided for @evControlReleased.
  ///
  /// In en, this message translates to:
  /// **'{viewer} stopped controlling {pc}'**
  String evControlReleased(String viewer, String pc);

  /// No description provided for @evViewerRemoved.
  ///
  /// In en, this message translates to:
  /// **'{by} removed {viewer} from {pc}'**
  String evViewerRemoved(String by, String viewer, String pc);

  /// No description provided for @evPrivacyModeOn.
  ///
  /// In en, this message translates to:
  /// **'{who} let owners and admins use Privacy Mode'**
  String evPrivacyModeOn(String who);

  /// No description provided for @evPrivacyModeOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off Privacy Mode'**
  String evPrivacyModeOff(String who);

  /// No description provided for @evPicturesOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on computer pictures'**
  String evPicturesOn(String who);

  /// No description provided for @evPicturesOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off computer pictures and deleted them'**
  String evPicturesOff(String who);

  /// No description provided for @evRemoteDesktopOpened.
  ///
  /// In en, this message translates to:
  /// **'{who} opened the remote desktop {host}'**
  String evRemoteDesktopOpened(String who, String host);

  /// No description provided for @syncWeb.
  ///
  /// In en, this message translates to:
  /// **'Show My Hosts in the Web Console'**
  String get syncWeb;

  /// No description provided for @syncWebBody.
  ///
  /// In en, this message translates to:
  /// **'Keeps your SSH, VNC and RDP hosts and the ones saved in the server\'s web console the same list, both ways. The server sees where each host is and its user name, never passwords or keys.'**
  String get syncWebBody;

  /// No description provided for @statsDropped.
  ///
  /// In en, this message translates to:
  /// **'Dropped'**
  String get statsDropped;

  /// No description provided for @statsGaps.
  ///
  /// In en, this message translates to:
  /// **'Gaps'**
  String get statsGaps;

  /// No description provided for @statsDecode.
  ///
  /// In en, this message translates to:
  /// **'Decode'**
  String get statsDecode;

  /// No description provided for @statsWhyDecode.
  ///
  /// In en, this message translates to:
  /// **'This device can\'t decode as fast as pictures arrive: a lower frame rate or a smaller picture helps.'**
  String get statsWhyDecode;

  /// No description provided for @syncConflicts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Change to Review} other{{count} Changes to Review}}'**
  String syncConflicts(int count);

  /// No description provided for @syncConflictsBody.
  ///
  /// In en, this message translates to:
  /// **'A host was changed here and on the server. The server\'s version is in place until you choose.'**
  String get syncConflictsBody;

  /// No description provided for @syncConflictsTitle.
  ///
  /// In en, this message translates to:
  /// **'Changes to Review'**
  String get syncConflictsTitle;

  /// No description provided for @syncConflictsNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing to review.'**
  String get syncConflictsNone;

  /// No description provided for @syncConflictsIntro.
  ///
  /// In en, this message translates to:
  /// **'These hosts were changed here and on the server since they last matched. The server\'s version is in place now. Choose what to keep.'**
  String get syncConflictsIntro;

  /// No description provided for @syncConflictThis.
  ///
  /// In en, this message translates to:
  /// **'this device'**
  String get syncConflictThis;

  /// No description provided for @syncConflictServer.
  ///
  /// In en, this message translates to:
  /// **'server'**
  String get syncConflictServer;

  /// No description provided for @syncKeepMine.
  ///
  /// In en, this message translates to:
  /// **'Use This Device\'s'**
  String get syncKeepMine;

  /// No description provided for @syncKeepServer.
  ///
  /// In en, this message translates to:
  /// **'Use the Server\'s'**
  String get syncKeepServer;

  /// No description provided for @syncKeepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep Both'**
  String get syncKeepBoth;

  /// No description provided for @syncAppSettings.
  ///
  /// In en, this message translates to:
  /// **'Sync App Settings'**
  String get syncAppSettings;

  /// No description provided for @syncAppSettingsBody.
  ///
  /// In en, this message translates to:
  /// **'Keeps your look, wake, session and terminal choices the same on every device you sync, the newest choice winning. Things that depend on a device (text and terminal font size, touch aids, folders, the app lock, the account signed in) stay per device.'**
  String get syncAppSettingsBody;

  /// No description provided for @hostsGroupShare.
  ///
  /// In en, this message translates to:
  /// **'Share Hosts in Group'**
  String get hostsGroupShare;

  /// No description provided for @shareFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Share {name}'**
  String shareFolderTitle(String name);

  /// No description provided for @shareFolderBody.
  ///
  /// In en, this message translates to:
  /// **'Everyone you share this group with can open every host in it in the web console, including ones you add later, with their own password.'**
  String get shareFolderBody;

  /// No description provided for @shareFolderEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone on this server'**
  String get shareFolderEveryone;

  /// No description provided for @shareHostBody.
  ///
  /// In en, this message translates to:
  /// **'People you share this host with can open it, in the web console and in the app. Each types their own password.'**
  String get shareHostBody;

  /// No description provided for @hostsSharedWithYou.
  ///
  /// In en, this message translates to:
  /// **'Shared With You'**
  String get hostsSharedWithYou;

  /// No description provided for @hostSharedBy.
  ///
  /// In en, this message translates to:
  /// **'Shared by {owner}'**
  String hostSharedBy(String owner);

  /// No description provided for @hostBelongsTo.
  ///
  /// In en, this message translates to:
  /// **'Belongs to {owner}'**
  String hostBelongsTo(String owner);

  /// No description provided for @hostsSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get hostsSelect;

  /// No description provided for @hostEndHelpSession.
  ///
  /// In en, this message translates to:
  /// **'End Help Session'**
  String get hostEndHelpSession;

  /// No description provided for @hostsSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select All'**
  String get hostsSelectAll;

  /// No description provided for @hostsHelpSessions.
  ///
  /// In en, this message translates to:
  /// **'Help Sessions'**
  String get hostsHelpSessions;

  /// No description provided for @hostsOwnersComputers.
  ///
  /// In en, this message translates to:
  /// **'{owner}\'s Computers'**
  String hostsOwnersComputers(String owner);

  /// No description provided for @hostsAddChoose.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get hostsAddChoose;

  /// No description provided for @hostsAddComputerBody.
  ///
  /// In en, this message translates to:
  /// **'Install Periscope on it: the best picture, from anywhere.'**
  String get hostsAddComputerBody;

  /// No description provided for @hostsAddHostBody.
  ///
  /// In en, this message translates to:
  /// **'An RDP, VNC or SSH machine, with nothing to install.'**
  String get hostsAddHostBody;

  /// No description provided for @hostsImportBody.
  ///
  /// In en, this message translates to:
  /// **'Exported from this app or another, or a Periscope backup.'**
  String get hostsImportBody;

  /// No description provided for @hostsFindOnNetwork.
  ///
  /// In en, this message translates to:
  /// **'Find on This Network'**
  String get hostsFindOnNetwork;

  /// No description provided for @hostsFindOnNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'Machines answering on this network, to add.'**
  String get hostsFindOnNetworkBody;

  /// No description provided for @statusAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get statusAll;

  /// No description provided for @statusInUse.
  ///
  /// In en, this message translates to:
  /// **'In Use'**
  String get statusInUse;

  /// No description provided for @hostsStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get hostsStatus;

  /// No description provided for @hostShared.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get hostShared;

  /// No description provided for @hostSharedReadOnly.
  ///
  /// In en, this message translates to:
  /// **'{owner} shared this host with you. Save a copy to change it.'**
  String hostSharedReadOnly(String owner);

  /// No description provided for @hostSaveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save a Copy'**
  String get hostSaveCopy;

  /// No description provided for @hostSavedCopy.
  ///
  /// In en, this message translates to:
  /// **'Saved a copy of {name} to your hosts.'**
  String hostSavedCopy(String name);

  /// No description provided for @deviceFeatures.
  ///
  /// In en, this message translates to:
  /// **'Features'**
  String get deviceFeatures;

  /// No description provided for @serverAddressesTitle.
  ///
  /// In en, this message translates to:
  /// **'Server Addresses'**
  String get serverAddressesTitle;

  /// No description provided for @serverAddressHomeLabel.
  ///
  /// In en, this message translates to:
  /// **'Home Address'**
  String get serverAddressHomeLabel;

  /// No description provided for @serverAddressRemoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Remote Address'**
  String get serverAddressRemoteLabel;

  /// No description provided for @serverAddressHomeHint.
  ///
  /// In en, this message translates to:
  /// **'http://192.168.1.10:8080'**
  String get serverAddressHomeHint;

  /// No description provided for @serverAddressRemoteHint.
  ///
  /// In en, this message translates to:
  /// **'https://periscope.example.com'**
  String get serverAddressRemoteHint;

  /// No description provided for @serverAddressHelp.
  ///
  /// In en, this message translates to:
  /// **'Periscope uses the Home address on your home network and the Remote address everywhere else, switching by itself. Leave Home blank to always use the Remote address.'**
  String get serverAddressHelp;

  /// No description provided for @serverAddressHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get serverAddressHome;

  /// No description provided for @serverAddressRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote'**
  String get serverAddressRemote;

  /// No description provided for @serverSignedOutAt.
  ///
  /// In en, this message translates to:
  /// **'{address} says this device is signed out.'**
  String serverSignedOutAt(String address);

  /// No description provided for @serverSignedOutTitle.
  ///
  /// In en, this message translates to:
  /// **'Signed Out'**
  String get serverSignedOutTitle;

  /// No description provided for @serverSignedOutBody.
  ///
  /// In en, this message translates to:
  /// **'{address} no longer accepts this device\'s sign-in. Sign in again; your hosts and settings stay as they are.'**
  String serverSignedOutBody(String address);

  /// No description provided for @serverSignInAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign In Again'**
  String get serverSignInAgain;

  /// No description provided for @serverGroup.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get serverGroup;

  /// No description provided for @serverBannerSignedOut.
  ///
  /// In en, this message translates to:
  /// **'{server} has signed this device out.'**
  String serverBannerSignedOut(String server);

  /// No description provided for @serverBannerOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach {server}.'**
  String serverBannerOffline(String server);

  /// No description provided for @hostComputerPage.
  ///
  /// In en, this message translates to:
  /// **'Computer Page'**
  String get hostComputerPage;

  /// No description provided for @filesHomeServer.
  ///
  /// In en, this message translates to:
  /// **'On {server}'**
  String filesHomeServer(String server);

  /// No description provided for @hostAlsoSaved.
  ///
  /// In en, this message translates to:
  /// **'Also Saved on This Device'**
  String get hostAlsoSaved;

  /// No description provided for @hostViaServer.
  ///
  /// In en, this message translates to:
  /// **'Connect Through {server}'**
  String hostViaServer(String server);

  /// No description provided for @hostViaServerBody.
  ///
  /// In en, this message translates to:
  /// **'{name} is on, and reachable from anywhere'**
  String hostViaServerBody(String name);

  /// No description provided for @editorWebPrivate.
  ///
  /// In en, this message translates to:
  /// **'Keep Off the Web Console'**
  String get editorWebPrivate;

  /// No description provided for @editorWebPrivateBody.
  ///
  /// In en, this message translates to:
  /// **'Don\'t show this host in the server\'s web console, for one only this device can reach or one you\'d rather the server not list.'**
  String get editorWebPrivateBody;

  /// No description provided for @syncWebOfferTitle.
  ///
  /// In en, this message translates to:
  /// **'Show Your Hosts in the Web Console?'**
  String get syncWebOfferTitle;

  /// No description provided for @syncWebOfferBody.
  ///
  /// In en, this message translates to:
  /// **'Open your SSH, VNC and RDP hosts from the browser too. The server sees where each host is and its user name, never passwords or keys, and it makes the connection itself, so it has to be able to reach them. Keep any host off with Keep Off the Web Console in its settings. You can change this in Account > Synced Connections.'**
  String get syncWebOfferBody;

  /// No description provided for @syncWebOfferNo.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get syncWebOfferNo;

  /// No description provided for @syncWebOfferYes.
  ///
  /// In en, this message translates to:
  /// **'Show My Hosts'**
  String get syncWebOfferYes;

  /// No description provided for @evBackupScheduled.
  ///
  /// In en, this message translates to:
  /// **'The server made a scheduled backup'**
  String get evBackupScheduled;

  /// No description provided for @evBackupMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made a backup'**
  String evBackupMade(String who);

  /// No description provided for @evBackupOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off scheduled backups'**
  String evBackupOff(String who);

  /// No description provided for @evBackupSchedule.
  ///
  /// In en, this message translates to:
  /// **'{who} set backups to {schedule} at {time} {zone}, keeping {keep}'**
  String evBackupSchedule(
    String who,
    String schedule,
    String time,
    String zone,
    String keep,
  );

  /// No description provided for @evBackupDeleted.
  ///
  /// In en, this message translates to:
  /// **'{who} deleted a backup'**
  String evBackupDeleted(String who);

  /// No description provided for @evBackupRestored.
  ///
  /// In en, this message translates to:
  /// **'{who} restored the server from a backup ({name})'**
  String evBackupRestored(String who, String name);

  /// No description provided for @evBackupTokenMade.
  ///
  /// In en, this message translates to:
  /// **'{who} made a token for copies elsewhere'**
  String evBackupTokenMade(String who);

  /// No description provided for @evBackupTokenReplaced.
  ///
  /// In en, this message translates to:
  /// **'{who} made a new token for copies elsewhere (the old one stopped working)'**
  String evBackupTokenReplaced(String who);

  /// No description provided for @evBackupTokenOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off copies elsewhere'**
  String evBackupTokenOff(String who);

  /// No description provided for @evBackupPulled.
  ///
  /// In en, this message translates to:
  /// **'A backup was fetched with the token for copies elsewhere'**
  String get evBackupPulled;

  /// No description provided for @evBackupDownloaded.
  ///
  /// In en, this message translates to:
  /// **'{who} downloaded a backup ({name})'**
  String evBackupDownloaded(String who, String name);

  /// No description provided for @evBackupDownloadedLocked.
  ///
  /// In en, this message translates to:
  /// **'{who} downloaded a backup, locked with a passphrase ({name})'**
  String evBackupDownloadedLocked(String who, String name);

  /// No description provided for @evJoinedSso.
  ///
  /// In en, this message translates to:
  /// **'{who} joined, as {role}, added by {sso}'**
  String evJoinedSso(String who, String role, String sso);

  /// No description provided for @evRoleBySso.
  ///
  /// In en, this message translates to:
  /// **'{person} was made {role} by a claim from {sso}'**
  String evRoleBySso(String person, String role, String sso);

  /// No description provided for @mhTitle.
  ///
  /// In en, this message translates to:
  /// **'Host Sync History'**
  String get mhTitle;

  /// No description provided for @mhLink.
  ///
  /// In en, this message translates to:
  /// **'What Sync Changed'**
  String get mhLink;

  /// No description provided for @mhLinkBody.
  ///
  /// In en, this message translates to:
  /// **'Edits that came in from the web console, went to it, or clashed, and which won'**
  String get mhLinkBody;

  /// No description provided for @mhEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet. When a host changes on the web console or here, or is edited in both places, it shows here.'**
  String get mhEmpty;

  /// No description provided for @mhIn.
  ///
  /// In en, this message translates to:
  /// **'{host}: {fields} changed on the web console and came in'**
  String mhIn(String host, String fields);

  /// No description provided for @mhOut.
  ///
  /// In en, this message translates to:
  /// **'{host}: {fields} changed here and went to the web console'**
  String mhOut(String host, String fields);

  /// No description provided for @mhAddedDevice.
  ///
  /// In en, this message translates to:
  /// **'{host} was added here and sent to the web console'**
  String mhAddedDevice(String host);

  /// No description provided for @mhAddedWeb.
  ///
  /// In en, this message translates to:
  /// **'{host} was added on the web console and came in'**
  String mhAddedWeb(String host);

  /// No description provided for @mhRemovedDevice.
  ///
  /// In en, this message translates to:
  /// **'{host} was deleted here, so it was removed from the web console'**
  String mhRemovedDevice(String host);

  /// No description provided for @mhRemovedWeb.
  ///
  /// In en, this message translates to:
  /// **'{host} was deleted on the web console, so it was removed here'**
  String mhRemovedWeb(String host);

  /// No description provided for @mhKeptDevice.
  ///
  /// In en, this message translates to:
  /// **'{host} was deleted on the web console but edited here, so it stays'**
  String mhKeptDevice(String host);

  /// No description provided for @mhKeptWeb.
  ///
  /// In en, this message translates to:
  /// **'{host} was deleted here but edited on the web console, so it stays'**
  String mhKeptWeb(String host);

  /// No description provided for @mhClash.
  ///
  /// In en, this message translates to:
  /// **'{host}: {field}'**
  String mhClash(String host, String field);

  /// No description provided for @mhClashKept.
  ///
  /// In en, this message translates to:
  /// **'Kept {side}: “{kept}”. Not kept: “{other}”.'**
  String mhClashKept(String side, String kept, String other);

  /// No description provided for @mhSideDevice.
  ///
  /// In en, this message translates to:
  /// **'this device\'s'**
  String get mhSideDevice;

  /// No description provided for @mhSideWeb.
  ///
  /// In en, this message translates to:
  /// **'the web console\'s'**
  String get mhSideWeb;

  /// No description provided for @mhWhyTime.
  ///
  /// In en, this message translates to:
  /// **'Its edit was newer ({keptAt}; the other {otherAt}).'**
  String mhWhyTime(String keptAt, String otherAt);

  /// No description provided for @mhWhyTie.
  ///
  /// In en, this message translates to:
  /// **'The two edits can\'t be told apart by time, so the web console\'s was kept: it\'s the one copy every device shares.'**
  String get mhWhyTie;

  /// No description provided for @mhUseDevice.
  ///
  /// In en, this message translates to:
  /// **'Use This Device\'s'**
  String get mhUseDevice;

  /// No description provided for @mhUseWeb.
  ///
  /// In en, this message translates to:
  /// **'Use the Web Console\'s'**
  String get mhUseWeb;

  /// No description provided for @mhUndone.
  ///
  /// In en, this message translates to:
  /// **'Turned around'**
  String get mhUndone;

  /// No description provided for @mhClear.
  ///
  /// In en, this message translates to:
  /// **'Clear History'**
  String get mhClear;

  /// No description provided for @mhNone.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get mhNone;

  /// No description provided for @mhOn.
  ///
  /// In en, this message translates to:
  /// **'on'**
  String get mhOn;

  /// No description provided for @mhOff.
  ///
  /// In en, this message translates to:
  /// **'off'**
  String get mhOff;

  /// No description provided for @mhFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get mhFieldLabel;

  /// No description provided for @mhFieldProtocol.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get mhFieldProtocol;

  /// No description provided for @mhFieldAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get mhFieldAddress;

  /// No description provided for @mhFieldPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get mhFieldPort;

  /// No description provided for @mhFieldUsername.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get mhFieldUsername;

  /// No description provided for @mhFieldGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get mhFieldGroup;

  /// No description provided for @mhFieldAuth.
  ///
  /// In en, this message translates to:
  /// **'Sign-In Security'**
  String get mhFieldAuth;

  /// No description provided for @mhFieldQuality.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get mhFieldQuality;

  /// No description provided for @mhFieldLayout.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Layout'**
  String get mhFieldLayout;

  /// No description provided for @mhFieldSize.
  ///
  /// In en, this message translates to:
  /// **'Desktop Size'**
  String get mhFieldSize;

  /// No description provided for @mhFieldWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get mhFieldWallpaper;

  /// No description provided for @mhFieldAnimations.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get mhFieldAnimations;

  /// No description provided for @mhFieldVisualStyles.
  ///
  /// In en, this message translates to:
  /// **'Visual Styles'**
  String get mhFieldVisualStyles;

  /// No description provided for @mhFieldFontSmoothing.
  ///
  /// In en, this message translates to:
  /// **'Font Smoothing'**
  String get mhFieldFontSmoothing;

  /// No description provided for @mhFieldGateway.
  ///
  /// In en, this message translates to:
  /// **'Gateway'**
  String get mhFieldGateway;

  /// No description provided for @mhFieldGatewayUser.
  ///
  /// In en, this message translates to:
  /// **'Gateway User'**
  String get mhFieldGatewayUser;

  /// No description provided for @mhFieldSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get mhFieldSound;

  /// No description provided for @mhFieldDrive.
  ///
  /// In en, this message translates to:
  /// **'Shared Files'**
  String get mhFieldDrive;

  /// No description provided for @mhFieldViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View Only'**
  String get mhFieldViewOnly;

  /// No description provided for @mhFieldMac.
  ///
  /// In en, this message translates to:
  /// **'MAC Address'**
  String get mhFieldMac;

  /// No description provided for @mhFieldWakeVia.
  ///
  /// In en, this message translates to:
  /// **'Wake Through'**
  String get mhFieldWakeVia;

  /// No description provided for @mhFieldFavorite.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get mhFieldFavorite;

  /// No description provided for @mhFieldNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get mhFieldNotes;

  /// No description provided for @mhFieldTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get mhFieldTags;

  /// No description provided for @manageBackups.
  ///
  /// In en, this message translates to:
  /// **'Server Backups'**
  String get manageBackups;

  /// No description provided for @serverSectionGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get serverSectionGeneral;

  /// No description provided for @serverSectionGeneralBody.
  ///
  /// In en, this message translates to:
  /// **'Its name'**
  String get serverSectionGeneralBody;

  /// No description provided for @serverSectionSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign-In'**
  String get serverSectionSignIn;

  /// No description provided for @serverSectionSignInBody.
  ///
  /// In en, this message translates to:
  /// **'Password policy, single sign-on and password sign-in'**
  String get serverSectionSignInBody;

  /// No description provided for @serverSectionNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get serverSectionNotifications;

  /// No description provided for @serverSectionNotificationsBody.
  ///
  /// In en, this message translates to:
  /// **'Email, and alerts when a computer goes offline'**
  String get serverSectionNotificationsBody;

  /// No description provided for @serverSectionFeatures.
  ///
  /// In en, this message translates to:
  /// **'Features'**
  String get serverSectionFeatures;

  /// No description provided for @serverSectionFeaturesBody.
  ///
  /// In en, this message translates to:
  /// **'The web terminal, computer pictures, Privacy Mode, Run Command, recordings and more'**
  String get serverSectionFeaturesBody;

  /// No description provided for @serverSectionConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get serverSectionConnection;

  /// No description provided for @serverSectionConnectionBody.
  ///
  /// In en, this message translates to:
  /// **'Its address and relay'**
  String get serverSectionConnectionBody;

  /// No description provided for @serverSectionDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get serverSectionDiagnostics;

  /// No description provided for @serverSectionDiagnosticsBody.
  ///
  /// In en, this message translates to:
  /// **'The server log, and where it keeps its files'**
  String get serverSectionDiagnosticsBody;

  /// No description provided for @adminFolders.
  ///
  /// In en, this message translates to:
  /// **'Where It Keeps Its Files'**
  String get adminFolders;

  /// No description provided for @manageBackupsBody.
  ///
  /// In en, this message translates to:
  /// **'A copy of everything the server keeps, on a schedule or now'**
  String get manageBackupsBody;

  /// No description provided for @bkIntro.
  ///
  /// In en, this message translates to:
  /// **'A copy of everything this server keeps: people, computers, hosts, settings and Activity, and each person\'s encrypted synced connections. A backup holds password hashes and sign-in secrets, so treat the files like the server itself.'**
  String get bkIntro;

  /// No description provided for @bkLocked.
  ///
  /// In en, this message translates to:
  /// **'The schedule is set by the server\'s environment (PERISCOPE_BACKUP_...), so it can\'t be changed here.'**
  String get bkLocked;

  /// No description provided for @bkSchedule.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get bkSchedule;

  /// No description provided for @bkOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get bkOff;

  /// No description provided for @bkDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get bkDaily;

  /// No description provided for @bkWeekly.
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get bkWeekly;

  /// No description provided for @bkMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get bkMonthly;

  /// No description provided for @bkTime.
  ///
  /// In en, this message translates to:
  /// **'Time ({zone})'**
  String bkTime(String zone);

  /// No description provided for @bkTimeValue.
  ///
  /// In en, this message translates to:
  /// **'{time} {zone} ({local} here)'**
  String bkTimeValue(String time, String zone, String local);

  /// No description provided for @bkKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep the Last'**
  String get bkKeep;

  /// No description provided for @bkKeepValue.
  ///
  /// In en, this message translates to:
  /// **'{n} backups'**
  String bkKeepValue(String n);

  /// No description provided for @bkKeepAsk.
  ///
  /// In en, this message translates to:
  /// **'Keep how many backups? (1 to 99)'**
  String get bkKeepAsk;

  /// No description provided for @bkKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Counts scheduled backups. Back Up Now and the copy each restore makes first keep their own last 5, so they never push these out.'**
  String get bkKeepHint;

  /// No description provided for @bkFailed.
  ///
  /// In en, this message translates to:
  /// **'The last backup failed: {why}'**
  String bkFailed(String why);

  /// No description provided for @bkKept.
  ///
  /// In en, this message translates to:
  /// **'Kept Backups'**
  String get bkKept;

  /// No description provided for @bkNone.
  ///
  /// In en, this message translates to:
  /// **'No backups yet. Back up now, or turn on a schedule.'**
  String get bkNone;

  /// No description provided for @bkDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download Backup'**
  String get bkDownloadTitle;

  /// No description provided for @bkDownloadBody.
  ///
  /// In en, this message translates to:
  /// **'Lock it with a passphrase to keep it safe wherever it\'s stored, or leave the passphrase empty to download it as it is. Nobody can recover a forgotten passphrase: without it, the file can\'t be restored.'**
  String get bkDownloadBody;

  /// No description provided for @bkPassphraseOptional.
  ///
  /// In en, this message translates to:
  /// **'Passphrase (Optional)'**
  String get bkPassphraseOptional;

  /// No description provided for @bkPassphraseAgain.
  ///
  /// In en, this message translates to:
  /// **'Passphrase Again'**
  String get bkPassphraseAgain;

  /// No description provided for @bkPassphraseMismatch.
  ///
  /// In en, this message translates to:
  /// **'The passphrases don\'t match.'**
  String get bkPassphraseMismatch;

  /// No description provided for @bkPassphraseShort.
  ///
  /// In en, this message translates to:
  /// **'At least {n} characters: this file holds every password hash and sign-in secret on the server.'**
  String bkPassphraseShort(int n);

  /// No description provided for @bkGeneratedNote.
  ///
  /// In en, this message translates to:
  /// **'Keep it somewhere safe, such as a password manager. Nobody can recover it, and without it this backup can\'t be restored.'**
  String get bkGeneratedNote;

  /// No description provided for @bkLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Locked Backup'**
  String get bkLockedTitle;

  /// No description provided for @bkLockedBody.
  ///
  /// In en, this message translates to:
  /// **'This backup is locked with a passphrase. Enter it to restore.'**
  String get bkLockedBody;

  /// No description provided for @bkPassphrase.
  ///
  /// In en, this message translates to:
  /// **'Passphrase'**
  String get bkPassphrase;

  /// No description provided for @bkPull.
  ///
  /// In en, this message translates to:
  /// **'Copies Elsewhere'**
  String get bkPull;

  /// No description provided for @bkPullIntro.
  ///
  /// In en, this message translates to:
  /// **'A cron job or another computer can fetch a fresh backup with a token, to keep copies away from this server.'**
  String get bkPullIntro;

  /// No description provided for @bkPullUsed.
  ///
  /// In en, this message translates to:
  /// **'Token made {when}, last used {ago}.'**
  String bkPullUsed(String when, String ago);

  /// No description provided for @bkPullUnused.
  ///
  /// In en, this message translates to:
  /// **'Token made {when}, not used yet.'**
  String bkPullUnused(String when);

  /// No description provided for @bkPullMake.
  ///
  /// In en, this message translates to:
  /// **'Make Token'**
  String get bkPullMake;

  /// No description provided for @bkPullRemake.
  ///
  /// In en, this message translates to:
  /// **'Make a New Token'**
  String get bkPullRemake;

  /// No description provided for @bkPullOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off'**
  String get bkPullOff;

  /// No description provided for @bkPullMadeTitle.
  ///
  /// In en, this message translates to:
  /// **'Token for Copies Elsewhere'**
  String get bkPullMadeTitle;

  /// No description provided for @bkPullMadeBody.
  ///
  /// In en, this message translates to:
  /// **'Copy it now: it isn\'t shown again. Anything with it can fetch a backup of everything on this server, so keep it as safe as the backups. Fetch one with:'**
  String get bkPullMadeBody;

  /// No description provided for @bkPullCommand.
  ///
  /// In en, this message translates to:
  /// **'Fetch Command'**
  String get bkPullCommand;

  /// No description provided for @bkPullRemakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Make a New Token?'**
  String get bkPullRemakeTitle;

  /// No description provided for @bkPullRemakeBody.
  ///
  /// In en, this message translates to:
  /// **'The current token stops working, so anything fetching with it needs the new one.'**
  String get bkPullRemakeBody;

  /// No description provided for @bkPullOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn Off Copies Elsewhere?'**
  String get bkPullOffTitle;

  /// No description provided for @bkPullOffBody.
  ///
  /// In en, this message translates to:
  /// **'The token stops working, so anything fetching with it stops too.'**
  String get bkPullOffBody;

  /// No description provided for @bkNow.
  ///
  /// In en, this message translates to:
  /// **'Back Up Now'**
  String get bkNow;

  /// No description provided for @bkNowBody.
  ///
  /// In en, this message translates to:
  /// **'Makes a copy right away'**
  String get bkNowBody;

  /// No description provided for @bkNowDone.
  ///
  /// In en, this message translates to:
  /// **'Backed up.'**
  String get bkNowDone;

  /// No description provided for @bkFromFile.
  ///
  /// In en, this message translates to:
  /// **'Restore from File'**
  String get bkFromFile;

  /// No description provided for @bkFromFileBody.
  ///
  /// In en, this message translates to:
  /// **'A backup you downloaded earlier'**
  String get bkFromFileBody;

  /// No description provided for @bkRowInfo.
  ///
  /// In en, this message translates to:
  /// **'{ago}, {size}'**
  String bkRowInfo(String ago, String size);

  /// No description provided for @bkMadeManual.
  ///
  /// In en, this message translates to:
  /// **'made with Back Up Now'**
  String get bkMadeManual;

  /// No description provided for @bkMadeRestore.
  ///
  /// In en, this message translates to:
  /// **'made before a restore'**
  String get bkMadeRestore;

  /// No description provided for @bkDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get bkDownload;

  /// No description provided for @bkRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get bkRestore;

  /// No description provided for @bkDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get bkDelete;

  /// No description provided for @bkSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}'**
  String bkSaved(String name);

  /// No description provided for @bkFileType.
  ///
  /// In en, this message translates to:
  /// **'Periscope Server Backup'**
  String get bkFileType;

  /// No description provided for @bkRestoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore This Backup?'**
  String get bkRestoreTitle;

  /// No description provided for @bkRestoreBody.
  ///
  /// In en, this message translates to:
  /// **'Everything on the server goes back to how it was on {when}: people, computers, hosts and settings. Anything changed since is lost, and everyone is signed out (computers reconnect by themselves). What was ended since comes back as it was then: deploy keys, share links, invites and people removed since. Apps that sync merge their connections back in, so none are lost. The server backs itself up first, so this can be undone, and restarts for a few seconds: it needs to be set to restart on its own.'**
  String bkRestoreBody(String when);

  /// No description provided for @bkRestoreFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore from This File?'**
  String get bkRestoreFileTitle;

  /// No description provided for @bkRestoreFileBody.
  ///
  /// In en, this message translates to:
  /// **'Everything on the server is replaced with what\'s in {name} ({size}). Anything changed since it was made is lost, and everyone is signed out. What was ended since comes back as it was then: deploy keys, share links, invites and people removed since. Apps that sync merge their connections back in, so none are lost. The server backs itself up first, checks the file before it does anything, and restarts for a few seconds.'**
  String bkRestoreFileBody(String name, String size);

  /// No description provided for @bkDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete This Backup?'**
  String get bkDeleteTitle;

  /// No description provided for @bkDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The backup from {when} is removed from the server for good.'**
  String bkDeleteBody(String when);

  /// No description provided for @bkRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring. The server is backing itself up first, then restarting.'**
  String get bkRestoring;

  /// No description provided for @bkRestarting.
  ///
  /// In en, this message translates to:
  /// **'Restarting the server. This takes a few seconds.'**
  String get bkRestarting;

  /// No description provided for @bkRestored.
  ///
  /// In en, this message translates to:
  /// **'The server is back with the restored data. Sign in again to carry on.'**
  String get bkRestored;

  /// No description provided for @bkNotBack.
  ///
  /// In en, this message translates to:
  /// **'The server hasn\'t come back. Start it again if it doesn\'t restart by itself.'**
  String get bkNotBack;

  /// No description provided for @syncGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate a Strong One'**
  String get syncGenerate;

  /// No description provided for @syncGeneratedNote.
  ///
  /// In en, this message translates to:
  /// **'Write this down or keep it in a password manager. Nobody, including the server\'s admins, can reset it, and without it the synced connections can\'t be opened.'**
  String get syncGeneratedNote;

  /// No description provided for @syncKeyLink.
  ///
  /// In en, this message translates to:
  /// **'Sync Passphrase'**
  String get syncKeyLink;

  /// No description provided for @syncKeyLinkBody.
  ///
  /// In en, this message translates to:
  /// **'See it to keep it safe, or to type it on another device'**
  String get syncKeyLinkBody;

  /// No description provided for @syncKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Sync Passphrase'**
  String get syncKeyTitle;

  /// No description provided for @syncKeyBody.
  ///
  /// In en, this message translates to:
  /// **'This opens your synced connections on any device. Keep a copy somewhere safe: nobody, including the server\'s admins, can reset it.'**
  String get syncKeyBody;

  /// No description provided for @syncKeyNone.
  ///
  /// In en, this message translates to:
  /// **'This device doesn\'t have it saved. Turn on syncing or back up to set one.'**
  String get syncKeyNone;

  /// No description provided for @syncKeySave.
  ///
  /// In en, this message translates to:
  /// **'Save to File'**
  String get syncKeySave;

  /// No description provided for @syncKeyCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get syncKeyCopy;

  /// No description provided for @syncKeyCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get syncKeyCopied;

  /// No description provided for @syncKeyFileType.
  ///
  /// In en, this message translates to:
  /// **'Text File'**
  String get syncKeyFileType;

  /// No description provided for @mhTrustIn.
  ///
  /// In en, this message translates to:
  /// **'{host}: the key you trusted on the web console is now trusted here too'**
  String mhTrustIn(String host);

  /// No description provided for @mhTrustOut.
  ///
  /// In en, this message translates to:
  /// **'{host}: the key you trusted here is now trusted on the web console too'**
  String mhTrustOut(String host);

  /// No description provided for @mhTrustDiffers.
  ///
  /// In en, this message translates to:
  /// **'{host}: this device and the web console trust different keys. Each keeps its own, and asks if the host\'s key doesn\'t match it.'**
  String mhTrustDiffers(String host);

  /// No description provided for @mhFieldMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get mhFieldMicrophone;

  /// No description provided for @evPowerSleep.
  ///
  /// In en, this message translates to:
  /// **'{who} put {pc} to sleep'**
  String evPowerSleep(String who, String pc);

  /// No description provided for @evPowerRestart.
  ///
  /// In en, this message translates to:
  /// **'{who} restarted {pc}'**
  String evPowerRestart(String who, String pc);

  /// No description provided for @evPowerShutDown.
  ///
  /// In en, this message translates to:
  /// **'{who} shut down {pc}'**
  String evPowerShutDown(String who, String pc);

  /// No description provided for @evPowerSleepAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to go to sleep; it went offline before answering'**
  String evPowerSleepAsked(String who, String pc);

  /// No description provided for @evPowerRestartAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to restart; it went offline before answering'**
  String evPowerRestartAsked(String who, String pc);

  /// No description provided for @evPowerShutDownAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to shut down; it went offline before answering'**
  String evPowerShutDownAsked(String who, String pc);

  /// No description provided for @mhBlocked.
  ///
  /// In en, this message translates to:
  /// **'{count} hosts are gone from the web console, which looks like a server that was reset or restored, not that many deletions. They stay here and go back to it.'**
  String mhBlocked(String count);

  /// No description provided for @sessionRecordSession.
  ///
  /// In en, this message translates to:
  /// **'Record Session'**
  String get sessionRecordSession;

  /// No description provided for @sessionStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop Recording'**
  String get sessionStopRecording;

  /// No description provided for @sessionRecordingAgent.
  ///
  /// In en, this message translates to:
  /// **'Recording. The computer shows a notice that you are. Stop it from the More menu; the file is saved on this device.'**
  String get sessionRecordingAgent;

  /// No description provided for @sessionRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording. Stop it from the More menu; the file is saved on this device.'**
  String get sessionRecording;

  /// No description provided for @sessionRecordingFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start recording ({error}).'**
  String sessionRecordingFailed(String error);

  /// No description provided for @sessionVideoWhileRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording first: a recording keeps one video format.'**
  String get sessionVideoWhileRecording;

  /// No description provided for @sessionRecordingSaved.
  ///
  /// In en, this message translates to:
  /// **'Recording saved to {where}'**
  String sessionRecordingSaved(String where);

  /// No description provided for @sessionRecordingNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the recording: {error}'**
  String sessionRecordingNotSaved(String error);

  /// No description provided for @sessionRecordingBadge.
  ///
  /// In en, this message translates to:
  /// **'Recording {time}'**
  String sessionRecordingBadge(String time);

  /// No description provided for @sessionFramePacing.
  ///
  /// In en, this message translates to:
  /// **'Frame Pacing: {mode}'**
  String sessionFramePacing(String mode);

  /// No description provided for @sessionFramePacingNotice.
  ///
  /// In en, this message translates to:
  /// **'Frame Pacing: {mode}. {about}'**
  String sessionFramePacingNotice(String mode, String about);

  /// No description provided for @pacingLowest.
  ///
  /// In en, this message translates to:
  /// **'Lowest Latency'**
  String get pacingLowest;

  /// No description provided for @pacingLowestAbout.
  ///
  /// In en, this message translates to:
  /// **'Each frame shows the moment it arrives.'**
  String get pacingLowestAbout;

  /// No description provided for @pacingBalanced.
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get pacingBalanced;

  /// No description provided for @pacingBalancedAbout.
  ///
  /// In en, this message translates to:
  /// **'A couple of frames of cushion against a bumpy network.'**
  String get pacingBalancedAbout;

  /// No description provided for @pacingSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smoothest'**
  String get pacingSmooth;

  /// No description provided for @pacingSmoothAbout.
  ///
  /// In en, this message translates to:
  /// **'Smooth motion first, at the cost of delay.'**
  String get pacingSmoothAbout;

  /// No description provided for @sessionVideo.
  ///
  /// In en, this message translates to:
  /// **'Video: {codec}'**
  String sessionVideo(String codec);

  /// No description provided for @sessionVideoNotice.
  ///
  /// In en, this message translates to:
  /// **'Video: {codec}. {about}'**
  String sessionVideoNotice(String codec, String about);

  /// No description provided for @videoAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get videoAutomatic;

  /// No description provided for @videoAutomaticAbout.
  ///
  /// In en, this message translates to:
  /// **'H.265 where this device and the computer both do it, else H.264.'**
  String get videoAutomaticAbout;

  /// No description provided for @videoH264About.
  ///
  /// In en, this message translates to:
  /// **'Works everywhere.'**
  String get videoH264About;

  /// No description provided for @videoH265About.
  ///
  /// In en, this message translates to:
  /// **'Less bandwidth for the same picture, where this device decodes it.'**
  String get videoH265About;

  /// No description provided for @settingsVideoCodecH265.
  ///
  /// In en, this message translates to:
  /// **'H.265'**
  String get settingsVideoCodecH265;

  /// No description provided for @sessionCopyRemoteClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copy the Computer\'s Clipboard'**
  String get sessionCopyRemoteClipboard;

  /// No description provided for @sessionCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get sessionCopied;

  /// No description provided for @sessionMicOn.
  ///
  /// In en, this message translates to:
  /// **'Send Microphone (On)'**
  String get sessionMicOn;

  /// No description provided for @sessionMicMuted.
  ///
  /// In en, this message translates to:
  /// **'Send Microphone (Muted)'**
  String get sessionMicMuted;

  /// No description provided for @sessionMicWaiting.
  ///
  /// In en, this message translates to:
  /// **'Send Microphone (Waiting for the Computer to Ask)'**
  String get sessionMicWaiting;

  /// No description provided for @terminalSmallerText.
  ///
  /// In en, this message translates to:
  /// **'Smaller Text'**
  String get terminalSmallerText;

  /// No description provided for @terminalSmallerTextShort.
  ///
  /// In en, this message translates to:
  /// **'A−'**
  String get terminalSmallerTextShort;

  /// No description provided for @terminalLargerText.
  ///
  /// In en, this message translates to:
  /// **'Larger Text'**
  String get terminalLargerText;

  /// No description provided for @terminalLargerTextShort.
  ///
  /// In en, this message translates to:
  /// **'A+'**
  String get terminalLargerTextShort;

  /// No description provided for @terminalColorScheme.
  ///
  /// In en, this message translates to:
  /// **'Color Scheme'**
  String get terminalColorScheme;

  /// No description provided for @terminalCopySelection.
  ///
  /// In en, this message translates to:
  /// **'Copy Selection'**
  String get terminalCopySelection;

  /// No description provided for @terminalPaste.
  ///
  /// In en, this message translates to:
  /// **'Paste'**
  String get terminalPaste;

  /// No description provided for @terminalClearScreen.
  ///
  /// In en, this message translates to:
  /// **'Clear Screen'**
  String get terminalClearScreen;

  /// No description provided for @terminalSelectFirst.
  ///
  /// In en, this message translates to:
  /// **'Select some text first.'**
  String get terminalSelectFirst;

  /// No description provided for @terminalCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get terminalCopied;

  /// No description provided for @serverSectionOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get serverSectionOverview;

  /// No description provided for @healthNeedsYou.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 thing needs you} other{{count} things need you}}'**
  String healthNeedsYou(int count);

  /// No description provided for @healthAllSet.
  ///
  /// In en, this message translates to:
  /// **'Nothing needs you.'**
  String get healthAllSet;

  /// No description provided for @healthOnline.
  ///
  /// In en, this message translates to:
  /// **'{online} of {total, plural, =1{1 computer} other{{total} computers}} online'**
  String healthOnline(int online, int total);

  /// No description provided for @healthInUse.
  ///
  /// In en, this message translates to:
  /// **'{count} in use'**
  String healthInUse(int count);

  /// No description provided for @healthPeople.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person} other{{count} people}}'**
  String healthPeople(int count);

  /// No description provided for @healthAddress.
  ///
  /// In en, this message translates to:
  /// **'Public Address'**
  String get healthAddress;

  /// No description provided for @healthAddressUnset.
  ///
  /// In en, this message translates to:
  /// **'Not set. Links go out with the address each page was opened at.'**
  String get healthAddressUnset;

  /// No description provided for @healthRelay.
  ///
  /// In en, this message translates to:
  /// **'Relay'**
  String get healthRelay;

  /// No description provided for @healthRelayLast.
  ///
  /// In en, this message translates to:
  /// **'On. Last carried a connection {when}.'**
  String healthRelayLast(String when);

  /// No description provided for @healthRelayUnused.
  ///
  /// In en, this message translates to:
  /// **'On. No connection has gone through it since the server started.'**
  String get healthRelayUnused;

  /// No description provided for @healthRelayOff.
  ///
  /// In en, this message translates to:
  /// **'Off. A computer away from home needs a direct path.'**
  String get healthRelayOff;

  /// No description provided for @healthEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get healthEmail;

  /// No description provided for @healthEmailOn.
  ///
  /// In en, this message translates to:
  /// **'Set up. Invites, reset links and alerts can be emailed.'**
  String get healthEmailOn;

  /// No description provided for @healthEmailOff.
  ///
  /// In en, this message translates to:
  /// **'Not set up. Invite and reset links are passed on by hand.'**
  String get healthEmailOff;

  /// No description provided for @healthAlerts.
  ///
  /// In en, this message translates to:
  /// **'Offline Alerts'**
  String get healthAlerts;

  /// No description provided for @healthAlertsOn.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{On. No computer is watched yet.} =1{On, for 1 computer.} other{On, for {count} computers.}}'**
  String healthAlertsOn(int count);

  /// No description provided for @healthAlertsNowhere.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 computer is watched, but alerts go nowhere.} other{{count} computers are watched, but alerts go nowhere.}}'**
  String healthAlertsNowhere(int count);

  /// No description provided for @healthAlertsOff.
  ///
  /// In en, this message translates to:
  /// **'Off. No computer is watched.'**
  String get healthAlertsOff;

  /// No description provided for @healthBackupsOff.
  ///
  /// In en, this message translates to:
  /// **'No schedule. Nothing\'s backed up unless you make one.'**
  String get healthBackupsOff;

  /// No description provided for @healthBackupsLast.
  ///
  /// In en, this message translates to:
  /// **'{schedule}. Last made {when}.'**
  String healthBackupsLast(String schedule, String when);

  /// No description provided for @healthBackupsNone.
  ///
  /// In en, this message translates to:
  /// **'{schedule}. None made yet.'**
  String healthBackupsNone(String schedule);

  /// No description provided for @healthBackupsOverdue.
  ///
  /// In en, this message translates to:
  /// **'{schedule}, but the last one due wasn\'t made.'**
  String healthBackupsOverdue(String schedule);

  /// No description provided for @healthBackupsFailed.
  ///
  /// In en, this message translates to:
  /// **'The last backup failed: {error}'**
  String healthBackupsFailed(String error);

  /// No description provided for @healthAgents.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get healthAgents;

  /// No description provided for @healthAgentsCurrent.
  ///
  /// In en, this message translates to:
  /// **'Every computer\'s agent is up to date.'**
  String get healthAgentsCurrent;

  /// No description provided for @healthAgentsBehind.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 computer has an out-of-date agent.} other{{count} computers have an out-of-date agent.}}'**
  String healthAgentsBehind(int count);

  /// No description provided for @healthAgentsNone.
  ///
  /// In en, this message translates to:
  /// **'No computers yet.'**
  String get healthAgentsNone;

  /// No description provided for @healthAgentsUnchecked.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 computer\'s agent can\'t be checked: no download for its system here, or it hasn\'t said which build it runs.} other{{count} computers\' agents can\'t be checked: no download for their system here, or they haven\'t said which build they run.}}'**
  String healthAgentsUnchecked(int count);

  /// No description provided for @healthTwoStep.
  ///
  /// In en, this message translates to:
  /// **'Two-Step for Admins'**
  String get healthTwoStep;

  /// No description provided for @healthTwoStepAll.
  ///
  /// In en, this message translates to:
  /// **'Every admin who signs in with a password has it on.'**
  String get healthTwoStepAll;

  /// No description provided for @healthTwoStepMissing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{names} signs in without it.} other{{names} sign in without it.}}'**
  String healthTwoStepMissing(int count, String names);

  /// No description provided for @healthTwoStepNoPasswords.
  ///
  /// In en, this message translates to:
  /// **'Password sign-in is off, so your provider\'s sign-in decides.'**
  String get healthTwoStepNoPasswords;

  /// No description provided for @healthPasswords.
  ///
  /// In en, this message translates to:
  /// **'Password Policy'**
  String get healthPasswords;

  /// No description provided for @healthPasswordsStrong.
  ///
  /// In en, this message translates to:
  /// **'Strong. Easy-to-guess passwords are turned down.'**
  String get healthPasswordsStrong;

  /// No description provided for @healthPasswordsStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard. At least 10 characters, guessable or not.'**
  String get healthPasswordsStandard;

  /// No description provided for @healthBuilds.
  ///
  /// In en, this message translates to:
  /// **'Agent Downloads'**
  String get healthBuilds;

  /// No description provided for @healthBuildsAll.
  ///
  /// In en, this message translates to:
  /// **'Linux x86_64, Linux aarch64 and Windows x64.'**
  String get healthBuildsAll;

  /// No description provided for @healthBuildsMissing.
  ///
  /// In en, this message translates to:
  /// **'None for {platforms}. Those computers can\'t be added or updated.'**
  String healthBuildsMissing(String platforms);

  /// No description provided for @healthBuildsNone.
  ///
  /// In en, this message translates to:
  /// **'None. No computer can be added or updated.'**
  String get healthBuildsNone;

  /// No description provided for @healthDisk.
  ///
  /// In en, this message translates to:
  /// **'Disk Space'**
  String get healthDisk;

  /// No description provided for @healthDiskFree.
  ///
  /// In en, this message translates to:
  /// **'{free} free of {total}.'**
  String healthDiskFree(String free, String total);

  /// No description provided for @healthDiskLow.
  ///
  /// In en, this message translates to:
  /// **'{free} free of {total}. Backups and the database need room to grow.'**
  String healthDiskLow(String free, String total);

  /// No description provided for @sessionAuthHint.
  ///
  /// In en, this message translates to:
  /// **'Automatic tries the strongest first. If the host says it can\'t find the user, or refuses, try TLS Only. Save it on the host under Edit.'**
  String get sessionAuthHint;

  /// No description provided for @sessionBrowserRefused.
  ///
  /// In en, this message translates to:
  /// **'The browser didn\'t allow that.'**
  String get sessionBrowserRefused;

  /// No description provided for @sessionCantRecord.
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t record.'**
  String get sessionCantRecord;

  /// No description provided for @sessionClipboardBlocked.
  ///
  /// In en, this message translates to:
  /// **'The browser didn\'t allow reading your clipboard.'**
  String get sessionClipboardBlocked;

  /// No description provided for @sessionClipboardEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your clipboard has no text.'**
  String get sessionClipboardEmpty;

  /// No description provided for @sessionClipboardSent.
  ///
  /// In en, this message translates to:
  /// **'Clipboard sent. Paste on the computer with Ctrl+V.'**
  String get sessionClipboardSent;

  /// No description provided for @sessionConnectionLost.
  ///
  /// In en, this message translates to:
  /// **'The connection was lost.'**
  String get sessionConnectionLost;

  /// No description provided for @sessionConnectionLostReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Connection lost. Reconnecting'**
  String get sessionConnectionLostReconnecting;

  /// No description provided for @sessionDomainOptional.
  ///
  /// In en, this message translates to:
  /// **'Domain (Optional)'**
  String get sessionDomainOptional;

  /// No description provided for @sessionEndedDetail.
  ///
  /// In en, this message translates to:
  /// **'The session ended.'**
  String get sessionEndedDetail;

  /// No description provided for @sessionExitFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Exit Full Screen'**
  String get sessionExitFullScreen;

  /// No description provided for @sessionFilesSentToDrive.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sent to the Periscope drive on the computer.} other{{count} files sent to the Periscope drive on the computer.}}'**
  String sessionFilesSentToDrive(int count);

  /// No description provided for @sessionFullScreen.
  ///
  /// In en, this message translates to:
  /// **'Full Screen'**
  String get sessionFullScreen;

  /// No description provided for @sessionFullScreenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t go full screen ({error}).'**
  String sessionFullScreenFailed(String error);

  /// No description provided for @sessionHideToolbar.
  ///
  /// In en, this message translates to:
  /// **'Hide Toolbar'**
  String get sessionHideToolbar;

  /// No description provided for @sessionHostGone.
  ///
  /// In en, this message translates to:
  /// **'That host isn\'t there.'**
  String get sessionHostGone;

  /// No description provided for @sessionInfoComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get sessionInfoComputer;

  /// No description provided for @sessionInfoPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get sessionInfoPicture;

  /// No description provided for @sessionInfoPictureRate.
  ///
  /// In en, this message translates to:
  /// **'{fps} fps, {rate} from the server'**
  String sessionInfoPictureRate(int fps, String rate);

  /// No description provided for @sessionInfoThroughServer.
  ///
  /// In en, this message translates to:
  /// **'Through the server'**
  String get sessionInfoThroughServer;

  /// No description provided for @sessionInfoThroughServerTls.
  ///
  /// In en, this message translates to:
  /// **'Through the server, encrypted (TLS)'**
  String get sessionInfoThroughServerTls;

  /// No description provided for @sessionMicBlocked.
  ///
  /// In en, this message translates to:
  /// **'The browser blocked the microphone, so the computer hears nothing.'**
  String get sessionMicBlocked;

  /// No description provided for @sessionMicUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No microphone could be opened.'**
  String get sessionMicUnavailable;

  /// No description provided for @sessionMouseCapturedEsc.
  ///
  /// In en, this message translates to:
  /// **'Mouse captured. Press Esc to let it go.'**
  String get sessionMouseCapturedEsc;

  /// No description provided for @sessionMouseNotCaptured.
  ///
  /// In en, this message translates to:
  /// **'The browser didn\'t capture the mouse.'**
  String get sessionMouseNotCaptured;

  /// No description provided for @sessionMuteMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Mute Microphone'**
  String get sessionMuteMicrophone;

  /// No description provided for @sessionNothingKept.
  ///
  /// In en, this message translates to:
  /// **'Nothing you type here is saved. It goes to the server only to sign in, and stays in this tab only to sign in again if the connection drops.'**
  String get sessionNothingKept;

  /// No description provided for @sessionPipFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start picture-in-picture ({error}).'**
  String sessionPipFailed(String error);

  /// No description provided for @sessionReconnected.
  ///
  /// In en, this message translates to:
  /// **'Reconnected.'**
  String get sessionReconnected;

  /// No description provided for @sessionScreenshotDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Screenshot saved.'**
  String get sessionScreenshotDownloaded;

  /// No description provided for @sessionSendMyClipboard.
  ///
  /// In en, this message translates to:
  /// **'Send My Clipboard'**
  String get sessionSendMyClipboard;

  /// No description provided for @sessionClipboardTooLarge.
  ///
  /// In en, this message translates to:
  /// **'That\'s too much text to send to {host}\'s clipboard (100,000 characters at most), so it keeps what it had.'**
  String sessionClipboardTooLarge(String host);

  /// No description provided for @sessionFullScreenKeys.
  ///
  /// In en, this message translates to:
  /// **'Your shortcuts (Alt+Tab, the Windows key) now go to {host}. Hold Esc to leave full screen.'**
  String sessionFullScreenKeys(String host);

  /// No description provided for @sessionPasteNotShared.
  ///
  /// In en, this message translates to:
  /// **'This browser didn\'t share what you copied, so {host} pastes what it had. Type Clipboard Text (in More) types it instead.'**
  String sessionPasteNotShared(String host);

  /// No description provided for @sessionSharedFilesBody.
  ///
  /// In en, this message translates to:
  /// **'On the computer this is the drive \"Periscope\". It\'s deleted when you disconnect.'**
  String get sessionSharedFilesBody;

  /// No description provided for @sessionSharedFilesEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing yet. Files the computer saves to the Periscope drive show up here.'**
  String get sessionSharedFilesEmpty;

  /// No description provided for @sessionSharedFilesHint.
  ///
  /// In en, this message translates to:
  /// **'(a drive named Periscope on the computer)'**
  String get sessionSharedFilesHint;

  /// No description provided for @sessionTouchDirectHint.
  ///
  /// In en, this message translates to:
  /// **'Direct: touch where you mean.'**
  String get sessionTouchDirectHint;

  /// No description provided for @sessionTouchTrackpadHint.
  ///
  /// In en, this message translates to:
  /// **'Trackpad: drag to move, tap to click, two fingers to right-click or scroll.'**
  String get sessionTouchTrackpadHint;

  /// No description provided for @sessionTypeOnComputer.
  ///
  /// In en, this message translates to:
  /// **'Type on the Computer'**
  String get sessionTypeOnComputer;

  /// No description provided for @sessionUnmuteMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Unmute Microphone'**
  String get sessionUnmuteMicrophone;

  /// No description provided for @sessionUploadBrokeOff.
  ///
  /// In en, this message translates to:
  /// **'The upload broke off.'**
  String get sessionUploadBrokeOff;

  /// No description provided for @sessionUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'The upload failed.'**
  String get sessionUploadFailed;

  /// No description provided for @sshChooseKeyFile.
  ///
  /// In en, this message translates to:
  /// **'Choose Key File'**
  String get sshChooseKeyFile;

  /// No description provided for @sshNothingKept.
  ///
  /// In en, this message translates to:
  /// **'Nothing you type here is saved. It goes to the server only to sign in.'**
  String get sshNothingKept;

  /// No description provided for @sshPassphraseOptional.
  ///
  /// In en, this message translates to:
  /// **'Passphrase (If It Has One)'**
  String get sshPassphraseOptional;

  /// No description provided for @sshPromptAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get sshPromptAnswer;

  /// No description provided for @sshSignInWith.
  ///
  /// In en, this message translates to:
  /// **'Sign In With'**
  String get sshSignInWith;

  /// No description provided for @sshThisHost.
  ///
  /// In en, this message translates to:
  /// **'this host'**
  String get sshThisHost;

  /// No description provided for @terminalAnotherSession.
  ///
  /// In en, this message translates to:
  /// **'Another Session on {name}'**
  String terminalAnotherSession(String name);

  /// No description provided for @terminalCloseTab.
  ///
  /// In en, this message translates to:
  /// **'Close {name}'**
  String terminalCloseTab(String name);

  /// No description provided for @terminalCopyBlocked.
  ///
  /// In en, this message translates to:
  /// **'The browser wouldn\'t copy. Use Ctrl+Shift+C.'**
  String get terminalCopyBlocked;

  /// No description provided for @terminalFindShortcut.
  ///
  /// In en, this message translates to:
  /// **'Find in Terminal (Ctrl+Shift+F)'**
  String get terminalFindShortcut;

  /// No description provided for @terminalFullScreenFailed.
  ///
  /// In en, this message translates to:
  /// **'This browser won\'t go full screen here.'**
  String get terminalFullScreenFailed;

  /// No description provided for @terminalNewSession.
  ///
  /// In en, this message translates to:
  /// **'New Session'**
  String get terminalNewSession;

  /// No description provided for @terminalNothingKept.
  ///
  /// In en, this message translates to:
  /// **'Nothing you type here is saved. It goes to the server only to sign in, and this page keeps it only to open more sessions to this host until you leave.'**
  String get terminalNothingKept;

  /// No description provided for @terminalPasteBlocked.
  ///
  /// In en, this message translates to:
  /// **'The browser wouldn\'t paste. Use Ctrl+Shift+V.'**
  String get terminalPasteBlocked;

  /// No description provided for @terminalTextAndColors.
  ///
  /// In en, this message translates to:
  /// **'Text and Colors'**
  String get terminalTextAndColors;

  /// No description provided for @wakeFlowCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy.'**
  String get wakeFlowCopyFailed;

  /// No description provided for @wakeFlowLoginNote.
  ///
  /// In en, this message translates to:
  /// **'{router} wakes it from its own network. Sign in to it; this isn\'t saved.'**
  String wakeFlowLoginNote(String router);

  /// No description provided for @wakeFlowLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake {host}'**
  String wakeFlowLoginTitle(String host);

  /// No description provided for @wakeFlowSignInToWake.
  ///
  /// In en, this message translates to:
  /// **'Sign in to wake it.'**
  String get wakeFlowSignInToWake;

  /// No description provided for @wakeFlowTrustAndWake.
  ///
  /// In en, this message translates to:
  /// **'Trust and Wake'**
  String get wakeFlowTrustAndWake;

  /// No description provided for @wakeFlowViaGone.
  ///
  /// In en, this message translates to:
  /// **'The host {host} is woken through isn\'t there any more. Change Wake Through in Edit.'**
  String wakeFlowViaGone(String host);

  /// No description provided for @addComputerAdded.
  ///
  /// In en, this message translates to:
  /// **'Computer Added'**
  String get addComputerAdded;

  /// No description provided for @addComputerAdminsOnly.
  ///
  /// In en, this message translates to:
  /// **'Admins'**
  String get addComputerAdminsOnly;

  /// No description provided for @addComputerGroupHint.
  ///
  /// In en, this message translates to:
  /// **'Groups keep computers together: Home, Office, Family.'**
  String get addComputerGroupHint;

  /// No description provided for @addComputerMaking.
  ///
  /// In en, this message translates to:
  /// **'Making the install link…'**
  String get addComputerMaking;

  /// No description provided for @addComputerManyBody.
  ///
  /// In en, this message translates to:
  /// **'A deploy key adds any number of computers with one install command, for a script or everyone\'s laptops. Make one on the Deploy page, where you can also limit how many computers and for how long.'**
  String get addComputerManyBody;

  /// No description provided for @addComputerOpenDeploy.
  ///
  /// In en, this message translates to:
  /// **'Open Deploy'**
  String get addComputerOpenDeploy;

  /// No description provided for @addComputerOrOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Or Open This Link'**
  String get addComputerOrOpenLink;

  /// No description provided for @addComputerOrRunThere.
  ///
  /// In en, this message translates to:
  /// **'Or Run This There'**
  String get addComputerOrRunThere;

  /// No description provided for @addComputerRunHere.
  ///
  /// In en, this message translates to:
  /// **'Run this on this computer: it downloads the agent and joins this server.'**
  String get addComputerRunHere;

  /// No description provided for @addComputerSendLink.
  ///
  /// In en, this message translates to:
  /// **'Send this link to the other computer, or open it there. The page it opens walks through the rest.'**
  String get addComputerSendLink;

  /// No description provided for @addComputerThis.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get addComputerThis;

  /// No description provided for @addComputerWhenConnects.
  ///
  /// In en, this message translates to:
  /// **'When Someone Connects'**
  String get addComputerWhenConnects;

  /// No description provided for @addComputerWhich.
  ///
  /// In en, this message translates to:
  /// **'Which Computer'**
  String get addComputerWhich;

  /// No description provided for @addComputerWorksOnce.
  ///
  /// In en, this message translates to:
  /// **'Works once, for one computer, {until}.'**
  String addComputerWorksOnce(String until);

  /// No description provided for @bulkTagHint.
  ///
  /// In en, this message translates to:
  /// **'Letters, digits, dashes and dots. Tags help you find computers and hosts and act on them together.'**
  String get bulkTagHint;

  /// No description provided for @bulkUninstallHint.
  ///
  /// In en, this message translates to:
  /// **'An offline one uninstalls itself when it\'s next on.'**
  String get bulkUninstallHint;

  /// No description provided for @bulkUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Agent on {what}'**
  String bulkUpdateTitle(String what);

  /// No description provided for @bulkWakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake {what}'**
  String bulkWakeTitle(String what);

  /// No description provided for @bulkWorking.
  ///
  /// In en, this message translates to:
  /// **'Working on {what}…'**
  String bulkWorking(String what);

  /// No description provided for @commandBarTitle.
  ///
  /// In en, this message translates to:
  /// **'Command Bar'**
  String get commandBarTitle;

  /// No description provided for @computersAdminCanUpdate.
  ///
  /// In en, this message translates to:
  /// **'An admin can update it.'**
  String get computersAdminCanUpdate;

  /// No description provided for @computersDeleteHostBody.
  ///
  /// In en, this message translates to:
  /// **'Its trusted key, notes and tags go with it, and it\'s deleted from the Periscope app too, the next time it syncs. This can\'t be undone.'**
  String get computersDeleteHostBody;

  /// No description provided for @computersDeleteHostBodyLocal.
  ///
  /// In en, this message translates to:
  /// **'Its trusted key, notes and tags go with it. This can\'t be undone.'**
  String get computersDeleteHostBodyLocal;

  /// No description provided for @computersDeleteHostShared.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It\'s shared with 1 person, who loses it too.} other{It\'s shared with {count} people, who lose it too.}}'**
  String computersDeleteHostShared(int count);

  /// No description provided for @computersDuplicated.
  ///
  /// In en, this message translates to:
  /// **'Duplicated as {name}.'**
  String computersDuplicated(String name);

  /// No description provided for @computersFavorite.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get computersFavorite;

  /// No description provided for @computersGroupActions.
  ///
  /// In en, this message translates to:
  /// **'{group} Group Actions'**
  String computersGroupActions(String group);

  /// No description provided for @computersGroupRenamed.
  ///
  /// In en, this message translates to:
  /// **'Renamed {from} to {to}.'**
  String computersGroupRenamed(String from, String to);

  /// No description provided for @computersGroupRenameHint.
  ///
  /// In en, this message translates to:
  /// **'Renamed here and in the app, for its computers and saved hosts alike. Who it\'s shared with stays the same.'**
  String get computersGroupRenameHint;

  /// No description provided for @computersGroupSharedEveryone.
  ///
  /// In en, this message translates to:
  /// **'Hosts Shared With Everyone'**
  String get computersGroupSharedEveryone;

  /// No description provided for @computersGroupSharedWith.
  ///
  /// In en, this message translates to:
  /// **'Hosts Shared With {count}'**
  String computersGroupSharedWith(int count);

  /// No description provided for @computersGroupUngrouped.
  ///
  /// In en, this message translates to:
  /// **'The hosts in {group} are ungrouped.'**
  String computersGroupUngrouped(String group);

  /// No description provided for @computersHelpSessionFor.
  ///
  /// In en, this message translates to:
  /// **'Help session for {owner}'**
  String computersHelpSessionFor(String owner);

  /// No description provided for @computersHostDeleted.
  ///
  /// In en, this message translates to:
  /// **'{name} deleted.'**
  String computersHostDeleted(String name);

  /// No description provided for @computersHostsOff.
  ///
  /// In en, this message translates to:
  /// **'An admin can turn on RDP, VNC and SSH machines here.'**
  String get computersHostsOff;

  /// No description provided for @computersHostsOffAdmin.
  ///
  /// In en, this message translates to:
  /// **'Turn on the web terminal in Server > Features to add RDP, VNC and SSH machines.'**
  String get computersHostsOffAdmin;

  /// No description provided for @computersMoreFor.
  ///
  /// In en, this message translates to:
  /// **'More for {name}'**
  String computersMoreFor(String name);

  /// No description provided for @computersNotMoved.
  ///
  /// In en, this message translates to:
  /// **'Not moved.'**
  String get computersNotMoved;

  /// No description provided for @computersSearchTip.
  ///
  /// In en, this message translates to:
  /// **'Words match name, address, system, person, group and tags. Narrow with tag:, group:, os:, owner:, status: (online, asleep, offline, in-use, shared, mine) or agent: (old, current). Put - before one to turn it around. Ctrl+K or / finds anything, anywhere.'**
  String get computersSearchTip;

  /// No description provided for @computersSectionActions.
  ///
  /// In en, this message translates to:
  /// **'{name} Actions'**
  String computersSectionActions(String name);

  /// No description provided for @computersSelectedActions.
  ///
  /// In en, this message translates to:
  /// **'Actions for the {count} Selected'**
  String computersSelectedActions(int count);

  /// No description provided for @computersSelectOne.
  ///
  /// In en, this message translates to:
  /// **'Select {name}'**
  String computersSelectOne(String name);

  /// No description provided for @computersSharedWithEveryone.
  ///
  /// In en, this message translates to:
  /// **'Shared with everyone'**
  String get computersSharedWithEveryone;

  /// No description provided for @computersSharedWithPeople.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Shared with 1 person} other{Shared with {count} people}}'**
  String computersSharedWithPeople(int count);

  /// No description provided for @computersShowOnlyTag.
  ///
  /// In en, this message translates to:
  /// **'Show Only {tag}'**
  String computersShowOnlyTag(String tag);

  /// No description provided for @computersUnknownSystem.
  ///
  /// In en, this message translates to:
  /// **'Unknown system'**
  String get computersUnknownSystem;

  /// No description provided for @computersUpdateAgentFrom.
  ///
  /// In en, this message translates to:
  /// **'Update Periscope Agent (Now {version})'**
  String computersUpdateAgentFrom(String version);

  /// No description provided for @computersUpdateAgentTip.
  ///
  /// In en, this message translates to:
  /// **'Update Periscope Agent'**
  String get computersUpdateAgentTip;

  /// No description provided for @computersUpdateFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Update Failed: Try Again'**
  String get computersUpdateFailedRetry;

  /// No description provided for @computersUpdateRetryTip.
  ///
  /// In en, this message translates to:
  /// **'{detail} Click to try again.'**
  String computersUpdateRetryTip(String detail);

  /// No description provided for @computersUpdateWhenOnline.
  ///
  /// In en, this message translates to:
  /// **'It can be updated when it\'s online.'**
  String get computersUpdateWhenOnline;

  /// No description provided for @computersUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get computersUpdating;

  /// No description provided for @computersUpdatingAfterSession.
  ///
  /// In en, this message translates to:
  /// **'Updating after the session…'**
  String get computersUpdatingAfterSession;

  /// No description provided for @computersWakeAndConnectTo.
  ///
  /// In en, this message translates to:
  /// **'Wake and Connect to {name}'**
  String computersWakeAndConnectTo(String name);

  /// No description provided for @hostEditorAddressHint.
  ///
  /// In en, this message translates to:
  /// **'The server connects from where it runs, so use an address it can reach, not only one your browser can.'**
  String get hostEditorAddressHint;

  /// No description provided for @hostEditorAddressNeeded.
  ///
  /// In en, this message translates to:
  /// **'Enter an address to connect to.'**
  String get hostEditorAddressNeeded;

  /// No description provided for @hostEditorAddressPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'server.example.com or 192.168.1.20'**
  String get hostEditorAddressPlaceholder;

  /// No description provided for @hostEditorComputersOwn.
  ///
  /// In en, this message translates to:
  /// **'The Computer\'s Own'**
  String get hostEditorComputersOwn;

  /// No description provided for @hostEditorConnectionOptions.
  ///
  /// In en, this message translates to:
  /// **'Connection Options'**
  String get hostEditorConnectionOptions;

  /// No description provided for @hostEditorDisplayOptions.
  ///
  /// In en, this message translates to:
  /// **'Display Options'**
  String get hostEditorDisplayOptions;

  /// No description provided for @hostEditorEffectsHint.
  ///
  /// In en, this message translates to:
  /// **'Windows computers honor the effects; KDE\'s remote desktop streams its screen as it is.'**
  String get hostEditorEffectsHint;

  /// No description provided for @hostEditorFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to Favorites (kept at the top of its group)'**
  String get hostEditorFavorite;

  /// No description provided for @hostEditorForgetAsk.
  ///
  /// In en, this message translates to:
  /// **'Forget it? The next connection will ask you to check and trust it again. If the app trusts it too, forget it there as well (Settings > Security > Trusted Servers), or the app\'s next sync brings it back.'**
  String get hostEditorForgetAsk;

  /// No description provided for @hostEditorForgetHint.
  ///
  /// In en, this message translates to:
  /// **'Changed on purpose (a reinstall, say)? Forget it and the next connection asks again.'**
  String get hostEditorForgetHint;

  /// No description provided for @hostEditorKeyFileTooBig.
  ///
  /// In en, this message translates to:
  /// **'That file is too big to be a private key (64 KB at most).'**
  String get hostEditorKeyFileTooBig;

  /// No description provided for @hostEditorKeyFileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read that file.'**
  String get hostEditorKeyFileUnreadable;

  /// No description provided for @hostEditorKeyForgotten.
  ///
  /// In en, this message translates to:
  /// **'Forgot the key trusted for {name}. The next connection asks again.'**
  String hostEditorKeyForgotten(String name);

  /// No description provided for @hostEditorLastEdited.
  ///
  /// In en, this message translates to:
  /// **'Last edited {when}, here or in the app. If it changes elsewhere while this is open, saving is refused so nothing is overwritten.'**
  String hostEditorLastEdited(String when);

  /// No description provided for @hostEditorMicrophoneNote.
  ///
  /// In en, this message translates to:
  /// **'(when the computer asks for one)'**
  String get hostEditorMicrophoneNote;

  /// No description provided for @hostEditorNameHint.
  ///
  /// In en, this message translates to:
  /// **'Quick Connect opens it without saving, so a name is only needed to save it.'**
  String get hostEditorNameHint;

  /// No description provided for @hostEditorNotesHelp.
  ///
  /// In en, this message translates to:
  /// **'Never a place for passwords.'**
  String get hostEditorNotesHelp;

  /// No description provided for @hostEditorPasswordsNote.
  ///
  /// In en, this message translates to:
  /// **'Passwords, the gateway\'s included, are typed each time and never kept.'**
  String get hostEditorPasswordsNote;

  /// No description provided for @hostEditorTagsHint.
  ///
  /// In en, this message translates to:
  /// **'lab, windows, nas'**
  String get hostEditorTagsHint;

  /// No description provided for @hostEditorTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text Size on the Computer'**
  String get hostEditorTextSize;

  /// No description provided for @hostEditorTrustedCertificate.
  ///
  /// In en, this message translates to:
  /// **'Trusted Certificate'**
  String get hostEditorTrustedCertificate;

  /// No description provided for @hostEditorTrustedKey.
  ///
  /// In en, this message translates to:
  /// **'Trusted Key'**
  String get hostEditorTrustedKey;

  /// No description provided for @hostEditorViewOnlyNote.
  ///
  /// In en, this message translates to:
  /// **'(your mouse, keyboard and clipboard are not sent)'**
  String get hostEditorViewOnlyNote;

  /// No description provided for @hostEditorVncSizeHint.
  ///
  /// In en, this message translates to:
  /// **'A virtual desktop takes the size chosen here; a real screen keeps its own.'**
  String get hostEditorVncSizeHint;

  /// No description provided for @hostEditorWakeThroughHelp.
  ///
  /// In en, this message translates to:
  /// **'A router or another SSH host on its network wakes it (the same setting as in the app). You type that host\'s sign-in when you press Wake; it isn\'t saved.'**
  String get hostEditorWakeThroughHelp;

  /// No description provided for @hostImportChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose Files'**
  String get hostImportChoose;

  /// No description provided for @hostImportChooseOther.
  ///
  /// In en, this message translates to:
  /// **'Choose Other Files'**
  String get hostImportChooseOther;

  /// No description provided for @hostImportDuplicates.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One is already in your hosts, so it isn\'t imported again.} other{{count} are already in your hosts, so they aren\'t imported again.}}'**
  String hostImportDuplicates(int count);

  /// No description provided for @hostImportImported.
  ///
  /// In en, this message translates to:
  /// **'Imported'**
  String get hostImportImported;

  /// No description provided for @hostImportImporting.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get hostImportImporting;

  /// No description provided for @hostImportNoPasswords.
  ///
  /// In en, this message translates to:
  /// **'Passwords and keys are never imported: you type them to sign in.'**
  String get hostImportNoPasswords;

  /// No description provided for @hostImportNothingBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope can import .rdp files, Remmina profiles (.remmina), SSH configs (~/.ssh/config) and Periscope host lists. These files weren\'t any of those, or held no hosts.'**
  String get hostImportNothingBody;

  /// No description provided for @hostImportPickBody.
  ///
  /// In en, this message translates to:
  /// **'From .rdp files, Remmina profiles (.remmina), an SSH config (~/.ssh/config), a Periscope host list or a Periscope backup. The files are read in this browser, and nothing is saved until you choose what to import.'**
  String get hostImportPickBody;

  /// No description provided for @hostImportReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read {name}.'**
  String hostImportReadFailed(String name);

  /// No description provided for @agentLogAllLogs.
  ///
  /// In en, this message translates to:
  /// **'All Logs'**
  String get agentLogAllLogs;

  /// No description provided for @agentLogNotSent.
  ///
  /// In en, this message translates to:
  /// **'{name} didn\'t send its log.'**
  String agentLogNotSent(String name);

  /// No description provided for @deviceGroupChange.
  ///
  /// In en, this message translates to:
  /// **'Change Group'**
  String get deviceGroupChange;

  /// No description provided for @deviceHardwareLater.
  ///
  /// In en, this message translates to:
  /// **'Its hardware shows once its agent is updated and online.'**
  String get deviceHardwareLater;

  /// No description provided for @deviceLogsLabel.
  ///
  /// In en, this message translates to:
  /// **'Logs'**
  String get deviceLogsLabel;

  /// No description provided for @deviceRemoveUninstallOnline.
  ///
  /// In en, this message translates to:
  /// **'It stops, and nobody can connect to it with Periscope any more.'**
  String get deviceRemoveUninstallOnline;

  /// No description provided for @deviceRemoveUninstallOffline.
  ///
  /// In en, this message translates to:
  /// **'It\'s offline: it uninstalls itself when it\'s next on.'**
  String get deviceRemoveUninstallOffline;

  /// No description provided for @deviceRenameNamed.
  ///
  /// In en, this message translates to:
  /// **'Rename {name}'**
  String deviceRenameNamed(String name);

  /// No description provided for @deviceTagAddPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Add a tag: office, laptop'**
  String get deviceTagAddPlaceholder;

  /// No description provided for @deviceTagRemoveNamed.
  ///
  /// In en, this message translates to:
  /// **'Remove {tag}'**
  String deviceTagRemoveNamed(String tag);

  /// No description provided for @deviceWakeThroughHint.
  ///
  /// In en, this message translates to:
  /// **'Automatic wakes it through a Periscope agent computer on its network, this server, or your Wake Routers. A router or another SSH host on its network can wake it instead: you type that host\'s sign-in when you press Wake; it isn\'t saved.'**
  String get deviceWakeThroughHint;

  /// No description provided for @deviceWatchBodyAdmin.
  ///
  /// In en, this message translates to:
  /// **'A message goes out if it stays offline for a while, and when it\'s back (Server > Notifications).'**
  String get deviceWatchBodyAdmin;

  /// No description provided for @deviceWatchOff.
  ///
  /// In en, this message translates to:
  /// **'No message if it goes offline.'**
  String get deviceWatchOff;

  /// No description provided for @powerTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust and Continue'**
  String get powerTrust;

  /// No description provided for @serverLogCopyFailedWeb.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy the log. Use Save instead.'**
  String get serverLogCopyFailedWeb;

  /// No description provided for @shareLinkAnyNumber.
  ///
  /// In en, this message translates to:
  /// **'Any number'**
  String get shareLinkAnyNumber;

  /// No description provided for @shareLinkMadeBy.
  ///
  /// In en, this message translates to:
  /// **'made by {name}'**
  String shareLinkMadeBy(String name);

  /// No description provided for @shareLinkNew.
  ///
  /// In en, this message translates to:
  /// **'New Link'**
  String get shareLinkNew;

  /// No description provided for @shareLinkOpens.
  ///
  /// In en, this message translates to:
  /// **'Opens (Optional)'**
  String get shareLinkOpens;

  /// No description provided for @shareLinkTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'The link is off.'**
  String get shareLinkTurnedOff;

  /// No description provided for @shareLoadingPeople.
  ///
  /// In en, this message translates to:
  /// **'Loading people…'**
  String get shareLoadingPeople;

  /// No description provided for @shareRightControlHint.
  ///
  /// In en, this message translates to:
  /// **'Move the pointer, type, and use game controllers'**
  String get shareRightControlHint;

  /// No description provided for @shareRightFilesHint.
  ///
  /// In en, this message translates to:
  /// **'Send and fetch files'**
  String get shareRightFilesHint;

  /// No description provided for @shareRightClipboardHint.
  ///
  /// In en, this message translates to:
  /// **'Copy and paste between their device and it'**
  String get shareRightClipboardHint;

  /// No description provided for @shareRightsOf.
  ///
  /// In en, this message translates to:
  /// **'What {name} May Do'**
  String shareRightsOf(String name);

  /// No description provided for @accountEmailAndSignIn.
  ///
  /// In en, this message translates to:
  /// **'Email and Sign-In Methods'**
  String get accountEmailAndSignIn;

  /// No description provided for @accountIntroAdmin.
  ///
  /// In en, this message translates to:
  /// **'You on this server: signed in as {username} (admin). How Periscope looks is under Settings.'**
  String accountIntroAdmin(String username);

  /// No description provided for @accountIntroMember.
  ///
  /// In en, this message translates to:
  /// **'You on this server: signed in as {username} (member). How Periscope looks is under Settings.'**
  String accountIntroMember(String username);

  /// No description provided for @accountNameBody.
  ///
  /// In en, this message translates to:
  /// **'How you show up to others here, and at a computer you connect to.'**
  String get accountNameBody;

  /// No description provided for @accountPasswordAgain.
  ///
  /// In en, this message translates to:
  /// **'New Password Again'**
  String get accountPasswordAgain;

  /// No description provided for @accountPasswordChangedAlone.
  ///
  /// In en, this message translates to:
  /// **'Password changed.'**
  String get accountPasswordChangedAlone;

  /// No description provided for @accountPasswordHintStrong.
  ///
  /// In en, this message translates to:
  /// **'At least 10 characters, and hard to guess.'**
  String get accountPasswordHintStrong;

  /// No description provided for @accountRecoveryCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy them. Download them instead.'**
  String get accountRecoveryCopyFailed;

  /// No description provided for @accountRecoveryFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery codes for {user}'**
  String accountRecoveryFileTitle(String user);

  /// No description provided for @accountRecoveryFileTitleOn.
  ///
  /// In en, this message translates to:
  /// **'Recovery codes for {user} on {server}'**
  String accountRecoveryFileTitleOn(String user, String server);

  /// No description provided for @accountRecoveryFileBody.
  ///
  /// In en, this message translates to:
  /// **'Each signs you in once, in place of a code from your authenticator app.'**
  String get accountRecoveryFileBody;

  /// No description provided for @accountSignInAddedPlain.
  ///
  /// In en, this message translates to:
  /// **'Added.'**
  String get accountSignInAddedPlain;

  /// No description provided for @accountSsoConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Add {provider} Account?'**
  String accountSsoConfirmTitle(String provider);

  /// No description provided for @accountSsoConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Add the {provider} account {account} to the Periscope account {name} ({username})? Whoever signs in to {account} can then sign in here as {name}. If you didn\'t just ask to add it, choose Cancel.'**
  String accountSsoConfirmBody(
    String provider,
    String account,
    String name,
    String username,
  );

  /// No description provided for @accountSsoConfirmAdd.
  ///
  /// In en, this message translates to:
  /// **'Add Account'**
  String get accountSsoConfirmAdd;

  /// No description provided for @accountSyncBody.
  ///
  /// In en, this message translates to:
  /// **'The Periscope apps can keep your saved connections here, encrypted with a sync passphrase only you know, to restore on a new device or keep your devices in step. This server can\'t read them. Turn it on in the app, under Account.'**
  String get accountSyncBody;

  /// No description provided for @accountSyncLast.
  ///
  /// In en, this message translates to:
  /// **'Last Synced'**
  String get accountSyncLast;

  /// No description provided for @accountSyncFrom.
  ///
  /// In en, this message translates to:
  /// **'{when} from {device}'**
  String accountSyncFrom(String when, String device);

  /// No description provided for @accountSyncSomeDevice.
  ///
  /// In en, this message translates to:
  /// **'a device'**
  String get accountSyncSomeDevice;

  /// No description provided for @accountSyncSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get accountSyncSize;

  /// No description provided for @accountSyncVersions.
  ///
  /// In en, this message translates to:
  /// **'Versions Kept'**
  String get accountSyncVersions;

  /// No description provided for @accountSyncVersionsValue.
  ///
  /// In en, this message translates to:
  /// **'{count} (the last few, for undoing a bad sync)'**
  String accountSyncVersionsValue(int count);

  /// No description provided for @accountSyncNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing is kept for you yet.'**
  String get accountSyncNothing;

  /// No description provided for @accountTwoStepOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Open in Authenticator App'**
  String get accountTwoStepOpenApp;

  /// No description provided for @accountTwoStepTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Two-step verification is off.'**
  String get accountTwoStepTurnedOff;

  /// No description provided for @navMain.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get navMain;

  /// No description provided for @navServerDown.
  ///
  /// In en, this message translates to:
  /// **'The server isn\'t answering. Try again in a moment.'**
  String get navServerDown;

  /// No description provided for @navYouAdminOn.
  ///
  /// In en, this message translates to:
  /// **'Admin on {server}'**
  String navYouAdminOn(String server);

  /// No description provided for @navYouMemberOn.
  ///
  /// In en, this message translates to:
  /// **'Member on {server}'**
  String navYouMemberOn(String server);

  /// No description provided for @navYouMenu.
  ///
  /// In en, this message translates to:
  /// **'You, {name}: Account, Settings, Sign Out'**
  String navYouMenu(String name);

  /// No description provided for @settingsAppearanceFollowsWeb.
  ///
  /// In en, this message translates to:
  /// **'Theme, accent and motion follow your account (the app\'s too); text size and spacing are for this browser.'**
  String get settingsAppearanceFollowsWeb;

  /// No description provided for @settingsWebIntro.
  ///
  /// In en, this message translates to:
  /// **'How Periscope looks and works in this browser.'**
  String get settingsWebIntro;

  /// No description provided for @settingsIntro.
  ///
  /// In en, this message translates to:
  /// **'How Periscope looks and works on this device.'**
  String get settingsIntro;

  /// No description provided for @settingsLicensesIntro.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Periscope is built on 1 open source package.} other{Periscope is built on {count} open source packages.}} Each is listed with the license it comes under.'**
  String settingsLicensesIntro(int count);

  /// No description provided for @settingsLicensesSearch.
  ///
  /// In en, this message translates to:
  /// **'Search packages'**
  String get settingsLicensesSearch;

  /// No description provided for @settingsLicensesNone.
  ///
  /// In en, this message translates to:
  /// **'No package called “{query}”.'**
  String settingsLicensesNone(String query);

  /// No description provided for @shortcutsKeysCommandBar.
  ///
  /// In en, this message translates to:
  /// **'/ or Ctrl+K'**
  String get shortcutsKeysCommandBar;

  /// No description provided for @wakeRouterNeedsTerminalAdmin.
  ///
  /// In en, this message translates to:
  /// **'A router is one of your saved SSH hosts, which needs the web terminal on. Turn it on in Server > Features.'**
  String get wakeRouterNeedsTerminalAdmin;

  /// No description provided for @wakeRouterNeedsTerminalMember.
  ///
  /// In en, this message translates to:
  /// **'A router is one of your saved SSH hosts, which needs the web terminal on. An admin can turn it on.'**
  String get wakeRouterNeedsTerminalMember;

  /// No description provided for @wakeRouterNoGuess.
  ///
  /// In en, this message translates to:
  /// **'Detect Networks reads them from the router.'**
  String get wakeRouterNoGuess;

  /// No description provided for @wakeRouterMissing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A router from the app is not among your saved hosts here, so it can\'t be used yet.} other{{count} routers from the app are not among your saved hosts here, so they can\'t be used yet.}} In the app, turn on Account > Synced Connections > Show My Hosts in the Web Console, and check the router isn\'t set to Keep Off the Web Console.'**
  String wakeRouterMissing(int count);

  /// No description provided for @wakeRouterNetworksLabel.
  ///
  /// In en, this message translates to:
  /// **'Networks'**
  String get wakeRouterNetworksLabel;

  /// No description provided for @wakeRouterReadingShort.
  ///
  /// In en, this message translates to:
  /// **'Reading…'**
  String get wakeRouterReadingShort;

  /// No description provided for @wakeRouterTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust and Detect'**
  String get wakeRouterTrust;

  /// No description provided for @wakeRouterSignInNote.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {name} to read the networks it\'s on. This isn\'t saved.'**
  String wakeRouterSignInNote(String name);

  /// No description provided for @wakeRouterSignInNeeded.
  ///
  /// In en, this message translates to:
  /// **'Sign in to read its networks.'**
  String get wakeRouterSignInNeeded;

  /// No description provided for @activityDiffLine.
  ///
  /// In en, this message translates to:
  /// **'{label}: {was} to {now}'**
  String activityDiffLine(String label, String was, String now);

  /// No description provided for @activityDiffNone.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get activityDiffNone;

  /// No description provided for @activityLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get activityLoading;

  /// No description provided for @activitySearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Search Activity'**
  String get activitySearchLabel;

  /// No description provided for @activityShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get activityShow;

  /// No description provided for @filesActionsFor.
  ///
  /// In en, this message translates to:
  /// **'Actions for {name}'**
  String filesActionsFor(String name);

  /// No description provided for @filesAsksFirst.
  ///
  /// In en, this message translates to:
  /// **'Asks someone at the computer first: connect to send files'**
  String get filesAsksFirst;

  /// No description provided for @filesBrowseIntro.
  ///
  /// In en, this message translates to:
  /// **'Browse, download and send files on {name} without opening its screen.'**
  String filesBrowseIntro(String name);

  /// No description provided for @filesComputerOffline.
  ///
  /// In en, this message translates to:
  /// **'{name} is offline. Its files open once it\'s back.'**
  String filesComputerOffline(String name);

  /// No description provided for @filesConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get filesConnecting;

  /// No description provided for @filesDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected.'**
  String get filesDisconnected;

  /// No description provided for @filesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'A computer with Periscope\'s agent, or a saved SSH host, shows here.'**
  String get filesEmptyBody;

  /// No description provided for @filesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No Files to Open Yet'**
  String get filesEmptyTitle;

  /// No description provided for @filesFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get filesFolder;

  /// No description provided for @filesFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder Name'**
  String get filesFolderName;

  /// No description provided for @filesFolderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get filesFolderNameHint;

  /// No description provided for @filesHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get filesHome;

  /// No description provided for @filesIntro.
  ///
  /// In en, this message translates to:
  /// **'Browse, download and send files, without opening the screen.'**
  String get filesIntro;

  /// No description provided for @filesNewName.
  ///
  /// In en, this message translates to:
  /// **'New Name'**
  String get filesNewName;

  /// No description provided for @filesSentTo.
  ///
  /// In en, this message translates to:
  /// **'{file} sent to {host}.'**
  String filesSentTo(String file, String host);

  /// No description provided for @filesDropHere.
  ///
  /// In en, this message translates to:
  /// **'Drop to send to {host}'**
  String filesDropHere(String host);

  /// No description provided for @filesFoldersSkipped.
  ///
  /// In en, this message translates to:
  /// **'Folders were left out: send the files in them instead.'**
  String get filesFoldersSkipped;

  /// No description provided for @filesWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get filesWaiting;

  /// No description provided for @filesNameNoSlash.
  ///
  /// In en, this message translates to:
  /// **'A name can\'t have / or \\ in it.'**
  String get filesNameNoSlash;

  /// No description provided for @filesUploadTooBig.
  ///
  /// In en, this message translates to:
  /// **'Up to {size} at a time.'**
  String filesUploadTooBig(String size);

  /// No description provided for @filesLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop Transfers?'**
  String get filesLeaveTitle;

  /// No description provided for @filesLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Files are still on their way. Leaving stops them, and nothing half sent is kept.'**
  String get filesLeaveBody;

  /// No description provided for @filesLeave.
  ///
  /// In en, this message translates to:
  /// **'Stop and Leave'**
  String get filesLeave;

  /// No description provided for @fileClipGettingPercent.
  ///
  /// In en, this message translates to:
  /// **'Copying from {host}: {percent}%'**
  String fileClipGettingPercent(String host, int percent);

  /// No description provided for @filesSignInNote.
  ///
  /// In en, this message translates to:
  /// **'Nothing you type here is saved. It goes to the server only to sign in, and the server keeps the connection only while this page is open.'**
  String get filesSignInNote;

  /// No description provided for @peopleAdminsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 admin} other{{count} admins}}'**
  String peopleAdminsCount(int count);

  /// No description provided for @peopleLinkWorksOnce.
  ///
  /// In en, this message translates to:
  /// **'Works once, {when}.'**
  String peopleLinkWorksOnce(String when);

  /// No description provided for @peoplePerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get peoplePerson;

  /// No description provided for @peopleSummary.
  ///
  /// In en, this message translates to:
  /// **'{people}, {admins}'**
  String peopleSummary(String people, String admins);

  /// No description provided for @sessionsDisconnectedFrom.
  ///
  /// In en, this message translates to:
  /// **'Disconnected from {host}.'**
  String sessionsDisconnectedFrom(String host);

  /// No description provided for @sessionsEndForGood.
  ///
  /// In en, this message translates to:
  /// **'To stop someone for good, share the computer with fewer people or remove their account.'**
  String get sessionsEndForGood;

  /// No description provided for @sessionsInAnotherTab.
  ///
  /// In en, this message translates to:
  /// **'In another tab'**
  String get sessionsInAnotherTab;

  /// No description provided for @sessionsInControl.
  ///
  /// In en, this message translates to:
  /// **'in control'**
  String get sessionsInControl;

  /// No description provided for @sessionsIntroAdmin.
  ///
  /// In en, this message translates to:
  /// **'What\'s open now: yours, then everyone else\'s.'**
  String get sessionsIntroAdmin;

  /// No description provided for @sessionsIntroMember.
  ///
  /// In en, this message translates to:
  /// **'What\'s open now: yours, then who is on your computers.'**
  String get sessionsIntroMember;

  /// No description provided for @adminAlertsEmailBody.
  ///
  /// In en, this message translates to:
  /// **'Each admin with an address under Account.'**
  String get adminAlertsEmailBody;

  /// No description provided for @adminEmailSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get adminEmailSaving;

  /// No description provided for @adminEmailSecureBody.
  ///
  /// In en, this message translates to:
  /// **'On for port 465. Off for 587, which upgrades by itself where the server offers it.'**
  String get adminEmailSecureBody;

  /// No description provided for @adminEmailSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get adminEmailSending;

  /// No description provided for @adminEmailTestBody.
  ///
  /// In en, this message translates to:
  /// **'Tries what\'s in the form now, without saving it.'**
  String get adminEmailTestBody;

  /// No description provided for @adminEmailTestTitle.
  ///
  /// In en, this message translates to:
  /// **'Send a Test Email'**
  String get adminEmailTestTitle;

  /// No description provided for @adminEmailTurnedOff.
  ///
  /// In en, this message translates to:
  /// **'Email is off.'**
  String get adminEmailTurnedOff;

  /// No description provided for @adminPasswords.
  ///
  /// In en, this message translates to:
  /// **'Passwords'**
  String get adminPasswords;

  /// No description provided for @adminServerNameHint.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get adminServerNameHint;

  /// No description provided for @adminSsoAddsPeople.
  ///
  /// In en, this message translates to:
  /// **'adds new people'**
  String get adminSsoAddsPeople;

  /// No description provided for @adminSsoAdminsBy.
  ///
  /// In en, this message translates to:
  /// **'admins by {claim}'**
  String adminSsoAdminsBy(String claim);

  /// No description provided for @adminSsoAutoRegisterBody.
  ///
  /// In en, this message translates to:
  /// **'Anyone the provider lets in gets a member account, with no password. Leave it off to add people yourself.'**
  String get adminSsoAutoRegisterBody;

  /// No description provided for @adminSsoEditName.
  ///
  /// In en, this message translates to:
  /// **'Edit {name}'**
  String adminSsoEditName(String name);

  /// No description provided for @adminSsoEnabledBody.
  ///
  /// In en, this message translates to:
  /// **'Off hides its button, and keeps everything else.'**
  String get adminSsoEnabledBody;

  /// No description provided for @adminSsoIssuerHint.
  ///
  /// In en, this message translates to:
  /// **'The provider\'s address, as it names itself. Periscope finds the rest at that address + /.well-known/openid-configuration.'**
  String get adminSsoIssuerHint;

  /// No description provided for @adminSsoLinkByEmailBody.
  ///
  /// In en, this message translates to:
  /// **'When the provider says an address is verified and another provider already proved it\'s one person\'s here, they\'re signed in as them. Someone with a password adds a provider from Account.'**
  String get adminSsoLinkByEmailBody;

  /// No description provided for @adminSsoLinkedByHand.
  ///
  /// In en, this message translates to:
  /// **'Linked by hand only'**
  String get adminSsoLinkedByHand;

  /// No description provided for @adminSsoLinksByEmail.
  ///
  /// In en, this message translates to:
  /// **'Links by verified email'**
  String get adminSsoLinksByEmail;

  /// No description provided for @adminSsoLockedTip.
  ///
  /// In en, this message translates to:
  /// **'Set by PERISCOPE_OIDC_... in the server\'s environment'**
  String get adminSsoLockedTip;

  /// No description provided for @adminSsoNameHint.
  ///
  /// In en, this message translates to:
  /// **'People see \"Sign in with {name}\".'**
  String adminSsoNameHint(String name);

  /// No description provided for @adminSsoOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get adminSsoOff;

  /// No description provided for @adminSsoPreset.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get adminSsoPreset;

  /// No description provided for @adminSsoPresetOther.
  ///
  /// In en, this message translates to:
  /// **'Another'**
  String get adminSsoPresetOther;

  /// No description provided for @adminSsoRedirect.
  ///
  /// In en, this message translates to:
  /// **'Redirect Address'**
  String get adminSsoRedirect;

  /// No description provided for @adminSsoRegisterFirst.
  ///
  /// In en, this message translates to:
  /// **'Register Periscope with the provider first, with this as its redirect address:'**
  String get adminSsoRegisterFirst;

  /// No description provided for @backupServerBackingUp.
  ///
  /// In en, this message translates to:
  /// **'Backing Up…'**
  String get backupServerBackingUp;

  /// No description provided for @backupServerEveryDay.
  ///
  /// In en, this message translates to:
  /// **'A backup every day at {at}.'**
  String backupServerEveryDay(String at);

  /// No description provided for @backupServerEveryMonth.
  ///
  /// In en, this message translates to:
  /// **'A backup on the 1st of every month at {at}.'**
  String backupServerEveryMonth(String at);

  /// No description provided for @backupServerEverySunday.
  ///
  /// In en, this message translates to:
  /// **'A backup every Sunday at {at}.'**
  String backupServerEverySunday(String at);

  /// No description provided for @backupServerFolder.
  ///
  /// In en, this message translates to:
  /// **'Kept in {folder}.'**
  String backupServerFolder(String folder);

  /// No description provided for @backupServerFolderInData.
  ///
  /// In en, this message translates to:
  /// **'Kept in {folder}, inside the data folder: a copy somewhere else (another disk or machine) is what protects you from losing the disk. Point PERISCOPE_BACKUP_PATH at one, or download them.'**
  String backupServerFolderInData(String folder);

  /// No description provided for @backupServerNext.
  ///
  /// In en, this message translates to:
  /// **'Next: {when}.'**
  String backupServerNext(String when);

  /// No description provided for @backupServerTimeIn.
  ///
  /// In en, this message translates to:
  /// **'{time} {zone}'**
  String backupServerTimeIn(String time, String zone);

  /// No description provided for @deployBuildHash.
  ///
  /// In en, this message translates to:
  /// **'Build {sha}'**
  String deployBuildHash(String sha);

  /// No description provided for @deployIntro.
  ///
  /// In en, this message translates to:
  /// **'Add many computers at once, and keep every agent up to date.'**
  String get deployIntro;

  /// No description provided for @deployKeyDaysOption.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String deployKeyDaysOption(int count);

  /// No description provided for @deployKeyLink.
  ///
  /// In en, this message translates to:
  /// **'Or Open This Link There'**
  String get deployKeyLink;

  /// No description provided for @deployKeyNameHint.
  ///
  /// In en, this message translates to:
  /// **'Office laptops'**
  String get deployKeyNameHint;

  /// No description provided for @deployKeyRevoked.
  ///
  /// In en, this message translates to:
  /// **'The deploy key “{name}” is off.'**
  String deployKeyRevoked(String name);

  /// No description provided for @deployKeyUntilOff.
  ///
  /// In en, this message translates to:
  /// **'Until turned off'**
  String get deployKeyUntilOff;

  /// No description provided for @deployKeyWorksFor.
  ///
  /// In en, this message translates to:
  /// **'Works For'**
  String get deployKeyWorksFor;

  /// No description provided for @deployKeysHideOff.
  ///
  /// In en, this message translates to:
  /// **'Hide {count} Turned Off'**
  String deployKeysHideOff(int count);

  /// No description provided for @deployKeysNoneBody.
  ///
  /// In en, this message translates to:
  /// **'Make one to add many computers with a single install command.'**
  String get deployKeysNoneBody;

  /// No description provided for @deployKeysNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'No Deploy Keys Yet'**
  String get deployKeysNoneTitle;

  /// No description provided for @deployKeysShowOff.
  ///
  /// In en, this message translates to:
  /// **'Show {count} Turned Off'**
  String deployKeysShowOff(int count);

  /// No description provided for @deployNoBuildPut.
  ///
  /// In en, this message translates to:
  /// **'No build on this server. Put {file} in its agents folder.'**
  String deployNoBuildPut(String file);

  /// No description provided for @deployNoteAfterSession.
  ///
  /// In en, this message translates to:
  /// **', after the session'**
  String get deployNoteAfterSession;

  /// No description provided for @deployNoteOffline.
  ///
  /// In en, this message translates to:
  /// **', offline'**
  String get deployNoteOffline;

  /// No description provided for @deployVersionUnknown.
  ///
  /// In en, this message translates to:
  /// **'Version unknown'**
  String get deployVersionUnknown;

  /// No description provided for @deployOnBuild.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{current} of 1 computer is on this server\'s build.} other{{current} of {count} computers are on this server\'s build.}}'**
  String deployOnBuild(int current, int count);

  /// No description provided for @deployUpdateOne.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get deployUpdateOne;

  /// No description provided for @installFor.
  ///
  /// In en, this message translates to:
  /// **'Install For'**
  String get installFor;

  /// No description provided for @installPlatform.
  ///
  /// In en, this message translates to:
  /// **'Platform'**
  String get installPlatform;

  /// No description provided for @serverAddressFromPage.
  ///
  /// In en, this message translates to:
  /// **'The one this page came from. Set PERISCOPE_PUBLIC_URL to fix it.'**
  String get serverAddressFromPage;

  /// No description provided for @serverAddressSet.
  ///
  /// In en, this message translates to:
  /// **'Set by PERISCOPE_PUBLIC_URL.'**
  String get serverAddressSet;

  /// No description provided for @serverIntro.
  ///
  /// In en, this message translates to:
  /// **'This server\'s name, who can sign in and how, and what it can do.'**
  String get serverIntro;

  /// No description provided for @serverRelayBody.
  ///
  /// In en, this message translates to:
  /// **'For computers and viewers that can\'t reach each other directly. UDP port {port} has to be open to it.'**
  String serverRelayBody(int port);

  /// No description provided for @serverRelayOffBody.
  ///
  /// In en, this message translates to:
  /// **'Off. Connections only work where the two ends can reach each other directly. To turn it on, forward a UDP port to this server and set PERISCOPE_RELAY_ADDRESS.'**
  String get serverRelayOffBody;

  /// No description provided for @serverRelayOnly.
  ///
  /// In en, this message translates to:
  /// **'Every connection is relayed, for testing (PERISCOPE_RELAY_ONLY).'**
  String get serverRelayOnly;

  /// No description provided for @serverRelayPort.
  ///
  /// In en, this message translates to:
  /// **'Port {port}'**
  String serverRelayPort(int port);

  /// No description provided for @toastDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get toastDismiss;

  /// No description provided for @apiUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server. Check your connection and try again.'**
  String get apiUnreachable;

  /// No description provided for @loginBackToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Back to Sign In'**
  String get loginBackToSignIn;

  /// No description provided for @setupCodeFirst.
  ///
  /// In en, this message translates to:
  /// **'Enter the setup code first.'**
  String get setupCodeFirst;

  /// No description provided for @setupRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring from the backup.'**
  String get setupRestoring;

  /// No description provided for @setupNotBack.
  ///
  /// In en, this message translates to:
  /// **'The server hasn\'t come back. Start it again, then reload this page.'**
  String get setupNotBack;

  /// No description provided for @setupCodeHint.
  ///
  /// In en, this message translates to:
  /// **'It\'s in the server\'s log, with a link that fills it in, so only whoever runs the server can set it up: {command}.'**
  String setupCodeHint(String command);

  /// No description provided for @setupCodeFromLink.
  ///
  /// In en, this message translates to:
  /// **'The setup code came with the link.'**
  String get setupCodeFromLink;

  /// No description provided for @setupRestoreInstead.
  ///
  /// In en, this message translates to:
  /// **'Restore from a Backup Instead'**
  String get setupRestoreInstead;

  /// No description provided for @joinLinkBadTitle.
  ///
  /// In en, this message translates to:
  /// **'This Link Doesn\'t Work'**
  String get joinLinkBadTitle;

  /// No description provided for @joinLinkBadBody.
  ///
  /// In en, this message translates to:
  /// **'This server didn\'t make it. Check it was copied whole, or ask for a new one.'**
  String get joinLinkBadBody;

  /// No description provided for @joinDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'It\'s In'**
  String get joinDoneTitle;

  /// No description provided for @joinDoneBody.
  ///
  /// In en, this message translates to:
  /// **'The computer that ran the command is in {inviter}\'s Periscope. You can close this page; its agent starts on its own from now on.'**
  String joinDoneBody(String inviter);

  /// No description provided for @joinUsedTitle.
  ///
  /// In en, this message translates to:
  /// **'Already Used'**
  String get joinUsedTitle;

  /// No description provided for @joinUsedBody.
  ///
  /// In en, this message translates to:
  /// **'This link has added a computer already, and each one works once. Ask {inviter} for a new one.'**
  String joinUsedBody(String inviter);

  /// No description provided for @joinExpiredTitle.
  ///
  /// In en, this message translates to:
  /// **'This Link Has Run Out'**
  String get joinExpiredTitle;

  /// No description provided for @joinExpiredDeployKey.
  ///
  /// In en, this message translates to:
  /// **'This deploy key is off, or has added all the computers it may. Ask {inviter} for a new one.'**
  String joinExpiredDeployKey(String inviter);

  /// No description provided for @joinExpiredLink.
  ///
  /// In en, this message translates to:
  /// **'Install links work for a day. Ask {inviter} for a new one.'**
  String joinExpiredLink(String inviter);

  /// No description provided for @joinInvitedBody.
  ///
  /// In en, this message translates to:
  /// **'{inviter} invited this computer to their Periscope. Once it\'s in, they can reach it from anywhere.'**
  String joinInvitedBody(String inviter);

  /// No description provided for @joinStepPaste.
  ///
  /// In en, this message translates to:
  /// **'Pick who it\'s for, then paste the command. It downloads the agent and joins.'**
  String get joinStepPaste;

  /// No description provided for @joinStepWindows.
  ///
  /// In en, this message translates to:
  /// **'Its icon appears by the clock, and it\'s reachable from anywhere. That\'s all.'**
  String get joinStepWindows;

  /// No description provided for @joinStepLinux.
  ///
  /// In en, this message translates to:
  /// **'When your desktop asks to share the screen, allow it. That\'s all.'**
  String get joinStepLinux;

  /// No description provided for @joinUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Periscope Agent runs on Windows and Linux; macOS is on the way. Open this link on the computer you\'re adding.'**
  String get joinUnsupported;

  /// No description provided for @joinInstallLink.
  ///
  /// In en, this message translates to:
  /// **'Install Link'**
  String get joinInstallLink;

  /// No description provided for @joinManual.
  ///
  /// In en, this message translates to:
  /// **'Rather Do It by Hand?'**
  String get joinManual;

  /// No description provided for @joinDownloadAgent.
  ///
  /// In en, this message translates to:
  /// **'Download the agent:'**
  String get joinDownloadAgent;

  /// No description provided for @joinDownloadWindows.
  ///
  /// In en, this message translates to:
  /// **'Windows (x64)'**
  String get joinDownloadWindows;

  /// No description provided for @joinWindowsService.
  ///
  /// In en, this message translates to:
  /// **'Then, in the folder it\'s in, install it for the whole computer and join (PowerShell; Windows asks for an administrator):'**
  String get joinWindowsService;

  /// No description provided for @joinWindowsUser.
  ///
  /// In en, this message translates to:
  /// **'Or, without an administrator, for you only:'**
  String get joinWindowsUser;

  /// No description provided for @joinDownloadForCpu.
  ///
  /// In en, this message translates to:
  /// **'Download the agent for the computer\'s processor:'**
  String get joinDownloadForCpu;

  /// No description provided for @joinDownloadIntel.
  ///
  /// In en, this message translates to:
  /// **'Intel or AMD (x86_64)'**
  String get joinDownloadIntel;

  /// No description provided for @joinDownloadArm.
  ///
  /// In en, this message translates to:
  /// **'ARM (aarch64)'**
  String get joinDownloadArm;

  /// No description provided for @joinLinuxSteps.
  ///
  /// In en, this message translates to:
  /// **'Then, in the folder it\'s in, make it runnable, join and install:'**
  String get joinLinuxSteps;

  /// No description provided for @joinMany.
  ///
  /// In en, this message translates to:
  /// **'This link adds computers.'**
  String get joinMany;

  /// No description provided for @joinManyLeft.
  ///
  /// In en, this message translates to:
  /// **'This link adds computers, {count} more.'**
  String joinManyLeft(int count);

  /// No description provided for @joinManyUntil.
  ///
  /// In en, this message translates to:
  /// **'This link adds computers, {expires}.'**
  String joinManyUntil(String expires);

  /// No description provided for @joinManyLeftUntil.
  ///
  /// In en, this message translates to:
  /// **'This link adds computers, {count} more, {expires}.'**
  String joinManyLeftUntil(int count, String expires);

  /// No description provided for @joinWorksOnce.
  ///
  /// In en, this message translates to:
  /// **'This link works once, {expires}.'**
  String joinWorksOnce(String expires);

  /// No description provided for @inviteLinkBad.
  ///
  /// In en, this message translates to:
  /// **'This link isn\'t one this server made. Check it was copied whole.'**
  String get inviteLinkBad;

  /// No description provided for @inviteGoToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Go to Sign In'**
  String get inviteGoToSignIn;

  /// No description provided for @inviteJoinTitle.
  ///
  /// In en, this message translates to:
  /// **'Join Periscope'**
  String get inviteJoinTitle;

  /// No description provided for @inviteInvitedAdminBody.
  ///
  /// In en, this message translates to:
  /// **'{by} invited you as an admin. Choose how you\'ll sign in.'**
  String inviteInvitedAdminBody(String by);

  /// No description provided for @helpGetHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'Get Help'**
  String get helpGetHelpTitle;

  /// No description provided for @helpTypeCode.
  ///
  /// In en, this message translates to:
  /// **'Type the code the person helping you gave you.'**
  String get helpTypeCode;

  /// No description provided for @helpCodeField.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get helpCodeField;

  /// No description provided for @helpLinkBadBody.
  ///
  /// In en, this message translates to:
  /// **'It isn\'t a help link from this server. Check it was copied whole, or ask for a new one.'**
  String get helpLinkBadBody;

  /// No description provided for @helpUsedBody.
  ///
  /// In en, this message translates to:
  /// **'Each help link works once. If you still need help, ask {inviter} for a new one.'**
  String helpUsedBody(String inviter);

  /// No description provided for @helpExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Help links work for an hour. Ask {inviter} for a new one.'**
  String helpExpiredBody(String inviter);

  /// No description provided for @helpFromTitle.
  ///
  /// In en, this message translates to:
  /// **'Get Help from {inviter}'**
  String helpFromTitle(String inviter);

  /// No description provided for @helpFromBody.
  ///
  /// In en, this message translates to:
  /// **'{inviter} can see and control this computer, to help, once you allow it. Nothing is installed, and it ends when you close the window it runs in.'**
  String helpFromBody(String inviter);

  /// No description provided for @helpStepTerminal.
  ///
  /// In en, this message translates to:
  /// **'Open a terminal (Ctrl+Alt+T on most computers), paste this, and press Enter.'**
  String get helpStepTerminal;

  /// No description provided for @helpCommandField.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get helpCommandField;

  /// No description provided for @helpStepAllow.
  ///
  /// In en, this message translates to:
  /// **'When your computer asks whether to let {inviter} in, choose Allow. First, it may ask to share your screen.'**
  String helpStepAllow(String inviter);

  /// No description provided for @helpStepClose.
  ///
  /// In en, this message translates to:
  /// **'When you\'re done, close the terminal. {inviter} can\'t connect again after that.'**
  String helpStepClose(String inviter);

  /// No description provided for @helpPhoneBody.
  ///
  /// In en, this message translates to:
  /// **'{inviter} can see this phone, and tap and type for you if you let them, once you allow it. It ends when you tap Stop.'**
  String helpPhoneBody(String inviter);

  /// No description provided for @helpPhoneStepApp.
  ///
  /// In en, this message translates to:
  /// **'Install the Periscope app on this phone, if it isn\'t there yet. Do it before you\'re on a call with your helper: Android may not allow installing apps during one.'**
  String get helpPhoneStepApp;

  /// No description provided for @helpPhoneGetApp.
  ///
  /// In en, this message translates to:
  /// **'Get Periscope'**
  String get helpPhoneGetApp;

  /// No description provided for @helpPhoneInstallHint.
  ///
  /// In en, this message translates to:
  /// **'Once it\'s downloaded, open it. If Android asks, allow this browser to install apps, then come back here.'**
  String get helpPhoneInstallHint;

  /// No description provided for @helpScreenBody.
  ///
  /// In en, this message translates to:
  /// **'{inviter} can see the screen or window you choose, and point at things on it, until you stop. Nothing is installed.'**
  String helpScreenBody(String inviter);

  /// No description provided for @helpScreenStepShare.
  ///
  /// In en, this message translates to:
  /// **'Choose Share My Screen, then pick what {inviter} sees: your entire screen, or one window.'**
  String helpScreenStepShare(String inviter);

  /// No description provided for @helpScreenShare.
  ///
  /// In en, this message translates to:
  /// **'Share My Screen'**
  String get helpScreenShare;

  /// No description provided for @helpScreenStepAllow.
  ///
  /// In en, this message translates to:
  /// **'When {inviter} connects, check the code matches theirs, then choose Allow.'**
  String helpScreenStepAllow(String inviter);

  /// No description provided for @helpScreenControlInstead.
  ///
  /// In en, this message translates to:
  /// **'Let {inviter} Control This Computer'**
  String helpScreenControlInstead(String inviter);

  /// No description provided for @helpScreenUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t share your screen. Open this link in Chrome, Edge, Firefox or Safari on a computer.'**
  String get helpScreenUnsupported;

  /// No description provided for @helpScreenNeedsHttps.
  ///
  /// In en, this message translates to:
  /// **'Sharing your screen needs this page\'s secure address (https://). Ask {inviter} for it.'**
  String helpScreenNeedsHttps(String inviter);

  /// No description provided for @helpScreenCouldntShare.
  ///
  /// In en, this message translates to:
  /// **'Your screen wasn\'t shared. Choose Share My Screen to try again.'**
  String get helpScreenCouldntShare;

  /// No description provided for @helpScreenWaitingBody.
  ///
  /// In en, this message translates to:
  /// **'Keep this page open. You\'re asked before they see anything.'**
  String get helpScreenWaitingBody;

  /// No description provided for @helpScreenLost.
  ///
  /// In en, this message translates to:
  /// **'Connection lost. Trying again…'**
  String get helpScreenLost;

  /// No description provided for @helpScreenPopOut.
  ///
  /// In en, this message translates to:
  /// **'Pop Out'**
  String get helpScreenPopOut;

  /// No description provided for @helpScreenPopOutHint.
  ///
  /// In en, this message translates to:
  /// **'Keeps this in a small window over your other apps, where you see where {by} points.'**
  String helpScreenPopOutHint(String by);

  /// No description provided for @helpScreenPoppedOut.
  ///
  /// In en, this message translates to:
  /// **'This is in a small window over your other apps now. Close that window to bring it back here.'**
  String get helpScreenPoppedOut;

  /// No description provided for @helpWindowsStepDownload.
  ///
  /// In en, this message translates to:
  /// **'Download Periscope Help, then open it.'**
  String get helpWindowsStepDownload;

  /// No description provided for @helpWindowsDownload.
  ///
  /// In en, this message translates to:
  /// **'Download Periscope Help'**
  String get helpWindowsDownload;

  /// No description provided for @helpWindowsStepWarning.
  ///
  /// In en, this message translates to:
  /// **'If your browser says it isn\'t commonly downloaded, keep it. If Windows says it protected your PC, choose More info, then Run anyway.'**
  String get helpWindowsStepWarning;

  /// No description provided for @helpWindowsNothingInstalled.
  ///
  /// In en, this message translates to:
  /// **'Nothing is installed. When you\'re done, close its window; you can delete the file then.'**
  String get helpWindowsNothingInstalled;

  /// No description provided for @helpHandoffStepCommand.
  ///
  /// In en, this message translates to:
  /// **'Open a terminal, paste this, and press Enter.'**
  String get helpHandoffStepCommand;

  /// No description provided for @helpHandoffExpired.
  ///
  /// In en, this message translates to:
  /// **'That download ran out before it was opened. Try again for a new one.'**
  String get helpHandoffExpired;

  /// No description provided for @helpHandoffRunning.
  ///
  /// In en, this message translates to:
  /// **'Periscope Help is running. {inviter} can control this computer from it now, and you can stop sharing here.'**
  String helpHandoffRunning(String inviter);

  /// No description provided for @helpKeepTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep Periscope Agent?'**
  String get helpKeepTitle;

  /// No description provided for @helpKeepBody.
  ///
  /// In en, this message translates to:
  /// **'So {inviter} can help again, without a new code. It\'s installed on this computer and joined to {inviter}\'s server, and it asks you every time before anyone connects. You can uninstall it whenever you like.'**
  String helpKeepBody(String inviter);

  /// No description provided for @helpKeepButton.
  ///
  /// In en, this message translates to:
  /// **'Keep Periscope Agent'**
  String get helpKeepButton;

  /// No description provided for @helpKeepNo.
  ///
  /// In en, this message translates to:
  /// **'No Thanks'**
  String get helpKeepNo;

  /// No description provided for @helpScreenPreview.
  ///
  /// In en, this message translates to:
  /// **'What {by} sees'**
  String helpScreenPreview(String by);

  /// No description provided for @helpPhoneStepOpen.
  ///
  /// In en, this message translates to:
  /// **'Open this link in Periscope, then tap Start.'**
  String get helpPhoneStepOpen;

  /// No description provided for @helpPhoneOpen.
  ///
  /// In en, this message translates to:
  /// **'Open in Periscope'**
  String get helpPhoneOpen;

  /// No description provided for @helpPhoneStepAllow.
  ///
  /// In en, this message translates to:
  /// **'When Periscope asks whether to let {inviter} in, choose Allow, then let Android share your screen.'**
  String helpPhoneStepAllow(String inviter);

  /// No description provided for @helpPhoneStepStop.
  ///
  /// In en, this message translates to:
  /// **'When you\'re done, tap Stop. {inviter} can\'t connect again after that.'**
  String helpPhoneStepStop(String inviter);

  /// No description provided for @helpWorksOnceHour.
  ///
  /// In en, this message translates to:
  /// **'This link works once, within the hour.'**
  String get helpWorksOnceHour;

  /// No description provided for @getHelpEntryBody.
  ///
  /// In en, this message translates to:
  /// **'Let someone you trust see this phone and help.'**
  String get getHelpEntryBody;

  /// No description provided for @getHelpIntro.
  ///
  /// In en, this message translates to:
  /// **'Someone helping you can see your screen and, if you let them, tap and type for you. Type the code they read out and their server\'s address.'**
  String get getHelpIntro;

  /// No description provided for @getHelpServer.
  ///
  /// In en, this message translates to:
  /// **'Their Server'**
  String get getHelpServer;

  /// No description provided for @getHelpServerHint.
  ///
  /// In en, this message translates to:
  /// **'remote.example.com'**
  String get getHelpServerHint;

  /// No description provided for @getHelpCodeShort.
  ///
  /// In en, this message translates to:
  /// **'The code is nine digits.'**
  String get getHelpCodeShort;

  /// No description provided for @getHelpNoServer.
  ///
  /// In en, this message translates to:
  /// **'Type the server address your helper gave you.'**
  String get getHelpNoServer;

  /// No description provided for @getHelpBadLink.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a Get Help link.'**
  String get getHelpBadLink;

  /// No description provided for @getHelpUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach {server}. Check the address and your connection.'**
  String getHelpUnreachable(String server);

  /// No description provided for @getHelpSomeone.
  ///
  /// In en, this message translates to:
  /// **'Your helper'**
  String get getHelpSomeone;

  /// No description provided for @getHelpReadyBody.
  ///
  /// In en, this message translates to:
  /// **'When you start, {inviter} can ask to see your screen. You\'re asked first, and you can stop at any time.'**
  String getHelpReadyBody(String inviter);

  /// No description provided for @getHelpControlTitle.
  ///
  /// In en, this message translates to:
  /// **'Let Them Tap and Type'**
  String get getHelpControlTitle;

  /// No description provided for @getHelpControlOn.
  ///
  /// In en, this message translates to:
  /// **'On. They can tap, swipe and type for you while they watch.'**
  String get getHelpControlOn;

  /// No description provided for @getHelpControlOff.
  ///
  /// In en, this message translates to:
  /// **'Off. They can only watch. To let them control this phone, turn on Periscope Get Help in Accessibility settings.'**
  String get getHelpControlOff;

  /// No description provided for @getHelpControlOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Accessibility Settings'**
  String get getHelpControlOpen;

  /// No description provided for @getHelpControlCall.
  ///
  /// In en, this message translates to:
  /// **'You\'re on a call, and Android won\'t let control be turned on during one. Hang up, turn it on, then call your helper back.'**
  String get getHelpControlCall;

  /// No description provided for @getHelpControlRestricted.
  ///
  /// In en, this message translates to:
  /// **'If Android says the setting is restricted, open Periscope in Settings > Apps, tap the menu, and choose Allow restricted settings first.'**
  String get getHelpControlRestricted;

  /// No description provided for @getHelpStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get getHelpStart;

  /// No description provided for @getHelpWaitingTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for {inviter}'**
  String getHelpWaitingTitle(String inviter);

  /// No description provided for @getHelpWaitingBody.
  ///
  /// In en, this message translates to:
  /// **'Keep Periscope open. You\'re asked before they see anything.'**
  String get getHelpWaitingBody;

  /// No description provided for @getHelpAskTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow {by} to See Your Screen?'**
  String getHelpAskTitle(String by);

  /// No description provided for @getHelpAskBody.
  ///
  /// In en, this message translates to:
  /// **'Only if you expect them. They see this code too:'**
  String get getHelpAskBody;

  /// No description provided for @getHelpAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get getHelpAllow;

  /// No description provided for @getHelpDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get getHelpDeny;

  /// No description provided for @getHelpWatchingTitle.
  ///
  /// In en, this message translates to:
  /// **'{by} Is Watching'**
  String getHelpWatchingTitle(String by);

  /// No description provided for @getHelpWatchingBody.
  ///
  /// In en, this message translates to:
  /// **'Your screen is being shared.'**
  String get getHelpWatchingBody;

  /// No description provided for @getHelpWatchingControl.
  ///
  /// In en, this message translates to:
  /// **'They can tap and type.'**
  String get getHelpWatchingControl;

  /// No description provided for @getHelpWatchingViewOnly.
  ///
  /// In en, this message translates to:
  /// **'They can only watch.'**
  String get getHelpWatchingViewOnly;

  /// No description provided for @getHelpSharingTitle.
  ///
  /// In en, this message translates to:
  /// **'Sharing your screen with {by}'**
  String getHelpSharingTitle(String by);

  /// No description provided for @getHelpSharingBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope Get Help. Tap Stop to end it.'**
  String get getHelpSharingBody;

  /// No description provided for @getHelpStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get getHelpStop;

  /// No description provided for @getHelpOnTitle.
  ///
  /// In en, this message translates to:
  /// **'Get Help Is On'**
  String get getHelpOnTitle;

  /// No description provided for @getHelpOnBody.
  ///
  /// In en, this message translates to:
  /// **'Periscope is waiting for {inviter}. Tap Stop to end it.'**
  String getHelpOnBody(String inviter);

  /// No description provided for @getHelpSharingChannel.
  ///
  /// In en, this message translates to:
  /// **'Screen Sharing (Get Help)'**
  String get getHelpSharingChannel;

  /// No description provided for @getHelpAlertsChannel.
  ///
  /// In en, this message translates to:
  /// **'Get Help Messages'**
  String get getHelpAlertsChannel;

  /// No description provided for @getHelpAskAgainTitle.
  ///
  /// In en, this message translates to:
  /// **'{by} Wants to See Your Screen'**
  String getHelpAskAgainTitle(String by);

  /// No description provided for @getHelpAskAgainBody.
  ///
  /// In en, this message translates to:
  /// **'Open Periscope to allow or deny it.'**
  String get getHelpAskAgainBody;

  /// No description provided for @getHelpReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get getHelpReply;

  /// No description provided for @getHelpReplyEnded.
  ///
  /// In en, this message translates to:
  /// **'Get Help has ended, so your reply wasn\'t sent.'**
  String get getHelpReplyEnded;

  /// No description provided for @getHelpNotificationsOff.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for Periscope, so Stop is only here, and you won\'t see messages or questions while you\'re in another app. You can turn them on in Settings > Apps > Periscope > Notifications.'**
  String get getHelpNotificationsOff;

  /// No description provided for @getHelpStillAllowed.
  ///
  /// In en, this message translates to:
  /// **'Periscope can still do these. Turn off what you don\'t need for anything else:'**
  String get getHelpStillAllowed;

  /// No description provided for @getHelpStillControl.
  ///
  /// In en, this message translates to:
  /// **'Tap and type (Accessibility)'**
  String get getHelpStillControl;

  /// No description provided for @getHelpStillAllFiles.
  ///
  /// In en, this message translates to:
  /// **'All Files Access'**
  String get getHelpStillAllFiles;

  /// No description provided for @getHelpStillOverlay.
  ///
  /// In en, this message translates to:
  /// **'Display Over Other Apps'**
  String get getHelpStillOverlay;

  /// No description provided for @getHelpTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off'**
  String get getHelpTurnOff;

  /// No description provided for @getHelpStopSharing.
  ///
  /// In en, this message translates to:
  /// **'Stop Sharing'**
  String get getHelpStopSharing;

  /// No description provided for @getHelpEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'The Help Session Is Over'**
  String get getHelpEndedTitle;

  /// No description provided for @getHelpEndedHelper.
  ///
  /// In en, this message translates to:
  /// **'{inviter} ended it. Nothing is shared any more.'**
  String getHelpEndedHelper(String inviter);

  /// No description provided for @getHelpEndedHere.
  ///
  /// In en, this message translates to:
  /// **'You ended it. Nothing is shared any more.'**
  String get getHelpEndedHere;

  /// No description provided for @getHelpNoChat.
  ///
  /// In en, this message translates to:
  /// **'Messages with your helper show here.'**
  String get getHelpNoChat;

  /// No description provided for @getHelpPointTitle.
  ///
  /// In en, this message translates to:
  /// **'Let {by} Point and Draw'**
  String getHelpPointTitle(String by);

  /// No description provided for @getHelpPointBody.
  ///
  /// In en, this message translates to:
  /// **'{by} can circle things and draw on your screen to show you where to tap. Android asks once. Nothing is tapped for you.'**
  String getHelpPointBody(String by);

  /// No description provided for @getHelpPointOpen.
  ///
  /// In en, this message translates to:
  /// **'Allow Display Over Other Apps'**
  String get getHelpPointOpen;

  /// No description provided for @getHelpSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Share Sound'**
  String get getHelpSoundTitle;

  /// No description provided for @getHelpSoundBody.
  ///
  /// In en, this message translates to:
  /// **'{by} hears what this phone plays. Never the microphone or calls.'**
  String getHelpSoundBody(String by);

  /// No description provided for @getHelpSoundDenied.
  ///
  /// In en, this message translates to:
  /// **'Periscope wasn\'t allowed to share sound. You can allow it in Settings > Apps > Periscope > Permissions.'**
  String get getHelpSoundDenied;

  /// No description provided for @getHelpFilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get getHelpFilesTitle;

  /// No description provided for @getHelpFilesHint.
  ///
  /// In en, this message translates to:
  /// **'Files {by} sends you are saved in Downloads.'**
  String getHelpFilesHint(String by);

  /// No description provided for @getHelpFilesShare.
  ///
  /// In en, this message translates to:
  /// **'Share Files With {by}'**
  String getHelpFilesShare(String by);

  /// No description provided for @getHelpFilesOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get getHelpFilesOpen;

  /// No description provided for @getHelpFilesReach.
  ///
  /// In en, this message translates to:
  /// **'What {by} Can Reach'**
  String getHelpFilesReach(String by);

  /// No description provided for @getHelpFilesPicked.
  ///
  /// In en, this message translates to:
  /// **'Only Files I Share'**
  String get getHelpFilesPicked;

  /// No description provided for @getHelpFilesPickedBody.
  ///
  /// In en, this message translates to:
  /// **'The files you pick, and what they send you.'**
  String get getHelpFilesPickedBody;

  /// No description provided for @getHelpFilesBrowse.
  ///
  /// In en, this message translates to:
  /// **'This Phone, to Look At'**
  String get getHelpFilesBrowse;

  /// No description provided for @getHelpFilesBrowseBody.
  ///
  /// In en, this message translates to:
  /// **'They can browse and download any file here, but not change anything.'**
  String get getHelpFilesBrowseBody;

  /// No description provided for @getHelpFilesChange.
  ///
  /// In en, this message translates to:
  /// **'This Phone, to Change Too'**
  String get getHelpFilesChange;

  /// No description provided for @getHelpFilesChangeBody.
  ///
  /// In en, this message translates to:
  /// **'They can also rename and delete files, and put them anywhere.'**
  String get getHelpFilesChangeBody;

  /// No description provided for @getHelpFilesStorageAsk.
  ///
  /// In en, this message translates to:
  /// **'Turn on All Files Access for Periscope, then come back here.'**
  String get getHelpFilesStorageAsk;

  /// No description provided for @getHelpFilesSent.
  ///
  /// In en, this message translates to:
  /// **'From {by}'**
  String getHelpFilesSent(String by);

  /// No description provided for @getHelpFilesFetched.
  ///
  /// In en, this message translates to:
  /// **'Downloaded by {by}'**
  String getHelpFilesFetched(String by);

  /// No description provided for @getHelpFilesNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save this one in Downloads.'**
  String get getHelpFilesNotSaved;

  /// No description provided for @getHelpFilesSending.
  ///
  /// In en, this message translates to:
  /// **'{by} is sending this'**
  String getHelpFilesSending(String by);

  /// No description provided for @getHelpFilesDownloading.
  ///
  /// In en, this message translates to:
  /// **'{by} is downloading this'**
  String getHelpFilesDownloading(String by);

  /// No description provided for @getHelpFilesStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get getHelpFilesStop;

  /// No description provided for @getHelpFilesStopFile.
  ///
  /// In en, this message translates to:
  /// **'Stop {name}'**
  String getHelpFilesStopFile(String name);

  /// No description provided for @getHelpFilesStoppedSent.
  ///
  /// In en, this message translates to:
  /// **'You stopped this. Nothing of it was kept.'**
  String get getHelpFilesStoppedSent;

  /// No description provided for @getHelpFilesStoppedFetched.
  ///
  /// In en, this message translates to:
  /// **'You stopped this before {by} had all of it.'**
  String getHelpFilesStoppedFetched(String by);

  /// No description provided for @getHelpSharedFiles.
  ///
  /// In en, this message translates to:
  /// **'I shared {names} with you. It\'s in Browse Files, in Shared.'**
  String getHelpSharedFiles(String names);

  /// No description provided for @activityOnlyPerson.
  ///
  /// In en, this message translates to:
  /// **'Only {name}'**
  String activityOnlyPerson(String name);

  /// No description provided for @personSeeAllActivity.
  ///
  /// In en, this message translates to:
  /// **'See All Activity'**
  String get personSeeAllActivity;

  /// No description provided for @activityExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get activityExport;

  /// No description provided for @activityExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export Activity'**
  String get activityExportTitle;

  /// No description provided for @activityExportFor.
  ///
  /// In en, this message translates to:
  /// **'Export Activity for {name}'**
  String activityExportFor(String name);

  /// No description provided for @activityExportBody.
  ///
  /// In en, this message translates to:
  /// **'Every entry Activity shows with this search and filter, newest first.'**
  String get activityExportBody;

  /// No description provided for @activityExportBodyComputer.
  ///
  /// In en, this message translates to:
  /// **'Every entry for {name}, newest first.'**
  String activityExportBodyComputer(String name);

  /// No description provided for @activityExportBodyPerson.
  ///
  /// In en, this message translates to:
  /// **'Everything {name} did, newest first.'**
  String activityExportBodyPerson(String name);

  /// No description provided for @activityExportRange.
  ///
  /// In en, this message translates to:
  /// **'How Far Back'**
  String get activityExportRange;

  /// No description provided for @activityExportWeek.
  ///
  /// In en, this message translates to:
  /// **'7 Days'**
  String get activityExportWeek;

  /// No description provided for @activityExportMonth.
  ///
  /// In en, this message translates to:
  /// **'30 Days'**
  String get activityExportMonth;

  /// No description provided for @activityExportAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get activityExportAll;

  /// No description provided for @activityExportFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get activityExportFormat;

  /// No description provided for @activityExportCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV'**
  String get activityExportCsv;

  /// No description provided for @activityExportJson.
  ///
  /// In en, this message translates to:
  /// **'JSON'**
  String get activityExportJson;

  /// No description provided for @activityExportCsvHint.
  ///
  /// In en, this message translates to:
  /// **'Opens in a spreadsheet: time, person, computer, what happened, and where from.'**
  String get activityExportCsvHint;

  /// No description provided for @activityExportJsonHint.
  ///
  /// In en, this message translates to:
  /// **'The same, with every detail the server keeps, for scripts and other tools.'**
  String get activityExportJsonHint;

  /// No description provided for @activityExporting.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Exporting...} =1{Exporting 1 entry...} other{Exporting {shown} entries...}}'**
  String activityExporting(int count, String shown);

  /// No description provided for @activityExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t export Activity: {error}'**
  String activityExportFailed(String error);

  /// No description provided for @activityExportNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing to export: no entries match in that time.'**
  String get activityExportNone;

  /// No description provided for @activityExportSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}.'**
  String activityExportSaved(String name);

  /// No description provided for @activityExportSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the file.'**
  String get activityExportSaveFailed;

  /// No description provided for @activityExportOlderServer.
  ///
  /// In en, this message translates to:
  /// **'Update the server to export a computer\'s Activity.'**
  String get activityExportOlderServer;

  /// No description provided for @activityExportCsvType.
  ///
  /// In en, this message translates to:
  /// **'CSV Spreadsheet'**
  String get activityExportCsvType;

  /// No description provided for @activityExportJsonType.
  ///
  /// In en, this message translates to:
  /// **'JSON File'**
  String get activityExportJsonType;

  /// No description provided for @activityColTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get activityColTime;

  /// No description provided for @activityColPerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get activityColPerson;

  /// No description provided for @activityColComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get activityColComputer;

  /// No description provided for @activityColWhat.
  ///
  /// In en, this message translates to:
  /// **'What'**
  String get activityColWhat;

  /// No description provided for @activityColKind.
  ///
  /// In en, this message translates to:
  /// **'Kind'**
  String get activityColKind;

  /// No description provided for @activityColDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get activityColDetails;

  /// No description provided for @activityColAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get activityColAddress;

  /// No description provided for @filesConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace or Keep Both?'**
  String get filesConflictTitle;

  /// No description provided for @filesConflictBody.
  ///
  /// In en, this message translates to:
  /// **'{host} already has {name} in this folder. Replace it, or keep both and send this one as {other}.'**
  String filesConflictBody(String host, String name, String other);

  /// No description provided for @filesConflictBodyFolder.
  ///
  /// In en, this message translates to:
  /// **'{host} already has a folder named {name} here. Keep both and send this one as {other}, or skip it.'**
  String filesConflictBodyFolder(String host, String name, String other);

  /// No description provided for @filesConflictRest.
  ///
  /// In en, this message translates to:
  /// **'Do the Same for the Rest'**
  String get filesConflictRest;

  /// No description provided for @filesReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get filesReplace;

  /// No description provided for @filesKeepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep Both'**
  String get filesKeepBoth;

  /// No description provided for @filesSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get filesSkip;

  /// No description provided for @filesSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file skipped} other{{count} files skipped}}'**
  String filesSkipped(int count);

  /// No description provided for @filesCountOf.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String filesCountOf(String done, String total);

  /// No description provided for @filesCounting.
  ///
  /// In en, this message translates to:
  /// **'Counting…'**
  String get filesCounting;

  /// No description provided for @filesSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file in {folder} couldn\'t be copied: {names}} other{{count} files in {folder} couldn\'t be copied: {names}}}'**
  String filesSomeFailed(int count, String folder, String names);

  /// No description provided for @filesNameTaken.
  ///
  /// In en, this message translates to:
  /// **'Something by that name is already there.'**
  String get filesNameTaken;

  /// No description provided for @snippetsDeleted.
  ///
  /// In en, this message translates to:
  /// **'{name} deleted.'**
  String snippetsDeleted(String name);

  /// No description provided for @commonUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get commonUndo;

  /// No description provided for @powerThroughAgent.
  ///
  /// In en, this message translates to:
  /// **'Through Periscope Agent'**
  String get powerThroughAgent;

  /// No description provided for @powerAgentPerson.
  ///
  /// In en, this message translates to:
  /// **'Its agent runs as the person signed in there, not as the service, so its system may refuse.'**
  String get powerAgentPerson;

  /// No description provided for @powerAgentOld.
  ///
  /// In en, this message translates to:
  /// **'{host}\'s agent is too old for Power. Update the agent, then try again.'**
  String powerAgentOld(String host);

  /// No description provided for @powerAgentOldRestart.
  ///
  /// In en, this message translates to:
  /// **'{host}\'s agent is too old to put it to sleep or shut it down. Update the agent for those.'**
  String powerAgentOldRestart(String host);

  /// No description provided for @powerAgentOffline.
  ///
  /// In en, this message translates to:
  /// **'{host} is offline, so its agent can\'t be asked.'**
  String powerAgentOffline(String host);

  /// No description provided for @devicePowerBody.
  ///
  /// In en, this message translates to:
  /// **'Put this computer to sleep, restart it or shut it down, through its agent.'**
  String get devicePowerBody;

  /// No description provided for @evPowerFailed.
  ///
  /// In en, this message translates to:
  /// **'{pc} said yes to a power request, then couldn\'t carry it out: {why}'**
  String evPowerFailed(String pc, String why);

  /// No description provided for @evPowerFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'{pc} said yes to a power request, then couldn\'t carry it out'**
  String evPowerFailedPlain(String pc);

  /// No description provided for @bulkTagAdded.
  ///
  /// In en, this message translates to:
  /// **'Tag {tag} added.'**
  String bulkTagAdded(String tag);

  /// No description provided for @bulkTagRemoved.
  ///
  /// In en, this message translates to:
  /// **'Tag {tag} removed.'**
  String bulkTagRemoved(String tag);

  /// No description provided for @bulkTagAlready.
  ///
  /// In en, this message translates to:
  /// **'Already tagged {tag}.'**
  String bulkTagAlready(String tag);

  /// No description provided for @bulkTagDidNotHave.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t have the tag {tag}.'**
  String bulkTagDidNotHave(String tag);

  /// No description provided for @bulkTagFull.
  ///
  /// In en, this message translates to:
  /// **'It has {count} tags already, as many as it can have.'**
  String bulkTagFull(int count);

  /// No description provided for @bulkTagAddedSome.
  ///
  /// In en, this message translates to:
  /// **'Tag {tag} added to {changed} of {total}. The rest had it already.'**
  String bulkTagAddedSome(String tag, int changed, int total);

  /// No description provided for @bulkTagRemovedSome.
  ///
  /// In en, this message translates to:
  /// **'Tag {tag} removed from {changed} of {total}. The rest didn\'t have it.'**
  String bulkTagRemovedSome(String tag, int changed, int total);

  /// No description provided for @bulkTagAllHad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It already has the tag {tag}.} other{All {count} already have the tag {tag}.}}'**
  String bulkTagAllHad(int count, String tag);

  /// No description provided for @bulkTagNoneHad.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It doesn\'t have the tag {tag}.} other{None of the {count} has the tag {tag}.}}'**
  String bulkTagNoneHad(int count, String tag);

  /// No description provided for @editorDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard Changes?'**
  String get editorDiscardTitle;

  /// No description provided for @editorDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'What you changed here isn\'t saved yet.'**
  String get editorDiscardBody;

  /// No description provided for @editorKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep Editing'**
  String get editorKeepEditing;

  /// No description provided for @commonDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get commonDiscard;

  /// No description provided for @hostsDeleteJumpFor.
  ///
  /// In en, this message translates to:
  /// **'{names} {count, plural, =1{connects} other{connect}} through it, and won\'t until that\'s changed.'**
  String hostsDeleteJumpFor(String names, int count);

  /// No description provided for @hostsDeleteWakeFor.
  ///
  /// In en, this message translates to:
  /// **'{names} {count, plural, =1{wakes} other{wake}} through it, and won\'t until that\'s changed.'**
  String hostsDeleteWakeFor(String names, int count);

  /// No description provided for @editorForgetPassword.
  ///
  /// In en, this message translates to:
  /// **'Forget Saved Password'**
  String get editorForgetPassword;

  /// No description provided for @editorPasswordWillForget.
  ///
  /// In en, this message translates to:
  /// **'The saved password is forgotten when you save.'**
  String get editorPasswordWillForget;

  /// No description provided for @editorKeepPassword.
  ///
  /// In en, this message translates to:
  /// **'Keep It'**
  String get editorKeepPassword;

  /// No description provided for @computerWakeByOwner.
  ///
  /// In en, this message translates to:
  /// **'Asleep. {owner} or an admin can wake it.'**
  String computerWakeByOwner(String owner);

  /// No description provided for @computerWakeByOwnerNoName.
  ///
  /// In en, this message translates to:
  /// **'Asleep. Its owner or an admin can wake it.'**
  String get computerWakeByOwnerNoName;

  /// No description provided for @bulkWakeAwake.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It\'s awake.} other{All {count} are awake.}}'**
  String bulkWakeAwake(int count);

  /// No description provided for @bulkWakeLate.
  ///
  /// In en, this message translates to:
  /// **'{names} {count, plural, =1{hasn\'t} other{haven\'t}} answered yet.'**
  String bulkWakeLate(String names, int count);

  /// No description provided for @wakeTimedOutArpComputer.
  ///
  /// In en, this message translates to:
  /// **'The wake went out, but nothing answered in time. If the computer is on another network, the router may have forgotten its address while it slept. Waking it through a router on its network makes it reliable.'**
  String get wakeTimedOutArpComputer;

  /// No description provided for @wakeTimedOutFirmwareComputer.
  ///
  /// In en, this message translates to:
  /// **'The wake went out, but nothing answered in time. Check that Wake-on-LAN is enabled in the computer\'s firmware and network settings. Check From the Network tells asleep or off from on with its agent not connected.'**
  String get wakeTimedOutFirmwareComputer;

  /// No description provided for @powerRestartSafe.
  ///
  /// In en, this message translates to:
  /// **'Restart in Safe Mode'**
  String get powerRestartSafe;

  /// No description provided for @powerRestartSafeBody.
  ///
  /// In en, this message translates to:
  /// **'With networking, once.'**
  String get powerRestartSafeBody;

  /// No description provided for @powerRestartStayBody.
  ///
  /// In en, this message translates to:
  /// **'You stay connected.'**
  String get powerRestartStayBody;

  /// No description provided for @powerRestartNormally.
  ///
  /// In en, this message translates to:
  /// **'Restart Normally'**
  String get powerRestartNormally;

  /// No description provided for @powerRestartNormallyBody.
  ///
  /// In en, this message translates to:
  /// **'Leaves Safe Mode.'**
  String get powerRestartNormallyBody;

  /// No description provided for @powerRestartSafeTitle.
  ///
  /// In en, this message translates to:
  /// **'Restart {host} in Safe Mode?'**
  String powerRestartSafeTitle(String host);

  /// No description provided for @powerRestartSafeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Windows starts with only what it needs, and the next restart is normal again. Sign in with your password: a PIN doesn\'t work in Safe Mode. Wi-Fi may not either, so a wired connection is safest.'**
  String get powerRestartSafeConfirm;

  /// No description provided for @powerRestartingSafe.
  ///
  /// In en, this message translates to:
  /// **'{host} is restarting in Safe Mode.'**
  String powerRestartingSafe(String host);

  /// No description provided for @powerRestartSafeAsked.
  ///
  /// In en, this message translates to:
  /// **'Restart in Safe Mode was asked; {host} went offline before answering.'**
  String powerRestartSafeAsked(String host);

  /// No description provided for @evPowerRestartSafe.
  ///
  /// In en, this message translates to:
  /// **'{who} restarted {pc} in Safe Mode'**
  String evPowerRestartSafe(String who, String pc);

  /// No description provided for @evPowerRestartSafeAsked.
  ///
  /// In en, this message translates to:
  /// **'{who} asked {pc} to restart in Safe Mode; it went offline before answering'**
  String evPowerRestartSafeAsked(String who, String pc);

  /// No description provided for @restartTitle.
  ///
  /// In en, this message translates to:
  /// **'Restarting {host}'**
  String restartTitle(String host);

  /// No description provided for @restartSafeTitle.
  ///
  /// In en, this message translates to:
  /// **'Restarting {host} in Safe Mode'**
  String restartSafeTitle(String host);

  /// No description provided for @restartBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ll be back in as soon as it\'s up.'**
  String get restartBody;

  /// No description provided for @restartStepDown.
  ///
  /// In en, this message translates to:
  /// **'Shutting down'**
  String get restartStepDown;

  /// No description provided for @restartStepUp.
  ///
  /// In en, this message translates to:
  /// **'Starting up'**
  String get restartStepUp;

  /// No description provided for @restartStepConnect.
  ///
  /// In en, this message translates to:
  /// **'Connecting again'**
  String get restartStepConnect;

  /// No description provided for @restartStopWaiting.
  ///
  /// In en, this message translates to:
  /// **'Stop Waiting'**
  String get restartStopWaiting;

  /// No description provided for @restartStopped.
  ///
  /// In en, this message translates to:
  /// **'You stopped waiting for {host} to restart.'**
  String restartStopped(String host);

  /// No description provided for @restartLate.
  ///
  /// In en, this message translates to:
  /// **'{host} hasn\'t come back after 5 minutes. It may still be starting, or be stopped before its system has loaded.'**
  String restartLate(String host);

  /// No description provided for @restartBack.
  ///
  /// In en, this message translates to:
  /// **'{host} is back.'**
  String restartBack(String host);

  /// No description provided for @restartCard.
  ///
  /// In en, this message translates to:
  /// **'Restarting'**
  String get restartCard;

  /// No description provided for @powerSessionsWait.
  ///
  /// In en, this message translates to:
  /// **'Sleep and Shut Down close open sessions to it first. After a restart, they come back by themselves.'**
  String get powerSessionsWait;

  /// No description provided for @safeModeChip.
  ///
  /// In en, this message translates to:
  /// **'Safe Mode'**
  String get safeModeChip;

  /// No description provided for @safeModeTip.
  ///
  /// In en, this message translates to:
  /// **'{host} started in Safe Mode. Restart Normally from Power to leave it.'**
  String safeModeTip(String host);

  /// No description provided for @sessionJoin.
  ///
  /// In en, this message translates to:
  /// **'Join'**
  String get sessionJoin;

  /// No description provided for @sessionTakeOver.
  ///
  /// In en, this message translates to:
  /// **'Take Over'**
  String get sessionTakeOver;

  /// No description provided for @sessionInUseJoin.
  ///
  /// In en, this message translates to:
  /// **'{who} is connected to {host}. Join to watch with them; you can ask for control once you\'re in.'**
  String sessionInUseJoin(String who, String host);

  /// No description provided for @sessionInUseTakeOverNote.
  ///
  /// In en, this message translates to:
  /// **'Take Over gives you control at once. Nobody is disconnected.'**
  String get sessionInUseTakeOverNote;

  /// No description provided for @sessionInUseFull.
  ///
  /// In en, this message translates to:
  /// **'{host} has as many people on it as it can take. You\'re connected once someone leaves.'**
  String sessionInUseFull(String host);

  /// No description provided for @sessionRemoved.
  ///
  /// In en, this message translates to:
  /// **'You were removed from {host}.'**
  String sessionRemoved(String host);

  /// No description provided for @togetherPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get togetherPeople;

  /// No description provided for @togetherOn.
  ///
  /// In en, this message translates to:
  /// **'On {host}'**
  String togetherOn(String host);

  /// No description provided for @togetherCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 person} other{{count} people}}'**
  String togetherCount(int count);

  /// No description provided for @togetherInControl.
  ///
  /// In en, this message translates to:
  /// **'In control'**
  String get togetherInControl;

  /// No description provided for @togetherWatching.
  ///
  /// In en, this message translates to:
  /// **'Watching'**
  String get togetherWatching;

  /// No description provided for @togetherYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get togetherYou;

  /// No description provided for @togetherGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get togetherGuest;

  /// No description provided for @togetherActive.
  ///
  /// In en, this message translates to:
  /// **'Using the mouse or keyboard now'**
  String get togetherActive;

  /// No description provided for @togetherAskForControl.
  ///
  /// In en, this message translates to:
  /// **'Ask for Control'**
  String get togetherAskForControl;

  /// No description provided for @togetherAsked.
  ///
  /// In en, this message translates to:
  /// **'Asked'**
  String get togetherAsked;

  /// No description provided for @togetherTakeControl.
  ///
  /// In en, this message translates to:
  /// **'Take Control'**
  String get togetherTakeControl;

  /// No description provided for @togetherStopControlling.
  ///
  /// In en, this message translates to:
  /// **'Stop Controlling'**
  String get togetherStopControlling;

  /// No description provided for @togetherGiveControl.
  ///
  /// In en, this message translates to:
  /// **'Give Control'**
  String get togetherGiveControl;

  /// No description provided for @togetherRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get togetherRemove;

  /// No description provided for @togetherRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String togetherRemoveTitle(String name);

  /// No description provided for @togetherRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'{name} is disconnected from {host}. They can connect again.'**
  String togetherRemoveBody(String name, String host);

  /// No description provided for @togetherInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get togetherInvite;

  /// No description provided for @togetherInviteCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied. Whoever opens it joins watching.'**
  String get togetherInviteCopied;

  /// No description provided for @togetherInviteNone.
  ///
  /// In en, this message translates to:
  /// **'You can\'t share {host}, so you can\'t invite anyone to it.'**
  String togetherInviteNone(String host);

  /// No description provided for @togetherAsks.
  ///
  /// In en, this message translates to:
  /// **'{name} asks for control. You\'ll keep watching.'**
  String togetherAsks(String name);

  /// No description provided for @togetherNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not Now'**
  String get togetherNotNow;

  /// No description provided for @togetherWatchingWhy.
  ///
  /// In en, this message translates to:
  /// **'You\'re watching. {name} is in control.'**
  String togetherWatchingWhy(String name);

  /// No description provided for @togetherWatchingNobody.
  ///
  /// In en, this message translates to:
  /// **'You\'re watching. Nobody is in control.'**
  String get togetherWatchingNobody;

  /// No description provided for @togetherJoined.
  ///
  /// In en, this message translates to:
  /// **'{who} joined'**
  String togetherJoined(String who);

  /// No description provided for @togetherLeft.
  ///
  /// In en, this message translates to:
  /// **'{who} left'**
  String togetherLeft(String who);

  /// No description provided for @togetherLeftNobody.
  ///
  /// In en, this message translates to:
  /// **'{who} left. Nobody is in control now.'**
  String togetherLeftNobody(String who);

  /// No description provided for @togetherGivenYou.
  ///
  /// In en, this message translates to:
  /// **'{by} gave you control'**
  String togetherGivenYou(String by);

  /// No description provided for @togetherGivenAway.
  ///
  /// In en, this message translates to:
  /// **'{who} has control now. You\'re watching.'**
  String togetherGivenAway(String who);

  /// No description provided for @togetherGiven.
  ///
  /// In en, this message translates to:
  /// **'{by} gave control to {who}'**
  String togetherGiven(String by, String who);

  /// No description provided for @togetherTakenYou.
  ///
  /// In en, this message translates to:
  /// **'You have control'**
  String get togetherTakenYou;

  /// No description provided for @togetherTakenFromYou.
  ///
  /// In en, this message translates to:
  /// **'{who} took control. You\'re watching.'**
  String togetherTakenFromYou(String who);

  /// No description provided for @togetherTaken.
  ///
  /// In en, this message translates to:
  /// **'{who} took control'**
  String togetherTaken(String who);

  /// No description provided for @togetherReleasedYou.
  ///
  /// In en, this message translates to:
  /// **'You stopped controlling. You\'re watching.'**
  String get togetherReleasedYou;

  /// No description provided for @togetherReleased.
  ///
  /// In en, this message translates to:
  /// **'{who} stopped controlling. Nobody is in control now.'**
  String togetherReleased(String who);

  /// No description provided for @togetherDeclined.
  ///
  /// In en, this message translates to:
  /// **'{by} said not now'**
  String togetherDeclined(String by);

  /// No description provided for @togetherUnanswered.
  ///
  /// In en, this message translates to:
  /// **'Nobody answered your ask for control'**
  String get togetherUnanswered;

  /// No description provided for @togetherRemoved.
  ///
  /// In en, this message translates to:
  /// **'{by} removed {who}'**
  String togetherRemoved(String by, String who);

  /// No description provided for @togetherLocalMouse.
  ///
  /// In en, this message translates to:
  /// **'{who} at the computer moved the mouse'**
  String togetherLocalMouse(String who);

  /// No description provided for @togetherLocalKeyboard.
  ///
  /// In en, this message translates to:
  /// **'{who} at the computer is typing'**
  String togetherLocalKeyboard(String who);

  /// No description provided for @togetherNamesTwo.
  ///
  /// In en, this message translates to:
  /// **'{a} and {b}'**
  String togetherNamesTwo(String a, String b);

  /// No description provided for @togetherNamesMany.
  ///
  /// In en, this message translates to:
  /// **'{a}, {b} and {n} more'**
  String togetherNamesMany(String a, String b, int n);

  /// No description provided for @togetherHandOver.
  ///
  /// In en, this message translates to:
  /// **'Hand Over'**
  String get togetherHandOver;

  /// No description provided for @togetherHandOverTitle.
  ///
  /// In en, this message translates to:
  /// **'Hand Over to {name}?'**
  String togetherHandOverTitle(String name);

  /// No description provided for @togetherHandOverBody.
  ///
  /// In en, this message translates to:
  /// **'{name} gets control and keeps helping. You leave {host}, and the person you\'re helping stays connected.'**
  String togetherHandOverBody(String name, String host);

  /// No description provided for @togetherHandedYou.
  ///
  /// In en, this message translates to:
  /// **'{by} handed over to you. You have control.'**
  String togetherHandedYou(String by);

  /// No description provided for @togetherHanded.
  ///
  /// In en, this message translates to:
  /// **'{by} handed over to {who}'**
  String togetherHanded(String by, String who);

  /// No description provided for @togetherInviteHelper.
  ///
  /// In en, this message translates to:
  /// **'Invite a Helper'**
  String get togetherInviteHelper;

  /// No description provided for @togetherInviteHelperCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied. It works once, for 15 minutes, and the person you\'re helping is asked to allow it.'**
  String get togetherInviteHelperCopied;

  /// No description provided for @togetherInviteHelperNone.
  ///
  /// In en, this message translates to:
  /// **'Only a helper in this session can invite another.'**
  String get togetherInviteHelperNone;

  /// No description provided for @togetherInviteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t make a link.'**
  String get togetherInviteFailed;

  /// No description provided for @helperInviteBadTitle.
  ///
  /// In en, this message translates to:
  /// **'This Invite Doesn\'t Work'**
  String get helperInviteBadTitle;

  /// No description provided for @helperInviteGone.
  ///
  /// In en, this message translates to:
  /// **'That invite has been used or has run out. Ask for a new one.'**
  String get helperInviteGone;

  /// No description provided for @helperInviteHave.
  ///
  /// In en, this message translates to:
  /// **'I Have a Helper Invite'**
  String get helperInviteHave;

  /// No description provided for @helperInviteHaveBody.
  ///
  /// In en, this message translates to:
  /// **'Asked to join someone else\'s help session?'**
  String get helperInviteHaveBody;

  /// No description provided for @helperInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Open a Helper Invite'**
  String get helperInviteTitle;

  /// No description provided for @helperInviteBody.
  ///
  /// In en, this message translates to:
  /// **'Paste the link the helper sent you. It works once, for 15 minutes, and the person being helped is asked to allow you.'**
  String get helperInviteBody;

  /// No description provided for @helperInviteOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get helperInviteOpen;

  /// No description provided for @helperInviteChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the invite…'**
  String get helperInviteChecking;

  /// No description provided for @helperInviteLinkBad.
  ///
  /// In en, this message translates to:
  /// **'That isn\'t a helper invite link. Paste the whole link.'**
  String get helperInviteLinkBad;

  /// No description provided for @helperInviteOtherServer.
  ///
  /// In en, this message translates to:
  /// **'This invite is for {address}, and you\'re signed in to {server}. Sign out, then sign in to {address} to use it.'**
  String helperInviteOtherServer(String address, String server);

  /// No description provided for @helperInviteSignInFirst.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {server} to open the helper invite.'**
  String helperInviteSignInFirst(String server);

  /// No description provided for @sessionHandedOver.
  ///
  /// In en, this message translates to:
  /// **'You handed {host} over. Your session ended.'**
  String sessionHandedOver(String host);

  /// No description provided for @sessionInUseOne.
  ///
  /// In en, this message translates to:
  /// **'{who} is helping on {host}. A phone or browser being helped has one helper at a time, so connecting here ends their session.'**
  String sessionInUseOne(String who, String host);

  /// No description provided for @evHelperInvited.
  ///
  /// In en, this message translates to:
  /// **'{who} invited a helper to {pc}'**
  String evHelperInvited(String who, String pc);

  /// No description provided for @evHelperInviteUsed.
  ///
  /// In en, this message translates to:
  /// **'{viewer} joined {pc} from a helper invite'**
  String evHelperInviteUsed(String viewer, String pc);

  /// No description provided for @evHandedOver.
  ///
  /// In en, this message translates to:
  /// **'{by} handed {pc} over to {viewer}'**
  String evHandedOver(String by, String pc, String viewer);

  /// No description provided for @runCommand.
  ///
  /// In en, this message translates to:
  /// **'Run Command'**
  String get runCommand;

  /// No description provided for @runCommandBody.
  ///
  /// In en, this message translates to:
  /// **'Runs a command on {host} and shows what it prints.'**
  String runCommandBody(String host);

  /// No description provided for @runCommandUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} to run commands.'**
  String runCommandUpdate(String host);

  /// No description provided for @runCommandOffThere.
  ///
  /// In en, this message translates to:
  /// **'Allow Run Command is off at {host}. It\'s turned on in its agent\'s settings.'**
  String runCommandOffThere(String host);

  /// No description provided for @runCommandTitleOne.
  ///
  /// In en, this message translates to:
  /// **'Run Command on {host}'**
  String runCommandTitleOne(String host);

  /// No description provided for @runCommandTitleMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Run Command on 1 Computer} other{Run Command on {count} Computers}}'**
  String runCommandTitleMany(int count);

  /// No description provided for @runCommandField.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get runCommandField;

  /// No description provided for @runCommandFieldHint.
  ///
  /// In en, this message translates to:
  /// **'One line or several. Nothing can be typed into it while it runs.'**
  String get runCommandFieldHint;

  /// No description provided for @runCommandAs.
  ///
  /// In en, this message translates to:
  /// **'Run As'**
  String get runCommandAs;

  /// No description provided for @runCommandAsAgent.
  ///
  /// In en, this message translates to:
  /// **'The Agent\'s Account'**
  String get runCommandAsAgent;

  /// No description provided for @runCommandAsAgentHint.
  ///
  /// In en, this message translates to:
  /// **'SYSTEM on Windows, root on Linux when the agent is the service; otherwise the account the agent runs as.'**
  String get runCommandAsAgentHint;

  /// No description provided for @runCommandAsUser.
  ///
  /// In en, this message translates to:
  /// **'The Signed-In User'**
  String get runCommandAsUser;

  /// No description provided for @runCommandAsUserHint.
  ///
  /// In en, this message translates to:
  /// **'Whoever is signed in at the computer. Where nobody is, it isn\'t run.'**
  String get runCommandAsUserHint;

  /// No description provided for @runCommandShellHint.
  ///
  /// In en, this message translates to:
  /// **'Windows runs it in PowerShell; Linux and macOS in sh.'**
  String get runCommandShellHint;

  /// No description provided for @runCommandTimeout.
  ///
  /// In en, this message translates to:
  /// **'Time Limit'**
  String get runCommandTimeout;

  /// No description provided for @runCommandSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count} s'**
  String runCommandSeconds(int count);

  /// No description provided for @runCommandMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String runCommandMinutes(int count);

  /// No description provided for @runCommandRun.
  ///
  /// In en, this message translates to:
  /// **'Run'**
  String get runCommandRun;

  /// No description provided for @runCommandConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Run This on 1 Computer?} other{Run This on {count} Computers?}}'**
  String runCommandConfirmTitle(int count);

  /// No description provided for @runCommandConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'It starts on each of them at once. Computers that are offline are skipped, never run on later.'**
  String get runCommandConfirmBody;

  /// No description provided for @runCommandResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Command Results'**
  String get runCommandResultsTitle;

  /// No description provided for @runCommandByWhen.
  ///
  /// In en, this message translates to:
  /// **'{who}, {when}'**
  String runCommandByWhen(String who, String when);

  /// No description provided for @runCommandAsAccount.
  ///
  /// In en, this message translates to:
  /// **'As {account}'**
  String runCommandAsAccount(String account);

  /// No description provided for @runStateRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get runStateRunning;

  /// No description provided for @runStateDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get runStateDone;

  /// No description provided for @runStateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed (Exit {code})'**
  String runStateFailed(int code);

  /// No description provided for @runStateFailedPlain.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get runStateFailedPlain;

  /// No description provided for @runStateTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Timed Out'**
  String get runStateTimedOut;

  /// No description provided for @runStateStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get runStateStopped;

  /// No description provided for @runStateOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get runStateOffline;

  /// No description provided for @runStateNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Not Allowed'**
  String get runStateNotAllowed;

  /// No description provided for @runStateNoUser.
  ///
  /// In en, this message translates to:
  /// **'Nobody Signed In'**
  String get runStateNoUser;

  /// No description provided for @runStateUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the Agent'**
  String get runStateUpdate;

  /// No description provided for @runStateLost.
  ///
  /// In en, this message translates to:
  /// **'Connection Lost'**
  String get runStateLost;

  /// No description provided for @runStateError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t Start'**
  String get runStateError;

  /// No description provided for @runWhyOffline.
  ///
  /// In en, this message translates to:
  /// **'It was offline, so it wasn\'t run. Commands are never queued for later.'**
  String get runWhyOffline;

  /// No description provided for @runWhyNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Allow Run Command is off in its agent\'s settings.'**
  String get runWhyNotAllowed;

  /// No description provided for @runWhyNoUser.
  ///
  /// In en, this message translates to:
  /// **'Nobody was signed in there, so it wasn\'t run.'**
  String get runWhyNoUser;

  /// No description provided for @runWhyUpdate.
  ///
  /// In en, this message translates to:
  /// **'Its agent is too old to run commands. Update it, then run this again.'**
  String get runWhyUpdate;

  /// No description provided for @runWhyLost.
  ///
  /// In en, this message translates to:
  /// **'It stopped answering while the command ran.'**
  String get runWhyLost;

  /// No description provided for @runWhyTimedOut.
  ///
  /// In en, this message translates to:
  /// **'It was stopped at the time limit, with everything it started.'**
  String get runWhyTimedOut;

  /// No description provided for @runWhyStopped.
  ///
  /// In en, this message translates to:
  /// **'It was stopped, with everything it started.'**
  String get runWhyStopped;

  /// No description provided for @runSummaryRunning.
  ///
  /// In en, this message translates to:
  /// **'{count} running'**
  String runSummaryRunning(int count);

  /// No description provided for @runSummaryDone.
  ///
  /// In en, this message translates to:
  /// **'{count} done'**
  String runSummaryDone(int count);

  /// No description provided for @runSummaryFailed.
  ///
  /// In en, this message translates to:
  /// **'{count} failed'**
  String runSummaryFailed(int count);

  /// No description provided for @runSummaryTimedOut.
  ///
  /// In en, this message translates to:
  /// **'{count} timed out'**
  String runSummaryTimedOut(int count);

  /// No description provided for @runSummaryStopped.
  ///
  /// In en, this message translates to:
  /// **'{count} stopped'**
  String runSummaryStopped(int count);

  /// No description provided for @runSummaryLost.
  ///
  /// In en, this message translates to:
  /// **'{count} lost'**
  String runSummaryLost(int count);

  /// No description provided for @runSummaryError.
  ///
  /// In en, this message translates to:
  /// **'{count} couldn\'t start'**
  String runSummaryError(int count);

  /// No description provided for @runSummaryOffline.
  ///
  /// In en, this message translates to:
  /// **'{count} offline'**
  String runSummaryOffline(int count);

  /// No description provided for @runSummaryNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'{count} not allowed'**
  String runSummaryNotAllowed(int count);

  /// No description provided for @runSummaryNoUser.
  ///
  /// In en, this message translates to:
  /// **'{count} with nobody signed in'**
  String runSummaryNoUser(int count);

  /// No description provided for @runSummaryUpdate.
  ///
  /// In en, this message translates to:
  /// **'{count} to update'**
  String runSummaryUpdate(int count);

  /// No description provided for @runOutputCut.
  ///
  /// In en, this message translates to:
  /// **'Output cut at 256 KB.'**
  String get runOutputCut;

  /// No description provided for @runOutputNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing printed.'**
  String get runOutputNone;

  /// No description provided for @runOutputWaiting.
  ///
  /// In en, this message translates to:
  /// **'Nothing printed yet.'**
  String get runOutputWaiting;

  /// No description provided for @runStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get runStop;

  /// No description provided for @runAgain.
  ///
  /// In en, this message translates to:
  /// **'Run Again'**
  String get runAgain;

  /// No description provided for @runRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent Commands'**
  String get runRecent;

  /// No description provided for @adminRunCommand.
  ///
  /// In en, this message translates to:
  /// **'Run Command'**
  String get adminRunCommand;

  /// No description provided for @adminRunCommandBody.
  ///
  /// In en, this message translates to:
  /// **'Owners and admins can run a command on their computers from the Computers page or a computer\'s own page. Off: nobody can, and each run in Activity stays.'**
  String get adminRunCommandBody;

  /// No description provided for @evCommandRun.
  ///
  /// In en, this message translates to:
  /// **'{who} ran a command on {pc}: {command}'**
  String evCommandRun(String who, String pc, String command);

  /// No description provided for @evCommandOutcomeDone.
  ///
  /// In en, this message translates to:
  /// **' (done)'**
  String get evCommandOutcomeDone;

  /// No description provided for @evCommandOutcomeFailed.
  ///
  /// In en, this message translates to:
  /// **' (failed, exit {code})'**
  String evCommandOutcomeFailed(int code);

  /// No description provided for @evCommandOutcomeFailedPlain.
  ///
  /// In en, this message translates to:
  /// **' (failed)'**
  String get evCommandOutcomeFailedPlain;

  /// No description provided for @evCommandOutcomeTimedOut.
  ///
  /// In en, this message translates to:
  /// **' (timed out)'**
  String get evCommandOutcomeTimedOut;

  /// No description provided for @evCommandOutcomeStopped.
  ///
  /// In en, this message translates to:
  /// **' (stopped)'**
  String get evCommandOutcomeStopped;

  /// No description provided for @evCommandOutcomeOffline.
  ///
  /// In en, this message translates to:
  /// **' (offline, not run)'**
  String get evCommandOutcomeOffline;

  /// No description provided for @evCommandOutcomeNotAllowed.
  ///
  /// In en, this message translates to:
  /// **' (not allowed there, not run)'**
  String get evCommandOutcomeNotAllowed;

  /// No description provided for @evCommandOutcomeNoUser.
  ///
  /// In en, this message translates to:
  /// **' (nobody signed in, not run)'**
  String get evCommandOutcomeNoUser;

  /// No description provided for @evCommandOutcomeUpdate.
  ///
  /// In en, this message translates to:
  /// **' (agent too old, not run)'**
  String get evCommandOutcomeUpdate;

  /// No description provided for @evCommandOutcomeError.
  ///
  /// In en, this message translates to:
  /// **' (couldn\'t start)'**
  String get evCommandOutcomeError;

  /// No description provided for @evCommandOutcomeLost.
  ///
  /// In en, this message translates to:
  /// **' (connection lost)'**
  String get evCommandOutcomeLost;

  /// No description provided for @evRunCommandOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on Run Command'**
  String evRunCommandOn(String who);

  /// No description provided for @evRunCommandOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off Run Command'**
  String evRunCommandOff(String who);

  /// No description provided for @helpReportNotice.
  ///
  /// In en, this message translates to:
  /// **'A report of this session, with the chat, goes to the helper\'s server.'**
  String get helpReportNotice;

  /// No description provided for @helpReportNoticeShort.
  ///
  /// In en, this message translates to:
  /// **'A report of this session goes to the helper\'s server.'**
  String get helpReportNoticeShort;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Session Reports'**
  String get reportsTitle;

  /// No description provided for @reportsIntro.
  ///
  /// In en, this message translates to:
  /// **'A report of every help session: who helped, what was asked and answered, the chat and the files. Kept {days} days, for the helpers in it and admins.'**
  String reportsIntro(int days);

  /// No description provided for @reportsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No Session Reports Yet'**
  String get reportsEmptyTitle;

  /// No description provided for @reportsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Each help session leaves a report here when it ends.'**
  String get reportsEmptyBody;

  /// No description provided for @reportTitle.
  ///
  /// In en, this message translates to:
  /// **'Session Report'**
  String get reportTitle;

  /// No description provided for @reportView.
  ///
  /// In en, this message translates to:
  /// **'View Report'**
  String get reportView;

  /// No description provided for @reportsHelpBody.
  ///
  /// In en, this message translates to:
  /// **'Earlier help sessions?'**
  String get reportsHelpBody;

  /// No description provided for @reportSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get reportSummary;

  /// No description provided for @reportComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get reportComputer;

  /// No description provided for @reportSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get reportSystem;

  /// No description provided for @reportPerson.
  ///
  /// In en, this message translates to:
  /// **'Person Helped'**
  String get reportPerson;

  /// No description provided for @reportHelper.
  ///
  /// In en, this message translates to:
  /// **'Helper'**
  String get reportHelper;

  /// No description provided for @reportStarted.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get reportStarted;

  /// No description provided for @reportEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended'**
  String get reportEnded;

  /// No description provided for @reportDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get reportDuration;

  /// No description provided for @reportHow.
  ///
  /// In en, this message translates to:
  /// **'How It Ended'**
  String get reportHow;

  /// No description provided for @reportHowPerson.
  ///
  /// In en, this message translates to:
  /// **'The person being helped ended it'**
  String get reportHowPerson;

  /// No description provided for @reportHowHelper.
  ///
  /// In en, this message translates to:
  /// **'{name} ended it'**
  String reportHowHelper(String name);

  /// No description provided for @reportHowLost.
  ///
  /// In en, this message translates to:
  /// **'The connection was lost'**
  String get reportHowLost;

  /// No description provided for @reportHowLive.
  ///
  /// In en, this message translates to:
  /// **'Still going'**
  String get reportHowLive;

  /// No description provided for @reportMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No messages} =1{1 message} other{{count} messages}}'**
  String reportMessages(int count);

  /// No description provided for @reportFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{no files} =1{1 file} other{{count} files}}'**
  String reportFiles(int count);

  /// No description provided for @reportClipboard.
  ///
  /// In en, this message translates to:
  /// **'Clipboard used {to, plural, =1{1 time} other{{to} times}} to this computer, {from} from it'**
  String reportClipboard(int to, int from);

  /// No description provided for @reportPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get reportPeople;

  /// No description provided for @reportPeopleNone.
  ///
  /// In en, this message translates to:
  /// **'Nobody connected.'**
  String get reportPeopleNone;

  /// No description provided for @reportInvited.
  ///
  /// In en, this message translates to:
  /// **'Invited'**
  String get reportInvited;

  /// No description provided for @reportStayed.
  ///
  /// In en, this message translates to:
  /// **'{from} to the end'**
  String reportStayed(String from);

  /// No description provided for @reportStretch.
  ///
  /// In en, this message translates to:
  /// **'{from} to {to}'**
  String reportStretch(String from, String to);

  /// No description provided for @reportTimeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get reportTimeline;

  /// No description provided for @reportPicture.
  ///
  /// In en, this message translates to:
  /// **'(picture)'**
  String get reportPicture;

  /// No description provided for @reportChatHere.
  ///
  /// In en, this message translates to:
  /// **'{name}, at the computer'**
  String reportChatHere(String name);

  /// No description provided for @reportFileIn.
  ///
  /// In en, this message translates to:
  /// **'{name} sent to this computer ({size})'**
  String reportFileIn(String name, String size);

  /// No description provided for @reportFileOut.
  ///
  /// In en, this message translates to:
  /// **'{name} fetched from this computer ({size})'**
  String reportFileOut(String name, String size);

  /// No description provided for @reportFileStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped at the computer after {done}'**
  String reportFileStopped(String done);

  /// No description provided for @reportFileCanceled.
  ///
  /// In en, this message translates to:
  /// **'Canceled after {done}'**
  String reportFileCanceled(String done);

  /// No description provided for @reportFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t finish: {done} came'**
  String reportFileFailed(String done);

  /// No description provided for @reportAllowed.
  ///
  /// In en, this message translates to:
  /// **'{who} was allowed in'**
  String reportAllowed(String who);

  /// No description provided for @reportAllowedWatch.
  ///
  /// In en, this message translates to:
  /// **'{who} was allowed to watch only'**
  String reportAllowedWatch(String who);

  /// No description provided for @reportAllowedTen.
  ///
  /// In en, this message translates to:
  /// **'{who} was allowed in, and again for ten minutes'**
  String reportAllowedTen(String who);

  /// No description provided for @reportDenied.
  ///
  /// In en, this message translates to:
  /// **'{who} wasn\'t allowed in'**
  String reportDenied(String who);

  /// No description provided for @reportAskedAt.
  ///
  /// In en, this message translates to:
  /// **'Asked at {time}'**
  String reportAskedAt(String time);

  /// No description provided for @reportDrew.
  ///
  /// In en, this message translates to:
  /// **'{who} drew on the screen'**
  String reportDrew(String who);

  /// No description provided for @reportCut.
  ///
  /// In en, this message translates to:
  /// **'The chat ran past 1 MB, so the end of it isn\'t in this report.'**
  String get reportCut;

  /// No description provided for @reportSourceOlder.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s agent is older, so its chat and log aren\'t in this report.'**
  String get reportSourceOlder;

  /// No description provided for @reportSourcePhone.
  ///
  /// In en, this message translates to:
  /// **'A phone being helped keeps its chat and files to itself, so this report has what the server saw.'**
  String get reportSourcePhone;

  /// No description provided for @reportSourceBrowser.
  ///
  /// In en, this message translates to:
  /// **'A browser being helped keeps its chat and files to itself, so this report has what the server saw.'**
  String get reportSourceBrowser;

  /// No description provided for @reportSourceMissing.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s part never came (its agent closed without sending it, or crashed), so its chat and log aren\'t in this report.'**
  String get reportSourceMissing;

  /// No description provided for @reportSourceWaiting.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s part of this report is on its way.'**
  String get reportSourceWaiting;

  /// No description provided for @reportSourceLive.
  ///
  /// In en, this message translates to:
  /// **'This help session is still going: the report fills in as it ends.'**
  String get reportSourceLive;

  /// No description provided for @reportTechnicalLog.
  ///
  /// In en, this message translates to:
  /// **'Technical Log'**
  String get reportTechnicalLog;

  /// No description provided for @reportLogNone.
  ///
  /// In en, this message translates to:
  /// **'The computer sent no log.'**
  String get reportLogNone;

  /// No description provided for @reportLogCopied.
  ///
  /// In en, this message translates to:
  /// **'Log copied'**
  String get reportLogCopied;

  /// No description provided for @reportLogCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get reportLogCopy;

  /// No description provided for @reportLogDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get reportLogDownload;

  /// No description provided for @reportLogCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t copy the log. Use Download instead.'**
  String get reportLogCopyFailed;

  /// No description provided for @reportExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get reportExport;

  /// No description provided for @reportExportText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get reportExportText;

  /// No description provided for @reportExportCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV'**
  String get reportExportCsv;

  /// No description provided for @reportExportJson.
  ///
  /// In en, this message translates to:
  /// **'JSON'**
  String get reportExportJson;

  /// No description provided for @reportPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get reportPrint;

  /// No description provided for @reportKeptUntil.
  ///
  /// In en, this message translates to:
  /// **'Kept until {date}'**
  String reportKeptUntil(String date);

  /// No description provided for @reportHelpers.
  ///
  /// In en, this message translates to:
  /// **'Helped by {names}'**
  String reportHelpers(String names);

  /// No description provided for @reportColTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get reportColTime;

  /// No description provided for @reportColWho.
  ///
  /// In en, this message translates to:
  /// **'Who'**
  String get reportColWho;

  /// No description provided for @reportColWhat.
  ///
  /// In en, this message translates to:
  /// **'What Happened'**
  String get reportColWhat;

  /// No description provided for @reportColDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get reportColDetails;

  /// No description provided for @adminRecordSessions.
  ///
  /// In en, this message translates to:
  /// **'Record Sessions'**
  String get adminRecordSessions;

  /// No description provided for @adminRecordSessionsBody.
  ///
  /// In en, this message translates to:
  /// **'Every session on a joined computer is recorded by that computer and kept on this server, for admins and the computer\'s owner. The person at the computer and everyone connected are told. Help sessions aren\'t recorded.'**
  String get adminRecordSessionsBody;

  /// No description provided for @adminRecordingsKeepFor.
  ///
  /// In en, this message translates to:
  /// **'Keep For'**
  String get adminRecordingsKeepFor;

  /// No description provided for @adminRecordingsDays.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get adminRecordingsDays;

  /// No description provided for @adminRecordingsMostSpace.
  ///
  /// In en, this message translates to:
  /// **'Most Space'**
  String get adminRecordingsMostSpace;

  /// No description provided for @adminRecordingsGb.
  ///
  /// In en, this message translates to:
  /// **'GB'**
  String get adminRecordingsGb;

  /// No description provided for @adminRecordingsLimitsBody.
  ///
  /// In en, this message translates to:
  /// **'Recordings go once they\'re older than this, and the oldest go first once they take more space than this.'**
  String get adminRecordingsLimitsBody;

  /// No description provided for @adminRecordingsUsed.
  ///
  /// In en, this message translates to:
  /// **'Recordings take {used} of {most}, in {folder}.'**
  String adminRecordingsUsed(String used, String most, String folder);

  /// No description provided for @recordingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Recordings'**
  String get recordingsTitle;

  /// No description provided for @recordingsIntro.
  ///
  /// In en, this message translates to:
  /// **'Sessions recorded by their computers, kept {days, plural, =1{1 day} other{{days} days}} and within {space}.'**
  String recordingsIntro(int days, String space);

  /// No description provided for @recordingsOff.
  ///
  /// In en, this message translates to:
  /// **'Record Sessions is off, so new sessions aren\'t recorded. An admin turns it on in Server > Features.'**
  String get recordingsOff;

  /// No description provided for @recordingsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No Recordings Yet'**
  String get recordingsEmptyTitle;

  /// No description provided for @recordingsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'With Record Sessions on, each session on a joined computer shows here once it ends.'**
  String get recordingsEmptyBody;

  /// No description provided for @recordingsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No recordings match these filters.'**
  String get recordingsNoMatch;

  /// No description provided for @recordingsComputer.
  ///
  /// In en, this message translates to:
  /// **'Computer'**
  String get recordingsComputer;

  /// No description provided for @recordingsAllComputers.
  ///
  /// In en, this message translates to:
  /// **'All Computers'**
  String get recordingsAllComputers;

  /// No description provided for @recordingsPerson.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get recordingsPerson;

  /// No description provided for @recordingsEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get recordingsEveryone;

  /// No description provided for @recordingTitle.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get recordingTitle;

  /// No description provided for @recordingPart.
  ///
  /// In en, this message translates to:
  /// **'Part {n}'**
  String recordingPart(String n);

  /// No description provided for @recordingArriving.
  ///
  /// In en, this message translates to:
  /// **'Arriving from the computer, {percent}%'**
  String recordingArriving(String percent);

  /// No description provided for @recordingCutRestarted.
  ///
  /// In en, this message translates to:
  /// **'Cut short: the computer restarted or its agent stopped.'**
  String get recordingCutRestarted;

  /// No description provided for @recordingCutDiskFull.
  ///
  /// In en, this message translates to:
  /// **'Cut short: the computer\'s disk was full.'**
  String get recordingCutDiskFull;

  /// No description provided for @recordingCutFailed.
  ///
  /// In en, this message translates to:
  /// **'Cut short: the computer couldn\'t write it.'**
  String get recordingCutFailed;

  /// No description provided for @recordingCutDropped.
  ///
  /// In en, this message translates to:
  /// **'Removed unsent: more was waiting on the computer than it may keep.'**
  String get recordingCutDropped;

  /// No description provided for @recordingNotKept.
  ///
  /// In en, this message translates to:
  /// **'Nothing of this session could be kept.'**
  String get recordingNotKept;

  /// No description provided for @recordingWhyRestarted.
  ///
  /// In en, this message translates to:
  /// **'the computer restarted or its agent stopped'**
  String get recordingWhyRestarted;

  /// No description provided for @recordingWhyDiskFull.
  ///
  /// In en, this message translates to:
  /// **'the computer\'s disk was full'**
  String get recordingWhyDiskFull;

  /// No description provided for @recordingWhyFailed.
  ///
  /// In en, this message translates to:
  /// **'the computer couldn\'t write it'**
  String get recordingWhyFailed;

  /// No description provided for @recordingWhyDropped.
  ///
  /// In en, this message translates to:
  /// **'the computer removed it unsent, with more waiting than it may keep'**
  String get recordingWhyDropped;

  /// No description provided for @recordingPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get recordingPeople;

  /// No description provided for @recordingPersonUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'{name} (unconfirmed)'**
  String recordingPersonUnconfirmed(String name);

  /// No description provided for @recordingPeopleUnconfirmedHint.
  ///
  /// In en, this message translates to:
  /// **'Unconfirmed: they connected straight to the computer, not through this server, so only the computer says who they were.'**
  String get recordingPeopleUnconfirmedHint;

  /// No description provided for @recordingStarted.
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get recordingStarted;

  /// No description provided for @recordingLength.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get recordingLength;

  /// No description provided for @recordingSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get recordingSize;

  /// No description provided for @recordingPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get recordingPicture;

  /// No description provided for @recordingPictureValue.
  ///
  /// In en, this message translates to:
  /// **'{codec} at {width} × {height}'**
  String recordingPictureValue(String codec, String width, String height);

  /// No description provided for @recordingSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get recordingSound;

  /// No description provided for @recordingSoundYes.
  ///
  /// In en, this message translates to:
  /// **'The computer\'s sound is in it'**
  String get recordingSoundYes;

  /// No description provided for @recordingSoundNo.
  ///
  /// In en, this message translates to:
  /// **'No sound (nobody had it on)'**
  String get recordingSoundNo;

  /// No description provided for @recordingPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get recordingPlay;

  /// No description provided for @recordingDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get recordingDownload;

  /// No description provided for @recordingDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get recordingDelete;

  /// No description provided for @recordingDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Recording?'**
  String get recordingDeleteTitle;

  /// No description provided for @recordingDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The recording of {pc} from {when} is deleted from the server for good. Activity keeps that it was.'**
  String recordingDeleteBody(String pc, String when);

  /// No description provided for @recordingDeleted.
  ///
  /// In en, this message translates to:
  /// **'Recording deleted'**
  String get recordingDeleted;

  /// No description provided for @recordingH265Browser.
  ///
  /// In en, this message translates to:
  /// **'This browser can\'t play H.265. Download it to watch it in a player that can.'**
  String get recordingH265Browser;

  /// No description provided for @recordingPlayApp.
  ///
  /// In en, this message translates to:
  /// **'Opens in this device\'s video player.'**
  String get recordingPlayApp;

  /// No description provided for @recordingPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the recording: {why}'**
  String recordingPlayFailed(String why);

  /// No description provided for @recordingGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Recording Not Found'**
  String get recordingGoneTitle;

  /// No description provided for @recordingGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It was deleted, or it\'s older than recordings are kept.'**
  String get recordingGoneBody;

  /// No description provided for @sessionRecordedBadge.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get sessionRecordedBadge;

  /// No description provided for @sessionRecordedTip.
  ///
  /// In en, this message translates to:
  /// **'This session is recorded, and the recording is kept on the Periscope Server.'**
  String get sessionRecordedTip;

  /// No description provided for @sessionRecordedOlder.
  ///
  /// In en, this message translates to:
  /// **'Update the agent on {host} to record its sessions.'**
  String sessionRecordedOlder(String host);

  /// No description provided for @activityPlayRecording.
  ///
  /// In en, this message translates to:
  /// **'Play Recording'**
  String get activityPlayRecording;

  /// No description provided for @evRecordingOn.
  ///
  /// In en, this message translates to:
  /// **'{who} turned on Record Sessions'**
  String evRecordingOn(String who);

  /// No description provided for @evRecordingOff.
  ///
  /// In en, this message translates to:
  /// **'{who} turned off Record Sessions'**
  String evRecordingOff(String who);

  /// No description provided for @evRecordingsKept.
  ///
  /// In en, this message translates to:
  /// **'{who} set recordings to be kept {days, plural, =1{1 day} other{{days} days}}, within {gb} GB'**
  String evRecordingsKept(String who, int days, String gb);

  /// No description provided for @evRecordingsPrunedSpace.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A recording} other{{count} recordings}} of {computers} removed to keep recordings within {gb} GB'**
  String evRecordingsPrunedSpace(int count, String computers, String gb);

  /// No description provided for @evRecordingsPrunedAge.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A recording} other{{count} recordings}} of {computers} removed after {days, plural, =1{1 day} other{{days} days}}'**
  String evRecordingsPrunedAge(int count, String computers, int days);

  /// No description provided for @evRecordingsPrunedUnfinished.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{A recording} other{{count} recordings}} of {computers} removed: still not all there after a week'**
  String evRecordingsPrunedUnfinished(int count, String computers);

  /// No description provided for @evRecordingSaved.
  ///
  /// In en, this message translates to:
  /// **'A recording of {pc} was kept: {length}, {size}, with {people}'**
  String evRecordingSaved(String pc, String length, String size, String people);

  /// No description provided for @evRecordingSavedCut.
  ///
  /// In en, this message translates to:
  /// **'A recording of {pc} was kept, cut short: {length}, {size}, with {people}'**
  String evRecordingSavedCut(
    String pc,
    String length,
    String size,
    String people,
  );

  /// No description provided for @evRecordingSavedNoPeople.
  ///
  /// In en, this message translates to:
  /// **'A recording of {pc} was kept: {length}, {size}'**
  String evRecordingSavedNoPeople(String pc, String length, String size);

  /// No description provided for @evRecordingSavedCutNoPeople.
  ///
  /// In en, this message translates to:
  /// **'A recording of {pc} was kept, cut short: {length}, {size}'**
  String evRecordingSavedCutNoPeople(String pc, String length, String size);

  /// No description provided for @evRecordingNotKept.
  ///
  /// In en, this message translates to:
  /// **'A session on {pc} couldn\'t be recorded: {why}'**
  String evRecordingNotKept(String pc, String why);

  /// No description provided for @evRecordingViewed.
  ///
  /// In en, this message translates to:
  /// **'{who} played a recording of {pc}'**
  String evRecordingViewed(String who, String pc);

  /// No description provided for @evRecordingDownloaded.
  ///
  /// In en, this message translates to:
  /// **'{who} downloaded a recording of {pc}'**
  String evRecordingDownloaded(String who, String pc);

  /// No description provided for @evRecordingDeleted.
  ///
  /// In en, this message translates to:
  /// **'{who} deleted a recording of {pc} ({length})'**
  String evRecordingDeleted(String who, String pc, String length);

  /// No description provided for @evRecordingMissed.
  ///
  /// In en, this message translates to:
  /// **'A session on {pc} wasn\'t recorded: its agent is older. Update the agent on {pc} to record its sessions.'**
  String evRecordingMissed(String pc);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
