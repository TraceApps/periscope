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
  /// **'{host} is not answering. Send a magic packet and connect when it is up?'**
  String hostsWakeAndConnectBody(String host);

  /// No description provided for @hostsWakeBody.
  ///
  /// In en, this message translates to:
  /// **'Send a magic packet to {host}?'**
  String hostsWakeBody(String host);

  /// No description provided for @hostsMagicPacketSent.
  ///
  /// In en, this message translates to:
  /// **'Magic packet sent to {host}'**
  String hostsMagicPacketSent(String host);

  /// No description provided for @hostsMagicPacketFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not send: {error}'**
  String hostsMagicPacketFailed(String error);

  /// No description provided for @hostsArpCaveat.
  ///
  /// In en, this message translates to:
  /// **'If nothing happens, the router\'s ARP entry has expired. A static ARP entry for this host makes it reliable.'**
  String get hostsArpCaveat;

  /// No description provided for @hostsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {host}?'**
  String hostsDeleteTitle(String host);

  /// No description provided for @hostsDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Its saved password, preview and port forwards go with it. This cannot be undone.'**
  String get hostsDeleteBody;

  /// A filter chip for a host tag.
  ///
  /// In en, this message translates to:
  /// **'#{tag}'**
  String hostsTagFilter(String tag);

  /// No description provided for @hostsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 host} other{{count} hosts}}'**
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

  /// No description provided for @hostsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a machine by hand, or let Periscope look for them on this network and your tailnet.'**
  String get hostsEmptyBody;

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
  /// **'Hosts'**
  String get navHosts;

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

  /// No description provided for @hostsRecheck.
  ///
  /// In en, this message translates to:
  /// **'Recheck'**
  String get hostsRecheck;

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
  /// **'Search hosts, addresses and tags'**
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

  /// No description provided for @hostsFind.
  ///
  /// In en, this message translates to:
  /// **'Find Hosts'**
  String get hostsFind;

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

  /// No description provided for @hostsNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No hosts match'**
  String get hostsNoMatches;

  /// No description provided for @hostsClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear Filters'**
  String get hostsClearFilters;

  /// No description provided for @hostsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Everything you connect to, in one place'**
  String get hostsEmptyTitle;

  /// No description provided for @hostsPointDesktopsTitle.
  ///
  /// In en, this message translates to:
  /// **'Remote desktops'**
  String get hostsPointDesktopsTitle;

  /// No description provided for @hostsPointDesktopsBody.
  ///
  /// In en, this message translates to:
  /// **'RDP and VNC, with sound, clipboard and a cursor that keeps up.'**
  String get hostsPointDesktopsBody;

  /// No description provided for @hostsPointTerminalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminals and files'**
  String get hostsPointTerminalsTitle;

  /// No description provided for @hostsPointTerminalsBody.
  ///
  /// In en, this message translates to:
  /// **'SSH with keys, port forwards and a file browser.'**
  String get hostsPointTerminalsBody;

  /// No description provided for @hostsPointWakeTitle.
  ///
  /// In en, this message translates to:
  /// **'Wake on LAN'**
  String get hostsPointWakeTitle;

  /// No description provided for @hostsPointWakeBody.
  ///
  /// In en, this message translates to:
  /// **'Connecting to a sleeping machine wakes it first.'**
  String get hostsPointWakeBody;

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

  /// No description provided for @hostCardOpenTerminal.
  ///
  /// In en, this message translates to:
  /// **'Open Terminal'**
  String get hostCardOpenTerminal;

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

  /// No description provided for @hostCardNeverConnected.
  ///
  /// In en, this message translates to:
  /// **'Never connected'**
  String get hostCardNeverConnected;

  /// No description provided for @commonClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// No description provided for @sessionsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No open sessions'**
  String get sessionsEmptyTitle;

  /// No description provided for @sessionsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Sessions you open stay here, running, while you start others.'**
  String get sessionsEmptyBody;

  /// No description provided for @sessionsGoToHosts.
  ///
  /// In en, this message translates to:
  /// **'Go to Hosts'**
  String get sessionsGoToHosts;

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
  /// **'Checking, waking and reconnecting'**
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
  /// **'Colors and font size'**
  String get settingsTerminalSummary;

  /// No description provided for @settingsSecuritySummary.
  ///
  /// In en, this message translates to:
  /// **'SSH keys and trusted servers'**
  String get settingsSecuritySummary;

  /// No description provided for @settingsAboutSummary.
  ///
  /// In en, this message translates to:
  /// **'Version, engine and licenses'**
  String get settingsAboutSummary;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsVersion(String version);

  /// No description provided for @settingsEngineUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable: {error}'**
  String settingsEngineUnavailable(String error);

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
  /// **'Used for anything live or selected. The brand gradient follows it.'**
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
  /// **'Compact Layout'**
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
  /// **'Desktop Previews'**
  String get settingsPreviews;

  /// No description provided for @settingsPreviewsBody.
  ///
  /// In en, this message translates to:
  /// **'Host cards show each desktop as it was when you last left it.'**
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
  /// **'Check Hosts on Launch'**
  String get settingsProbe;

  /// No description provided for @settingsProbeBody.
  ///
  /// In en, this message translates to:
  /// **'A brief connection to each host to see if it is up. Turn off on metered connections.'**
  String get settingsProbeBody;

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
  /// **'Asks before sending a magic packet, so a machine never wakes by accident.'**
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
  /// **'Sound and Clipboard'**
  String get settingsSoundClipboard;

  /// No description provided for @settingsPlayAudio.
  ///
  /// In en, this message translates to:
  /// **'Play Remote Audio'**
  String get settingsPlayAudio;

  /// No description provided for @settingsPlayAudioBody.
  ///
  /// In en, this message translates to:
  /// **'Sound from RDP hosts plays on this device. Takes effect on the next connection.'**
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
  /// **'The screen does not sleep while a session is open.'**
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
  /// **'Show Special Keys'**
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

  /// No description provided for @settingsFindHostsBody.
  ///
  /// In en, this message translates to:
  /// **'Look for machines on this network and your tailnet.'**
  String get settingsFindHostsBody;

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

  /// No description provided for @settingsAccentDefault.
  ///
  /// In en, this message translates to:
  /// **'Periscope Teal'**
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
  /// **'just now'**
  String get timeJustNow;

  /// Minutes ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String timeMinutesAgo(int count);

  /// Hours ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String timeHoursAgo(int count);

  /// No description provided for @timeYesterday.
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get timeYesterday;

  /// Days ago, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String timeDaysAgo(int count);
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
