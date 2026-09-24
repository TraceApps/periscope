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

  /// No description provided for @sessionStepConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get sessionStepConnect;

  /// No description provided for @sessionStepSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get sessionStepSignIn;

  /// No description provided for @sessionStepPicture.
  ///
  /// In en, this message translates to:
  /// **'Picture'**
  String get sessionStepPicture;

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

  /// No description provided for @sessionClosedByServer.
  ///
  /// In en, this message translates to:
  /// **'The connection was closed.'**
  String get sessionClosedByServer;

  /// No description provided for @sessionCertRejected.
  ///
  /// In en, this message translates to:
  /// **'Certificate not trusted. Nothing was sent to the server.'**
  String get sessionCertRejected;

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
  /// **'Connection lost. Reconnecting in {seconds}s ({attempt} of {max})'**
  String sessionReconnectingIn(int seconds, int attempt, int max);

  /// No description provided for @sessionScreenshotSaved.
  ///
  /// In en, this message translates to:
  /// **'Screenshot saved to {where}'**
  String sessionScreenshotSaved(String where);

  /// No description provided for @sessionScreenshotFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the screenshot: {error}'**
  String sessionScreenshotFailed(String error);

  /// No description provided for @sessionMonitor.
  ///
  /// In en, this message translates to:
  /// **'Monitor {number}  ·  {size}'**
  String sessionMonitor(int number, String size);

  /// No description provided for @sessionTunnelOpening.
  ///
  /// In en, this message translates to:
  /// **'Opening a tunnel through {host}'**
  String sessionTunnelOpening(String host);

  /// No description provided for @sessionTunnelFailedHost.
  ///
  /// In en, this message translates to:
  /// **'Could not open the tunnel through {host}.'**
  String sessionTunnelFailedHost(String host);

  /// No description provided for @sessionTunnelFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the tunnel: {error}'**
  String sessionTunnelFailed(String error);

  /// No description provided for @certFirstBody.
  ///
  /// In en, this message translates to:
  /// **'This is the first connection to {endpoint}. Remote desktop servers usually sign their own certificates, so check this fingerprint against the one on the host before trusting it. Nothing has been sent to the server yet.'**
  String certFirstBody(String endpoint);

  /// No description provided for @certChangedBody.
  ///
  /// In en, this message translates to:
  /// **'The certificate for {endpoint} is not the one trusted before. Servers sometimes renew their certificates, and someone intercepting the connection would also present a different one. Only trust it if you know why it changed.'**
  String certChangedBody(String endpoint);

  /// A function key cap, F1 to F12.
  ///
  /// In en, this message translates to:
  /// **'F{number}'**
  String keyCapFunction(int number);

  /// No description provided for @certPreviousFingerprint.
  ///
  /// In en, this message translates to:
  /// **'Previous Fingerprint'**
  String get certPreviousFingerprint;

  /// No description provided for @certFingerprint.
  ///
  /// In en, this message translates to:
  /// **'SHA-256 Fingerprint'**
  String get certFingerprint;

  /// No description provided for @certNewFingerprint.
  ///
  /// In en, this message translates to:
  /// **'New Fingerprint'**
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
  /// **'Verify Certificate'**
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

  /// No description provided for @editorDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Host?'**
  String get editorDeleteTitle;

  /// No description provided for @editorDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'{name} will be removed, along with its saved password and preview.'**
  String editorDeleteBody(String name);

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

  /// No description provided for @editorProtocolRdpBody.
  ///
  /// In en, this message translates to:
  /// **'Windows and KDE desktops'**
  String get editorProtocolRdpBody;

  /// No description provided for @editorProtocolVncBody.
  ///
  /// In en, this message translates to:
  /// **'Any shared screen'**
  String get editorProtocolVncBody;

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
  /// **'Host or IP'**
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
  /// **'NLA / CredSSP'**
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
  /// **'Tags'**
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
  /// **'Anything left on App Default follows Settings.'**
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
