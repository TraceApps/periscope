// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'session.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BridgeEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent()';
}


}

/// @nodoc
class $BridgeEventCopyWith<$Res>  {
$BridgeEventCopyWith(BridgeEvent _, $Res Function(BridgeEvent) __);
}


/// Adds pattern-matching-related methods to [BridgeEvent].
extension BridgeEventPatterns on BridgeEvent {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( BridgeEvent_Connecting value)?  connecting,TResult Function( BridgeEvent_Authenticating value)?  authenticating,TResult Function( BridgeEvent_Connected value)?  connected,TResult Function( BridgeEvent_FirstFrame value)?  firstFrame,TResult Function( BridgeEvent_Resized value)?  resized,TResult Function( BridgeEvent_Clipboard value)?  clipboard,TResult Function( BridgeEvent_Disconnected value)?  disconnected,TResult Function( BridgeEvent_Error value)?  error,TResult Function( BridgeEvent_CursorShape value)?  cursorShape,TResult Function( BridgeEvent_CursorDefault value)?  cursorDefault,TResult Function( BridgeEvent_CursorHidden value)?  cursorHidden,TResult Function( BridgeEvent_Bell value)?  bell,TResult Function( BridgeEvent_Monitors value)?  monitors,TResult Function( BridgeEvent_ServerPlatform value)?  serverPlatform,TResult Function( BridgeEvent_ServerVersion value)?  serverVersion,TResult Function( BridgeEvent_Security value)?  security,TResult Function( BridgeEvent_DesktopName value)?  desktopName,TResult Function( BridgeEvent_Stats value)?  stats,TResult Function( BridgeEvent_FilesSupported value)?  filesSupported,TResult Function( BridgeEvent_RemoteFiles value)?  remoteFiles,TResult Function( BridgeEvent_RemoteFilesHere value)?  remoteFilesHere,TResult Function( BridgeEvent_FilesOffered value)?  filesOffered,TResult Function( BridgeEvent_FileTransfer value)?  fileTransfer,TResult Function( BridgeEvent_Certificate value)?  certificate,TResult Function( BridgeEvent_AgentAuth value)?  agentAuth,TResult Function( BridgeEvent_AgentTrusted value)?  agentTrusted,TResult Function( BridgeEvent_AgentOffer value)?  agentOffer,TResult Function( BridgeEvent_AgentQuality value)?  agentQuality,TResult Function( BridgeEvent_AgentReconnecting value)?  agentReconnecting,TResult Function( BridgeEvent_AgentPointer value)?  agentPointer,TResult Function( BridgeEvent_AgentVirtualDisplay value)?  agentVirtualDisplay,TResult Function( BridgeEvent_AgentFollow value)?  agentFollow,TResult Function( BridgeEvent_AgentSignInScreen value)?  agentSignInScreen,TResult Function( BridgeEvent_AgentPicturesOnCard value)?  agentPicturesOnCard,TResult Function( BridgeEvent_AgentInputBlock value)?  agentInputBlock,TResult Function( BridgeEvent_AgentPrivacy value)?  agentPrivacy,TResult Function( BridgeEvent_AgentHandoff value)?  agentHandoff,TResult Function( BridgeEvent_AgentChat value)?  agentChat,TResult Function( BridgeEvent_AgentChatAck value)?  agentChatAck,TResult Function( BridgeEvent_AgentChatSeen value)?  agentChatSeen,TResult Function( BridgeEvent_AgentChatTyping value)?  agentChatTyping,TResult Function( BridgeEvent_AgentDraw value)?  agentDraw,TResult Function( BridgeEvent_AgentPeople value)?  agentPeople,TResult Function( BridgeEvent_AgentPersonPointer value)?  agentPersonPointer,TResult Function( BridgeEvent_AgentGoings value)?  agentGoings,TResult Function( BridgeEvent_Microphone value)?  microphone,TResult Function( BridgeEvent_MicrophoneFailed value)?  microphoneFailed,TResult Function( BridgeEvent_AgentClipboardImage value)?  agentClipboardImage,TResult Function( BridgeEvent_AgentPrinted value)?  agentPrinted,TResult Function( BridgeEvent_AgentFilesCopied value)?  agentFilesCopied,TResult Function( BridgeEvent_AgentControllerSeen value)?  agentControllerSeen,TResult Function( BridgeEvent_AgentAbout value)?  agentAbout,required TResult orElse(),}){
final _that = this;
switch (_that) {
case BridgeEvent_Connecting() when connecting != null:
return connecting(_that);case BridgeEvent_Authenticating() when authenticating != null:
return authenticating(_that);case BridgeEvent_Connected() when connected != null:
return connected(_that);case BridgeEvent_FirstFrame() when firstFrame != null:
return firstFrame(_that);case BridgeEvent_Resized() when resized != null:
return resized(_that);case BridgeEvent_Clipboard() when clipboard != null:
return clipboard(_that);case BridgeEvent_Disconnected() when disconnected != null:
return disconnected(_that);case BridgeEvent_Error() when error != null:
return error(_that);case BridgeEvent_CursorShape() when cursorShape != null:
return cursorShape(_that);case BridgeEvent_CursorDefault() when cursorDefault != null:
return cursorDefault(_that);case BridgeEvent_CursorHidden() when cursorHidden != null:
return cursorHidden(_that);case BridgeEvent_Bell() when bell != null:
return bell(_that);case BridgeEvent_Monitors() when monitors != null:
return monitors(_that);case BridgeEvent_ServerPlatform() when serverPlatform != null:
return serverPlatform(_that);case BridgeEvent_ServerVersion() when serverVersion != null:
return serverVersion(_that);case BridgeEvent_Security() when security != null:
return security(_that);case BridgeEvent_DesktopName() when desktopName != null:
return desktopName(_that);case BridgeEvent_Stats() when stats != null:
return stats(_that);case BridgeEvent_FilesSupported() when filesSupported != null:
return filesSupported(_that);case BridgeEvent_RemoteFiles() when remoteFiles != null:
return remoteFiles(_that);case BridgeEvent_RemoteFilesHere() when remoteFilesHere != null:
return remoteFilesHere(_that);case BridgeEvent_FilesOffered() when filesOffered != null:
return filesOffered(_that);case BridgeEvent_FileTransfer() when fileTransfer != null:
return fileTransfer(_that);case BridgeEvent_Certificate() when certificate != null:
return certificate(_that);case BridgeEvent_AgentAuth() when agentAuth != null:
return agentAuth(_that);case BridgeEvent_AgentTrusted() when agentTrusted != null:
return agentTrusted(_that);case BridgeEvent_AgentOffer() when agentOffer != null:
return agentOffer(_that);case BridgeEvent_AgentQuality() when agentQuality != null:
return agentQuality(_that);case BridgeEvent_AgentReconnecting() when agentReconnecting != null:
return agentReconnecting(_that);case BridgeEvent_AgentPointer() when agentPointer != null:
return agentPointer(_that);case BridgeEvent_AgentVirtualDisplay() when agentVirtualDisplay != null:
return agentVirtualDisplay(_that);case BridgeEvent_AgentFollow() when agentFollow != null:
return agentFollow(_that);case BridgeEvent_AgentSignInScreen() when agentSignInScreen != null:
return agentSignInScreen(_that);case BridgeEvent_AgentPicturesOnCard() when agentPicturesOnCard != null:
return agentPicturesOnCard(_that);case BridgeEvent_AgentInputBlock() when agentInputBlock != null:
return agentInputBlock(_that);case BridgeEvent_AgentPrivacy() when agentPrivacy != null:
return agentPrivacy(_that);case BridgeEvent_AgentHandoff() when agentHandoff != null:
return agentHandoff(_that);case BridgeEvent_AgentChat() when agentChat != null:
return agentChat(_that);case BridgeEvent_AgentChatAck() when agentChatAck != null:
return agentChatAck(_that);case BridgeEvent_AgentChatSeen() when agentChatSeen != null:
return agentChatSeen(_that);case BridgeEvent_AgentChatTyping() when agentChatTyping != null:
return agentChatTyping(_that);case BridgeEvent_AgentDraw() when agentDraw != null:
return agentDraw(_that);case BridgeEvent_AgentPeople() when agentPeople != null:
return agentPeople(_that);case BridgeEvent_AgentPersonPointer() when agentPersonPointer != null:
return agentPersonPointer(_that);case BridgeEvent_AgentGoings() when agentGoings != null:
return agentGoings(_that);case BridgeEvent_Microphone() when microphone != null:
return microphone(_that);case BridgeEvent_MicrophoneFailed() when microphoneFailed != null:
return microphoneFailed(_that);case BridgeEvent_AgentClipboardImage() when agentClipboardImage != null:
return agentClipboardImage(_that);case BridgeEvent_AgentPrinted() when agentPrinted != null:
return agentPrinted(_that);case BridgeEvent_AgentFilesCopied() when agentFilesCopied != null:
return agentFilesCopied(_that);case BridgeEvent_AgentControllerSeen() when agentControllerSeen != null:
return agentControllerSeen(_that);case BridgeEvent_AgentAbout() when agentAbout != null:
return agentAbout(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( BridgeEvent_Connecting value)  connecting,required TResult Function( BridgeEvent_Authenticating value)  authenticating,required TResult Function( BridgeEvent_Connected value)  connected,required TResult Function( BridgeEvent_FirstFrame value)  firstFrame,required TResult Function( BridgeEvent_Resized value)  resized,required TResult Function( BridgeEvent_Clipboard value)  clipboard,required TResult Function( BridgeEvent_Disconnected value)  disconnected,required TResult Function( BridgeEvent_Error value)  error,required TResult Function( BridgeEvent_CursorShape value)  cursorShape,required TResult Function( BridgeEvent_CursorDefault value)  cursorDefault,required TResult Function( BridgeEvent_CursorHidden value)  cursorHidden,required TResult Function( BridgeEvent_Bell value)  bell,required TResult Function( BridgeEvent_Monitors value)  monitors,required TResult Function( BridgeEvent_ServerPlatform value)  serverPlatform,required TResult Function( BridgeEvent_ServerVersion value)  serverVersion,required TResult Function( BridgeEvent_Security value)  security,required TResult Function( BridgeEvent_DesktopName value)  desktopName,required TResult Function( BridgeEvent_Stats value)  stats,required TResult Function( BridgeEvent_FilesSupported value)  filesSupported,required TResult Function( BridgeEvent_RemoteFiles value)  remoteFiles,required TResult Function( BridgeEvent_RemoteFilesHere value)  remoteFilesHere,required TResult Function( BridgeEvent_FilesOffered value)  filesOffered,required TResult Function( BridgeEvent_FileTransfer value)  fileTransfer,required TResult Function( BridgeEvent_Certificate value)  certificate,required TResult Function( BridgeEvent_AgentAuth value)  agentAuth,required TResult Function( BridgeEvent_AgentTrusted value)  agentTrusted,required TResult Function( BridgeEvent_AgentOffer value)  agentOffer,required TResult Function( BridgeEvent_AgentQuality value)  agentQuality,required TResult Function( BridgeEvent_AgentReconnecting value)  agentReconnecting,required TResult Function( BridgeEvent_AgentPointer value)  agentPointer,required TResult Function( BridgeEvent_AgentVirtualDisplay value)  agentVirtualDisplay,required TResult Function( BridgeEvent_AgentFollow value)  agentFollow,required TResult Function( BridgeEvent_AgentSignInScreen value)  agentSignInScreen,required TResult Function( BridgeEvent_AgentPicturesOnCard value)  agentPicturesOnCard,required TResult Function( BridgeEvent_AgentInputBlock value)  agentInputBlock,required TResult Function( BridgeEvent_AgentPrivacy value)  agentPrivacy,required TResult Function( BridgeEvent_AgentHandoff value)  agentHandoff,required TResult Function( BridgeEvent_AgentChat value)  agentChat,required TResult Function( BridgeEvent_AgentChatAck value)  agentChatAck,required TResult Function( BridgeEvent_AgentChatSeen value)  agentChatSeen,required TResult Function( BridgeEvent_AgentChatTyping value)  agentChatTyping,required TResult Function( BridgeEvent_AgentDraw value)  agentDraw,required TResult Function( BridgeEvent_AgentPeople value)  agentPeople,required TResult Function( BridgeEvent_AgentPersonPointer value)  agentPersonPointer,required TResult Function( BridgeEvent_AgentGoings value)  agentGoings,required TResult Function( BridgeEvent_Microphone value)  microphone,required TResult Function( BridgeEvent_MicrophoneFailed value)  microphoneFailed,required TResult Function( BridgeEvent_AgentClipboardImage value)  agentClipboardImage,required TResult Function( BridgeEvent_AgentPrinted value)  agentPrinted,required TResult Function( BridgeEvent_AgentFilesCopied value)  agentFilesCopied,required TResult Function( BridgeEvent_AgentControllerSeen value)  agentControllerSeen,required TResult Function( BridgeEvent_AgentAbout value)  agentAbout,}){
final _that = this;
switch (_that) {
case BridgeEvent_Connecting():
return connecting(_that);case BridgeEvent_Authenticating():
return authenticating(_that);case BridgeEvent_Connected():
return connected(_that);case BridgeEvent_FirstFrame():
return firstFrame(_that);case BridgeEvent_Resized():
return resized(_that);case BridgeEvent_Clipboard():
return clipboard(_that);case BridgeEvent_Disconnected():
return disconnected(_that);case BridgeEvent_Error():
return error(_that);case BridgeEvent_CursorShape():
return cursorShape(_that);case BridgeEvent_CursorDefault():
return cursorDefault(_that);case BridgeEvent_CursorHidden():
return cursorHidden(_that);case BridgeEvent_Bell():
return bell(_that);case BridgeEvent_Monitors():
return monitors(_that);case BridgeEvent_ServerPlatform():
return serverPlatform(_that);case BridgeEvent_ServerVersion():
return serverVersion(_that);case BridgeEvent_Security():
return security(_that);case BridgeEvent_DesktopName():
return desktopName(_that);case BridgeEvent_Stats():
return stats(_that);case BridgeEvent_FilesSupported():
return filesSupported(_that);case BridgeEvent_RemoteFiles():
return remoteFiles(_that);case BridgeEvent_RemoteFilesHere():
return remoteFilesHere(_that);case BridgeEvent_FilesOffered():
return filesOffered(_that);case BridgeEvent_FileTransfer():
return fileTransfer(_that);case BridgeEvent_Certificate():
return certificate(_that);case BridgeEvent_AgentAuth():
return agentAuth(_that);case BridgeEvent_AgentTrusted():
return agentTrusted(_that);case BridgeEvent_AgentOffer():
return agentOffer(_that);case BridgeEvent_AgentQuality():
return agentQuality(_that);case BridgeEvent_AgentReconnecting():
return agentReconnecting(_that);case BridgeEvent_AgentPointer():
return agentPointer(_that);case BridgeEvent_AgentVirtualDisplay():
return agentVirtualDisplay(_that);case BridgeEvent_AgentFollow():
return agentFollow(_that);case BridgeEvent_AgentSignInScreen():
return agentSignInScreen(_that);case BridgeEvent_AgentPicturesOnCard():
return agentPicturesOnCard(_that);case BridgeEvent_AgentInputBlock():
return agentInputBlock(_that);case BridgeEvent_AgentPrivacy():
return agentPrivacy(_that);case BridgeEvent_AgentHandoff():
return agentHandoff(_that);case BridgeEvent_AgentChat():
return agentChat(_that);case BridgeEvent_AgentChatAck():
return agentChatAck(_that);case BridgeEvent_AgentChatSeen():
return agentChatSeen(_that);case BridgeEvent_AgentChatTyping():
return agentChatTyping(_that);case BridgeEvent_AgentDraw():
return agentDraw(_that);case BridgeEvent_AgentPeople():
return agentPeople(_that);case BridgeEvent_AgentPersonPointer():
return agentPersonPointer(_that);case BridgeEvent_AgentGoings():
return agentGoings(_that);case BridgeEvent_Microphone():
return microphone(_that);case BridgeEvent_MicrophoneFailed():
return microphoneFailed(_that);case BridgeEvent_AgentClipboardImage():
return agentClipboardImage(_that);case BridgeEvent_AgentPrinted():
return agentPrinted(_that);case BridgeEvent_AgentFilesCopied():
return agentFilesCopied(_that);case BridgeEvent_AgentControllerSeen():
return agentControllerSeen(_that);case BridgeEvent_AgentAbout():
return agentAbout(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( BridgeEvent_Connecting value)?  connecting,TResult? Function( BridgeEvent_Authenticating value)?  authenticating,TResult? Function( BridgeEvent_Connected value)?  connected,TResult? Function( BridgeEvent_FirstFrame value)?  firstFrame,TResult? Function( BridgeEvent_Resized value)?  resized,TResult? Function( BridgeEvent_Clipboard value)?  clipboard,TResult? Function( BridgeEvent_Disconnected value)?  disconnected,TResult? Function( BridgeEvent_Error value)?  error,TResult? Function( BridgeEvent_CursorShape value)?  cursorShape,TResult? Function( BridgeEvent_CursorDefault value)?  cursorDefault,TResult? Function( BridgeEvent_CursorHidden value)?  cursorHidden,TResult? Function( BridgeEvent_Bell value)?  bell,TResult? Function( BridgeEvent_Monitors value)?  monitors,TResult? Function( BridgeEvent_ServerPlatform value)?  serverPlatform,TResult? Function( BridgeEvent_ServerVersion value)?  serverVersion,TResult? Function( BridgeEvent_Security value)?  security,TResult? Function( BridgeEvent_DesktopName value)?  desktopName,TResult? Function( BridgeEvent_Stats value)?  stats,TResult? Function( BridgeEvent_FilesSupported value)?  filesSupported,TResult? Function( BridgeEvent_RemoteFiles value)?  remoteFiles,TResult? Function( BridgeEvent_RemoteFilesHere value)?  remoteFilesHere,TResult? Function( BridgeEvent_FilesOffered value)?  filesOffered,TResult? Function( BridgeEvent_FileTransfer value)?  fileTransfer,TResult? Function( BridgeEvent_Certificate value)?  certificate,TResult? Function( BridgeEvent_AgentAuth value)?  agentAuth,TResult? Function( BridgeEvent_AgentTrusted value)?  agentTrusted,TResult? Function( BridgeEvent_AgentOffer value)?  agentOffer,TResult? Function( BridgeEvent_AgentQuality value)?  agentQuality,TResult? Function( BridgeEvent_AgentReconnecting value)?  agentReconnecting,TResult? Function( BridgeEvent_AgentPointer value)?  agentPointer,TResult? Function( BridgeEvent_AgentVirtualDisplay value)?  agentVirtualDisplay,TResult? Function( BridgeEvent_AgentFollow value)?  agentFollow,TResult? Function( BridgeEvent_AgentSignInScreen value)?  agentSignInScreen,TResult? Function( BridgeEvent_AgentPicturesOnCard value)?  agentPicturesOnCard,TResult? Function( BridgeEvent_AgentInputBlock value)?  agentInputBlock,TResult? Function( BridgeEvent_AgentPrivacy value)?  agentPrivacy,TResult? Function( BridgeEvent_AgentHandoff value)?  agentHandoff,TResult? Function( BridgeEvent_AgentChat value)?  agentChat,TResult? Function( BridgeEvent_AgentChatAck value)?  agentChatAck,TResult? Function( BridgeEvent_AgentChatSeen value)?  agentChatSeen,TResult? Function( BridgeEvent_AgentChatTyping value)?  agentChatTyping,TResult? Function( BridgeEvent_AgentDraw value)?  agentDraw,TResult? Function( BridgeEvent_AgentPeople value)?  agentPeople,TResult? Function( BridgeEvent_AgentPersonPointer value)?  agentPersonPointer,TResult? Function( BridgeEvent_AgentGoings value)?  agentGoings,TResult? Function( BridgeEvent_Microphone value)?  microphone,TResult? Function( BridgeEvent_MicrophoneFailed value)?  microphoneFailed,TResult? Function( BridgeEvent_AgentClipboardImage value)?  agentClipboardImage,TResult? Function( BridgeEvent_AgentPrinted value)?  agentPrinted,TResult? Function( BridgeEvent_AgentFilesCopied value)?  agentFilesCopied,TResult? Function( BridgeEvent_AgentControllerSeen value)?  agentControllerSeen,TResult? Function( BridgeEvent_AgentAbout value)?  agentAbout,}){
final _that = this;
switch (_that) {
case BridgeEvent_Connecting() when connecting != null:
return connecting(_that);case BridgeEvent_Authenticating() when authenticating != null:
return authenticating(_that);case BridgeEvent_Connected() when connected != null:
return connected(_that);case BridgeEvent_FirstFrame() when firstFrame != null:
return firstFrame(_that);case BridgeEvent_Resized() when resized != null:
return resized(_that);case BridgeEvent_Clipboard() when clipboard != null:
return clipboard(_that);case BridgeEvent_Disconnected() when disconnected != null:
return disconnected(_that);case BridgeEvent_Error() when error != null:
return error(_that);case BridgeEvent_CursorShape() when cursorShape != null:
return cursorShape(_that);case BridgeEvent_CursorDefault() when cursorDefault != null:
return cursorDefault(_that);case BridgeEvent_CursorHidden() when cursorHidden != null:
return cursorHidden(_that);case BridgeEvent_Bell() when bell != null:
return bell(_that);case BridgeEvent_Monitors() when monitors != null:
return monitors(_that);case BridgeEvent_ServerPlatform() when serverPlatform != null:
return serverPlatform(_that);case BridgeEvent_ServerVersion() when serverVersion != null:
return serverVersion(_that);case BridgeEvent_Security() when security != null:
return security(_that);case BridgeEvent_DesktopName() when desktopName != null:
return desktopName(_that);case BridgeEvent_Stats() when stats != null:
return stats(_that);case BridgeEvent_FilesSupported() when filesSupported != null:
return filesSupported(_that);case BridgeEvent_RemoteFiles() when remoteFiles != null:
return remoteFiles(_that);case BridgeEvent_RemoteFilesHere() when remoteFilesHere != null:
return remoteFilesHere(_that);case BridgeEvent_FilesOffered() when filesOffered != null:
return filesOffered(_that);case BridgeEvent_FileTransfer() when fileTransfer != null:
return fileTransfer(_that);case BridgeEvent_Certificate() when certificate != null:
return certificate(_that);case BridgeEvent_AgentAuth() when agentAuth != null:
return agentAuth(_that);case BridgeEvent_AgentTrusted() when agentTrusted != null:
return agentTrusted(_that);case BridgeEvent_AgentOffer() when agentOffer != null:
return agentOffer(_that);case BridgeEvent_AgentQuality() when agentQuality != null:
return agentQuality(_that);case BridgeEvent_AgentReconnecting() when agentReconnecting != null:
return agentReconnecting(_that);case BridgeEvent_AgentPointer() when agentPointer != null:
return agentPointer(_that);case BridgeEvent_AgentVirtualDisplay() when agentVirtualDisplay != null:
return agentVirtualDisplay(_that);case BridgeEvent_AgentFollow() when agentFollow != null:
return agentFollow(_that);case BridgeEvent_AgentSignInScreen() when agentSignInScreen != null:
return agentSignInScreen(_that);case BridgeEvent_AgentPicturesOnCard() when agentPicturesOnCard != null:
return agentPicturesOnCard(_that);case BridgeEvent_AgentInputBlock() when agentInputBlock != null:
return agentInputBlock(_that);case BridgeEvent_AgentPrivacy() when agentPrivacy != null:
return agentPrivacy(_that);case BridgeEvent_AgentHandoff() when agentHandoff != null:
return agentHandoff(_that);case BridgeEvent_AgentChat() when agentChat != null:
return agentChat(_that);case BridgeEvent_AgentChatAck() when agentChatAck != null:
return agentChatAck(_that);case BridgeEvent_AgentChatSeen() when agentChatSeen != null:
return agentChatSeen(_that);case BridgeEvent_AgentChatTyping() when agentChatTyping != null:
return agentChatTyping(_that);case BridgeEvent_AgentDraw() when agentDraw != null:
return agentDraw(_that);case BridgeEvent_AgentPeople() when agentPeople != null:
return agentPeople(_that);case BridgeEvent_AgentPersonPointer() when agentPersonPointer != null:
return agentPersonPointer(_that);case BridgeEvent_AgentGoings() when agentGoings != null:
return agentGoings(_that);case BridgeEvent_Microphone() when microphone != null:
return microphone(_that);case BridgeEvent_MicrophoneFailed() when microphoneFailed != null:
return microphoneFailed(_that);case BridgeEvent_AgentClipboardImage() when agentClipboardImage != null:
return agentClipboardImage(_that);case BridgeEvent_AgentPrinted() when agentPrinted != null:
return agentPrinted(_that);case BridgeEvent_AgentFilesCopied() when agentFilesCopied != null:
return agentFilesCopied(_that);case BridgeEvent_AgentControllerSeen() when agentControllerSeen != null:
return agentControllerSeen(_that);case BridgeEvent_AgentAbout() when agentAbout != null:
return agentAbout(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  connecting,TResult Function()?  authenticating,TResult Function( int width,  int height)?  connected,TResult Function()?  firstFrame,TResult Function( int width,  int height)?  resized,TResult Function( String text)?  clipboard,TResult Function( String? reason)?  disconnected,TResult Function( String message)?  error,TResult Function( int width,  int height,  int hotX,  int hotY,  Uint8List rgba)?  cursorShape,TResult Function()?  cursorDefault,TResult Function()?  cursorHidden,TResult Function()?  bell,TResult Function( List<BridgeMonitor> monitors)?  monitors,TResult Function( String platform,  int? windowsBuild)?  serverPlatform,TResult Function( String version)?  serverVersion,TResult Function( bool encrypted,  bool verified)?  security,TResult Function( String name)?  desktopName,TResult Function( double fps,  int kbps,  int? rttMs,  String? codec,  double? decodeMs,  int width,  int height,  int? dropped,  int? gaps)?  stats,TResult Function( bool supported)?  filesSupported,TResult Function( List<BridgeRemoteFile> files)?  remoteFiles,TResult Function( List<String> paths)?  remoteFilesHere,TResult Function( bool ok)?  filesOffered,TResult Function( BridgeTransfer progress)?  fileTransfer,TResult Function( String sha256,  String subject,  String issuer,  String notAfter,  String? previous)?  certificate,TResult Function( String state,  List<String> methods,  String code)?  agentAuth,TResult Function( String sha256)?  agentTrusted,TResult Function( String sdp)?  agentOffer,TResult Function( String level,  int? rttMs,  int loss,  int kbps,  int fullKbps,  int fps,  int fullFps,  int? side,  String path)?  agentQuality,TResult Function()?  agentReconnecting,TResult Function( double x,  double y,  bool shown)?  agentPointer,TResult Function( int? screen)?  agentVirtualDisplay,TResult Function( int? cursor,  int? focus)?  agentFollow,TResult Function( bool up)?  agentSignInScreen,TResult Function( bool fromCard)?  agentPicturesOnCard,TResult Function( String state,  String? why)?  agentInputBlock,TResult Function( String state,  String? why,  String? words)?  agentPrivacy,TResult Function( PlatformInt64 device)?  agentHandoff,TResult Function( String id,  String from,  String text,  PlatformInt64 at)?  agentChat,TResult Function( String id)?  agentChatAck,TResult Function( String id)?  agentChatSeen,TResult Function( bool typing)?  agentChatTyping,TResult Function( String json)?  agentDraw,TResult Function( String json)?  agentPeople,TResult Function( int id,  double x,  double y,  bool shown)?  agentPersonPointer,TResult Function( String json)?  agentGoings,TResult Function( bool open)?  microphone,TResult Function()?  microphoneFailed,TResult Function( Uint8List png)?  agentClipboardImage,TResult Function( String name,  int? pages,  Uint8List pdf)?  agentPrinted,TResult Function( List<AgentCopiedFile> files)?  agentFilesCopied,TResult Function( String description)?  agentControllerSeen,TResult Function( String? osId,  String? osName,  String? osVersion,  String? kernel,  String? arch,  String? host,  String? desktop,  String? session,  String? gpu,  String? encoder,  bool files,  bool gamepads,  bool virtualDisplay,  bool chat,  bool chatLive,  bool gameMode,  bool blockInput,  bool? lockOnDisconnect,  List<String> limits,  bool points,  bool draws,  bool drawsInPicture,  bool privacy,  String? privacyWhy,  String? privacyName,  int viewers,  bool? notes,  bool? followsCursor,  bool? followsFocus,  String? forwards,  bool? pen,  String? penWhy,  bool? recorded,  String? printing)?  agentAbout,required TResult orElse(),}) {final _that = this;
switch (_that) {
case BridgeEvent_Connecting() when connecting != null:
return connecting();case BridgeEvent_Authenticating() when authenticating != null:
return authenticating();case BridgeEvent_Connected() when connected != null:
return connected(_that.width,_that.height);case BridgeEvent_FirstFrame() when firstFrame != null:
return firstFrame();case BridgeEvent_Resized() when resized != null:
return resized(_that.width,_that.height);case BridgeEvent_Clipboard() when clipboard != null:
return clipboard(_that.text);case BridgeEvent_Disconnected() when disconnected != null:
return disconnected(_that.reason);case BridgeEvent_Error() when error != null:
return error(_that.message);case BridgeEvent_CursorShape() when cursorShape != null:
return cursorShape(_that.width,_that.height,_that.hotX,_that.hotY,_that.rgba);case BridgeEvent_CursorDefault() when cursorDefault != null:
return cursorDefault();case BridgeEvent_CursorHidden() when cursorHidden != null:
return cursorHidden();case BridgeEvent_Bell() when bell != null:
return bell();case BridgeEvent_Monitors() when monitors != null:
return monitors(_that.monitors);case BridgeEvent_ServerPlatform() when serverPlatform != null:
return serverPlatform(_that.platform,_that.windowsBuild);case BridgeEvent_ServerVersion() when serverVersion != null:
return serverVersion(_that.version);case BridgeEvent_Security() when security != null:
return security(_that.encrypted,_that.verified);case BridgeEvent_DesktopName() when desktopName != null:
return desktopName(_that.name);case BridgeEvent_Stats() when stats != null:
return stats(_that.fps,_that.kbps,_that.rttMs,_that.codec,_that.decodeMs,_that.width,_that.height,_that.dropped,_that.gaps);case BridgeEvent_FilesSupported() when filesSupported != null:
return filesSupported(_that.supported);case BridgeEvent_RemoteFiles() when remoteFiles != null:
return remoteFiles(_that.files);case BridgeEvent_RemoteFilesHere() when remoteFilesHere != null:
return remoteFilesHere(_that.paths);case BridgeEvent_FilesOffered() when filesOffered != null:
return filesOffered(_that.ok);case BridgeEvent_FileTransfer() when fileTransfer != null:
return fileTransfer(_that.progress);case BridgeEvent_Certificate() when certificate != null:
return certificate(_that.sha256,_that.subject,_that.issuer,_that.notAfter,_that.previous);case BridgeEvent_AgentAuth() when agentAuth != null:
return agentAuth(_that.state,_that.methods,_that.code);case BridgeEvent_AgentTrusted() when agentTrusted != null:
return agentTrusted(_that.sha256);case BridgeEvent_AgentOffer() when agentOffer != null:
return agentOffer(_that.sdp);case BridgeEvent_AgentQuality() when agentQuality != null:
return agentQuality(_that.level,_that.rttMs,_that.loss,_that.kbps,_that.fullKbps,_that.fps,_that.fullFps,_that.side,_that.path);case BridgeEvent_AgentReconnecting() when agentReconnecting != null:
return agentReconnecting();case BridgeEvent_AgentPointer() when agentPointer != null:
return agentPointer(_that.x,_that.y,_that.shown);case BridgeEvent_AgentVirtualDisplay() when agentVirtualDisplay != null:
return agentVirtualDisplay(_that.screen);case BridgeEvent_AgentFollow() when agentFollow != null:
return agentFollow(_that.cursor,_that.focus);case BridgeEvent_AgentSignInScreen() when agentSignInScreen != null:
return agentSignInScreen(_that.up);case BridgeEvent_AgentPicturesOnCard() when agentPicturesOnCard != null:
return agentPicturesOnCard(_that.fromCard);case BridgeEvent_AgentInputBlock() when agentInputBlock != null:
return agentInputBlock(_that.state,_that.why);case BridgeEvent_AgentPrivacy() when agentPrivacy != null:
return agentPrivacy(_that.state,_that.why,_that.words);case BridgeEvent_AgentHandoff() when agentHandoff != null:
return agentHandoff(_that.device);case BridgeEvent_AgentChat() when agentChat != null:
return agentChat(_that.id,_that.from,_that.text,_that.at);case BridgeEvent_AgentChatAck() when agentChatAck != null:
return agentChatAck(_that.id);case BridgeEvent_AgentChatSeen() when agentChatSeen != null:
return agentChatSeen(_that.id);case BridgeEvent_AgentChatTyping() when agentChatTyping != null:
return agentChatTyping(_that.typing);case BridgeEvent_AgentDraw() when agentDraw != null:
return agentDraw(_that.json);case BridgeEvent_AgentPeople() when agentPeople != null:
return agentPeople(_that.json);case BridgeEvent_AgentPersonPointer() when agentPersonPointer != null:
return agentPersonPointer(_that.id,_that.x,_that.y,_that.shown);case BridgeEvent_AgentGoings() when agentGoings != null:
return agentGoings(_that.json);case BridgeEvent_Microphone() when microphone != null:
return microphone(_that.open);case BridgeEvent_MicrophoneFailed() when microphoneFailed != null:
return microphoneFailed();case BridgeEvent_AgentClipboardImage() when agentClipboardImage != null:
return agentClipboardImage(_that.png);case BridgeEvent_AgentPrinted() when agentPrinted != null:
return agentPrinted(_that.name,_that.pages,_that.pdf);case BridgeEvent_AgentFilesCopied() when agentFilesCopied != null:
return agentFilesCopied(_that.files);case BridgeEvent_AgentControllerSeen() when agentControllerSeen != null:
return agentControllerSeen(_that.description);case BridgeEvent_AgentAbout() when agentAbout != null:
return agentAbout(_that.osId,_that.osName,_that.osVersion,_that.kernel,_that.arch,_that.host,_that.desktop,_that.session,_that.gpu,_that.encoder,_that.files,_that.gamepads,_that.virtualDisplay,_that.chat,_that.chatLive,_that.gameMode,_that.blockInput,_that.lockOnDisconnect,_that.limits,_that.points,_that.draws,_that.drawsInPicture,_that.privacy,_that.privacyWhy,_that.privacyName,_that.viewers,_that.notes,_that.followsCursor,_that.followsFocus,_that.forwards,_that.pen,_that.penWhy,_that.recorded,_that.printing);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  connecting,required TResult Function()  authenticating,required TResult Function( int width,  int height)  connected,required TResult Function()  firstFrame,required TResult Function( int width,  int height)  resized,required TResult Function( String text)  clipboard,required TResult Function( String? reason)  disconnected,required TResult Function( String message)  error,required TResult Function( int width,  int height,  int hotX,  int hotY,  Uint8List rgba)  cursorShape,required TResult Function()  cursorDefault,required TResult Function()  cursorHidden,required TResult Function()  bell,required TResult Function( List<BridgeMonitor> monitors)  monitors,required TResult Function( String platform,  int? windowsBuild)  serverPlatform,required TResult Function( String version)  serverVersion,required TResult Function( bool encrypted,  bool verified)  security,required TResult Function( String name)  desktopName,required TResult Function( double fps,  int kbps,  int? rttMs,  String? codec,  double? decodeMs,  int width,  int height,  int? dropped,  int? gaps)  stats,required TResult Function( bool supported)  filesSupported,required TResult Function( List<BridgeRemoteFile> files)  remoteFiles,required TResult Function( List<String> paths)  remoteFilesHere,required TResult Function( bool ok)  filesOffered,required TResult Function( BridgeTransfer progress)  fileTransfer,required TResult Function( String sha256,  String subject,  String issuer,  String notAfter,  String? previous)  certificate,required TResult Function( String state,  List<String> methods,  String code)  agentAuth,required TResult Function( String sha256)  agentTrusted,required TResult Function( String sdp)  agentOffer,required TResult Function( String level,  int? rttMs,  int loss,  int kbps,  int fullKbps,  int fps,  int fullFps,  int? side,  String path)  agentQuality,required TResult Function()  agentReconnecting,required TResult Function( double x,  double y,  bool shown)  agentPointer,required TResult Function( int? screen)  agentVirtualDisplay,required TResult Function( int? cursor,  int? focus)  agentFollow,required TResult Function( bool up)  agentSignInScreen,required TResult Function( bool fromCard)  agentPicturesOnCard,required TResult Function( String state,  String? why)  agentInputBlock,required TResult Function( String state,  String? why,  String? words)  agentPrivacy,required TResult Function( PlatformInt64 device)  agentHandoff,required TResult Function( String id,  String from,  String text,  PlatformInt64 at)  agentChat,required TResult Function( String id)  agentChatAck,required TResult Function( String id)  agentChatSeen,required TResult Function( bool typing)  agentChatTyping,required TResult Function( String json)  agentDraw,required TResult Function( String json)  agentPeople,required TResult Function( int id,  double x,  double y,  bool shown)  agentPersonPointer,required TResult Function( String json)  agentGoings,required TResult Function( bool open)  microphone,required TResult Function()  microphoneFailed,required TResult Function( Uint8List png)  agentClipboardImage,required TResult Function( String name,  int? pages,  Uint8List pdf)  agentPrinted,required TResult Function( List<AgentCopiedFile> files)  agentFilesCopied,required TResult Function( String description)  agentControllerSeen,required TResult Function( String? osId,  String? osName,  String? osVersion,  String? kernel,  String? arch,  String? host,  String? desktop,  String? session,  String? gpu,  String? encoder,  bool files,  bool gamepads,  bool virtualDisplay,  bool chat,  bool chatLive,  bool gameMode,  bool blockInput,  bool? lockOnDisconnect,  List<String> limits,  bool points,  bool draws,  bool drawsInPicture,  bool privacy,  String? privacyWhy,  String? privacyName,  int viewers,  bool? notes,  bool? followsCursor,  bool? followsFocus,  String? forwards,  bool? pen,  String? penWhy,  bool? recorded,  String? printing)  agentAbout,}) {final _that = this;
switch (_that) {
case BridgeEvent_Connecting():
return connecting();case BridgeEvent_Authenticating():
return authenticating();case BridgeEvent_Connected():
return connected(_that.width,_that.height);case BridgeEvent_FirstFrame():
return firstFrame();case BridgeEvent_Resized():
return resized(_that.width,_that.height);case BridgeEvent_Clipboard():
return clipboard(_that.text);case BridgeEvent_Disconnected():
return disconnected(_that.reason);case BridgeEvent_Error():
return error(_that.message);case BridgeEvent_CursorShape():
return cursorShape(_that.width,_that.height,_that.hotX,_that.hotY,_that.rgba);case BridgeEvent_CursorDefault():
return cursorDefault();case BridgeEvent_CursorHidden():
return cursorHidden();case BridgeEvent_Bell():
return bell();case BridgeEvent_Monitors():
return monitors(_that.monitors);case BridgeEvent_ServerPlatform():
return serverPlatform(_that.platform,_that.windowsBuild);case BridgeEvent_ServerVersion():
return serverVersion(_that.version);case BridgeEvent_Security():
return security(_that.encrypted,_that.verified);case BridgeEvent_DesktopName():
return desktopName(_that.name);case BridgeEvent_Stats():
return stats(_that.fps,_that.kbps,_that.rttMs,_that.codec,_that.decodeMs,_that.width,_that.height,_that.dropped,_that.gaps);case BridgeEvent_FilesSupported():
return filesSupported(_that.supported);case BridgeEvent_RemoteFiles():
return remoteFiles(_that.files);case BridgeEvent_RemoteFilesHere():
return remoteFilesHere(_that.paths);case BridgeEvent_FilesOffered():
return filesOffered(_that.ok);case BridgeEvent_FileTransfer():
return fileTransfer(_that.progress);case BridgeEvent_Certificate():
return certificate(_that.sha256,_that.subject,_that.issuer,_that.notAfter,_that.previous);case BridgeEvent_AgentAuth():
return agentAuth(_that.state,_that.methods,_that.code);case BridgeEvent_AgentTrusted():
return agentTrusted(_that.sha256);case BridgeEvent_AgentOffer():
return agentOffer(_that.sdp);case BridgeEvent_AgentQuality():
return agentQuality(_that.level,_that.rttMs,_that.loss,_that.kbps,_that.fullKbps,_that.fps,_that.fullFps,_that.side,_that.path);case BridgeEvent_AgentReconnecting():
return agentReconnecting();case BridgeEvent_AgentPointer():
return agentPointer(_that.x,_that.y,_that.shown);case BridgeEvent_AgentVirtualDisplay():
return agentVirtualDisplay(_that.screen);case BridgeEvent_AgentFollow():
return agentFollow(_that.cursor,_that.focus);case BridgeEvent_AgentSignInScreen():
return agentSignInScreen(_that.up);case BridgeEvent_AgentPicturesOnCard():
return agentPicturesOnCard(_that.fromCard);case BridgeEvent_AgentInputBlock():
return agentInputBlock(_that.state,_that.why);case BridgeEvent_AgentPrivacy():
return agentPrivacy(_that.state,_that.why,_that.words);case BridgeEvent_AgentHandoff():
return agentHandoff(_that.device);case BridgeEvent_AgentChat():
return agentChat(_that.id,_that.from,_that.text,_that.at);case BridgeEvent_AgentChatAck():
return agentChatAck(_that.id);case BridgeEvent_AgentChatSeen():
return agentChatSeen(_that.id);case BridgeEvent_AgentChatTyping():
return agentChatTyping(_that.typing);case BridgeEvent_AgentDraw():
return agentDraw(_that.json);case BridgeEvent_AgentPeople():
return agentPeople(_that.json);case BridgeEvent_AgentPersonPointer():
return agentPersonPointer(_that.id,_that.x,_that.y,_that.shown);case BridgeEvent_AgentGoings():
return agentGoings(_that.json);case BridgeEvent_Microphone():
return microphone(_that.open);case BridgeEvent_MicrophoneFailed():
return microphoneFailed();case BridgeEvent_AgentClipboardImage():
return agentClipboardImage(_that.png);case BridgeEvent_AgentPrinted():
return agentPrinted(_that.name,_that.pages,_that.pdf);case BridgeEvent_AgentFilesCopied():
return agentFilesCopied(_that.files);case BridgeEvent_AgentControllerSeen():
return agentControllerSeen(_that.description);case BridgeEvent_AgentAbout():
return agentAbout(_that.osId,_that.osName,_that.osVersion,_that.kernel,_that.arch,_that.host,_that.desktop,_that.session,_that.gpu,_that.encoder,_that.files,_that.gamepads,_that.virtualDisplay,_that.chat,_that.chatLive,_that.gameMode,_that.blockInput,_that.lockOnDisconnect,_that.limits,_that.points,_that.draws,_that.drawsInPicture,_that.privacy,_that.privacyWhy,_that.privacyName,_that.viewers,_that.notes,_that.followsCursor,_that.followsFocus,_that.forwards,_that.pen,_that.penWhy,_that.recorded,_that.printing);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  connecting,TResult? Function()?  authenticating,TResult? Function( int width,  int height)?  connected,TResult? Function()?  firstFrame,TResult? Function( int width,  int height)?  resized,TResult? Function( String text)?  clipboard,TResult? Function( String? reason)?  disconnected,TResult? Function( String message)?  error,TResult? Function( int width,  int height,  int hotX,  int hotY,  Uint8List rgba)?  cursorShape,TResult? Function()?  cursorDefault,TResult? Function()?  cursorHidden,TResult? Function()?  bell,TResult? Function( List<BridgeMonitor> monitors)?  monitors,TResult? Function( String platform,  int? windowsBuild)?  serverPlatform,TResult? Function( String version)?  serverVersion,TResult? Function( bool encrypted,  bool verified)?  security,TResult? Function( String name)?  desktopName,TResult? Function( double fps,  int kbps,  int? rttMs,  String? codec,  double? decodeMs,  int width,  int height,  int? dropped,  int? gaps)?  stats,TResult? Function( bool supported)?  filesSupported,TResult? Function( List<BridgeRemoteFile> files)?  remoteFiles,TResult? Function( List<String> paths)?  remoteFilesHere,TResult? Function( bool ok)?  filesOffered,TResult? Function( BridgeTransfer progress)?  fileTransfer,TResult? Function( String sha256,  String subject,  String issuer,  String notAfter,  String? previous)?  certificate,TResult? Function( String state,  List<String> methods,  String code)?  agentAuth,TResult? Function( String sha256)?  agentTrusted,TResult? Function( String sdp)?  agentOffer,TResult? Function( String level,  int? rttMs,  int loss,  int kbps,  int fullKbps,  int fps,  int fullFps,  int? side,  String path)?  agentQuality,TResult? Function()?  agentReconnecting,TResult? Function( double x,  double y,  bool shown)?  agentPointer,TResult? Function( int? screen)?  agentVirtualDisplay,TResult? Function( int? cursor,  int? focus)?  agentFollow,TResult? Function( bool up)?  agentSignInScreen,TResult? Function( bool fromCard)?  agentPicturesOnCard,TResult? Function( String state,  String? why)?  agentInputBlock,TResult? Function( String state,  String? why,  String? words)?  agentPrivacy,TResult? Function( PlatformInt64 device)?  agentHandoff,TResult? Function( String id,  String from,  String text,  PlatformInt64 at)?  agentChat,TResult? Function( String id)?  agentChatAck,TResult? Function( String id)?  agentChatSeen,TResult? Function( bool typing)?  agentChatTyping,TResult? Function( String json)?  agentDraw,TResult? Function( String json)?  agentPeople,TResult? Function( int id,  double x,  double y,  bool shown)?  agentPersonPointer,TResult? Function( String json)?  agentGoings,TResult? Function( bool open)?  microphone,TResult? Function()?  microphoneFailed,TResult? Function( Uint8List png)?  agentClipboardImage,TResult? Function( String name,  int? pages,  Uint8List pdf)?  agentPrinted,TResult? Function( List<AgentCopiedFile> files)?  agentFilesCopied,TResult? Function( String description)?  agentControllerSeen,TResult? Function( String? osId,  String? osName,  String? osVersion,  String? kernel,  String? arch,  String? host,  String? desktop,  String? session,  String? gpu,  String? encoder,  bool files,  bool gamepads,  bool virtualDisplay,  bool chat,  bool chatLive,  bool gameMode,  bool blockInput,  bool? lockOnDisconnect,  List<String> limits,  bool points,  bool draws,  bool drawsInPicture,  bool privacy,  String? privacyWhy,  String? privacyName,  int viewers,  bool? notes,  bool? followsCursor,  bool? followsFocus,  String? forwards,  bool? pen,  String? penWhy,  bool? recorded,  String? printing)?  agentAbout,}) {final _that = this;
switch (_that) {
case BridgeEvent_Connecting() when connecting != null:
return connecting();case BridgeEvent_Authenticating() when authenticating != null:
return authenticating();case BridgeEvent_Connected() when connected != null:
return connected(_that.width,_that.height);case BridgeEvent_FirstFrame() when firstFrame != null:
return firstFrame();case BridgeEvent_Resized() when resized != null:
return resized(_that.width,_that.height);case BridgeEvent_Clipboard() when clipboard != null:
return clipboard(_that.text);case BridgeEvent_Disconnected() when disconnected != null:
return disconnected(_that.reason);case BridgeEvent_Error() when error != null:
return error(_that.message);case BridgeEvent_CursorShape() when cursorShape != null:
return cursorShape(_that.width,_that.height,_that.hotX,_that.hotY,_that.rgba);case BridgeEvent_CursorDefault() when cursorDefault != null:
return cursorDefault();case BridgeEvent_CursorHidden() when cursorHidden != null:
return cursorHidden();case BridgeEvent_Bell() when bell != null:
return bell();case BridgeEvent_Monitors() when monitors != null:
return monitors(_that.monitors);case BridgeEvent_ServerPlatform() when serverPlatform != null:
return serverPlatform(_that.platform,_that.windowsBuild);case BridgeEvent_ServerVersion() when serverVersion != null:
return serverVersion(_that.version);case BridgeEvent_Security() when security != null:
return security(_that.encrypted,_that.verified);case BridgeEvent_DesktopName() when desktopName != null:
return desktopName(_that.name);case BridgeEvent_Stats() when stats != null:
return stats(_that.fps,_that.kbps,_that.rttMs,_that.codec,_that.decodeMs,_that.width,_that.height,_that.dropped,_that.gaps);case BridgeEvent_FilesSupported() when filesSupported != null:
return filesSupported(_that.supported);case BridgeEvent_RemoteFiles() when remoteFiles != null:
return remoteFiles(_that.files);case BridgeEvent_RemoteFilesHere() when remoteFilesHere != null:
return remoteFilesHere(_that.paths);case BridgeEvent_FilesOffered() when filesOffered != null:
return filesOffered(_that.ok);case BridgeEvent_FileTransfer() when fileTransfer != null:
return fileTransfer(_that.progress);case BridgeEvent_Certificate() when certificate != null:
return certificate(_that.sha256,_that.subject,_that.issuer,_that.notAfter,_that.previous);case BridgeEvent_AgentAuth() when agentAuth != null:
return agentAuth(_that.state,_that.methods,_that.code);case BridgeEvent_AgentTrusted() when agentTrusted != null:
return agentTrusted(_that.sha256);case BridgeEvent_AgentOffer() when agentOffer != null:
return agentOffer(_that.sdp);case BridgeEvent_AgentQuality() when agentQuality != null:
return agentQuality(_that.level,_that.rttMs,_that.loss,_that.kbps,_that.fullKbps,_that.fps,_that.fullFps,_that.side,_that.path);case BridgeEvent_AgentReconnecting() when agentReconnecting != null:
return agentReconnecting();case BridgeEvent_AgentPointer() when agentPointer != null:
return agentPointer(_that.x,_that.y,_that.shown);case BridgeEvent_AgentVirtualDisplay() when agentVirtualDisplay != null:
return agentVirtualDisplay(_that.screen);case BridgeEvent_AgentFollow() when agentFollow != null:
return agentFollow(_that.cursor,_that.focus);case BridgeEvent_AgentSignInScreen() when agentSignInScreen != null:
return agentSignInScreen(_that.up);case BridgeEvent_AgentPicturesOnCard() when agentPicturesOnCard != null:
return agentPicturesOnCard(_that.fromCard);case BridgeEvent_AgentInputBlock() when agentInputBlock != null:
return agentInputBlock(_that.state,_that.why);case BridgeEvent_AgentPrivacy() when agentPrivacy != null:
return agentPrivacy(_that.state,_that.why,_that.words);case BridgeEvent_AgentHandoff() when agentHandoff != null:
return agentHandoff(_that.device);case BridgeEvent_AgentChat() when agentChat != null:
return agentChat(_that.id,_that.from,_that.text,_that.at);case BridgeEvent_AgentChatAck() when agentChatAck != null:
return agentChatAck(_that.id);case BridgeEvent_AgentChatSeen() when agentChatSeen != null:
return agentChatSeen(_that.id);case BridgeEvent_AgentChatTyping() when agentChatTyping != null:
return agentChatTyping(_that.typing);case BridgeEvent_AgentDraw() when agentDraw != null:
return agentDraw(_that.json);case BridgeEvent_AgentPeople() when agentPeople != null:
return agentPeople(_that.json);case BridgeEvent_AgentPersonPointer() when agentPersonPointer != null:
return agentPersonPointer(_that.id,_that.x,_that.y,_that.shown);case BridgeEvent_AgentGoings() when agentGoings != null:
return agentGoings(_that.json);case BridgeEvent_Microphone() when microphone != null:
return microphone(_that.open);case BridgeEvent_MicrophoneFailed() when microphoneFailed != null:
return microphoneFailed();case BridgeEvent_AgentClipboardImage() when agentClipboardImage != null:
return agentClipboardImage(_that.png);case BridgeEvent_AgentPrinted() when agentPrinted != null:
return agentPrinted(_that.name,_that.pages,_that.pdf);case BridgeEvent_AgentFilesCopied() when agentFilesCopied != null:
return agentFilesCopied(_that.files);case BridgeEvent_AgentControllerSeen() when agentControllerSeen != null:
return agentControllerSeen(_that.description);case BridgeEvent_AgentAbout() when agentAbout != null:
return agentAbout(_that.osId,_that.osName,_that.osVersion,_that.kernel,_that.arch,_that.host,_that.desktop,_that.session,_that.gpu,_that.encoder,_that.files,_that.gamepads,_that.virtualDisplay,_that.chat,_that.chatLive,_that.gameMode,_that.blockInput,_that.lockOnDisconnect,_that.limits,_that.points,_that.draws,_that.drawsInPicture,_that.privacy,_that.privacyWhy,_that.privacyName,_that.viewers,_that.notes,_that.followsCursor,_that.followsFocus,_that.forwards,_that.pen,_that.penWhy,_that.recorded,_that.printing);case _:
  return null;

}
}

}

/// @nodoc


class BridgeEvent_Connecting extends BridgeEvent {
  const BridgeEvent_Connecting(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Connecting);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.connecting()';
}


}




/// @nodoc


class BridgeEvent_Authenticating extends BridgeEvent {
  const BridgeEvent_Authenticating(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Authenticating);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.authenticating()';
}


}




/// @nodoc


class BridgeEvent_Connected extends BridgeEvent {
  const BridgeEvent_Connected({required this.width, required this.height}): super._();
  

 final  int width;
 final  int height;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ConnectedCopyWith<BridgeEvent_Connected> get copyWith => _$BridgeEvent_ConnectedCopyWithImpl<BridgeEvent_Connected>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Connected&&(identical(other.width, width) || other.width == width)&&(identical(other.height, height) || other.height == height));
}


@override
int get hashCode {
    return Object.hash(runtimeType,width,height);
}

@override
String toString() {
    return 'BridgeEvent.connected(width: $width, height: $height)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ConnectedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ConnectedCopyWith(BridgeEvent_Connected value, $Res Function(BridgeEvent_Connected) _then) = _$BridgeEvent_ConnectedCopyWithImpl;
@useResult
$Res call({
 int width, int height
});




}
/// @nodoc
class _$BridgeEvent_ConnectedCopyWithImpl<$Res>
    implements $BridgeEvent_ConnectedCopyWith<$Res> {
  _$BridgeEvent_ConnectedCopyWithImpl(this._self, this._then);

  final BridgeEvent_Connected _self;
  final $Res Function(BridgeEvent_Connected) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? width = null,Object? height = null,}) {
  return _then(BridgeEvent_Connected(
width: null == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int,height: null == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class BridgeEvent_FirstFrame extends BridgeEvent {
  const BridgeEvent_FirstFrame(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_FirstFrame);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.firstFrame()';
}


}




/// @nodoc


class BridgeEvent_Resized extends BridgeEvent {
  const BridgeEvent_Resized({required this.width, required this.height}): super._();
  

 final  int width;
 final  int height;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ResizedCopyWith<BridgeEvent_Resized> get copyWith => _$BridgeEvent_ResizedCopyWithImpl<BridgeEvent_Resized>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Resized&&(identical(other.width, width) || other.width == width)&&(identical(other.height, height) || other.height == height));
}


@override
int get hashCode {
    return Object.hash(runtimeType,width,height);
}

@override
String toString() {
    return 'BridgeEvent.resized(width: $width, height: $height)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ResizedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ResizedCopyWith(BridgeEvent_Resized value, $Res Function(BridgeEvent_Resized) _then) = _$BridgeEvent_ResizedCopyWithImpl;
@useResult
$Res call({
 int width, int height
});




}
/// @nodoc
class _$BridgeEvent_ResizedCopyWithImpl<$Res>
    implements $BridgeEvent_ResizedCopyWith<$Res> {
  _$BridgeEvent_ResizedCopyWithImpl(this._self, this._then);

  final BridgeEvent_Resized _self;
  final $Res Function(BridgeEvent_Resized) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? width = null,Object? height = null,}) {
  return _then(BridgeEvent_Resized(
width: null == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int,height: null == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class BridgeEvent_Clipboard extends BridgeEvent {
  const BridgeEvent_Clipboard({required this.text}): super._();
  

 final  String text;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ClipboardCopyWith<BridgeEvent_Clipboard> get copyWith => _$BridgeEvent_ClipboardCopyWithImpl<BridgeEvent_Clipboard>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Clipboard&&(identical(other.text, text) || other.text == text));
}


@override
int get hashCode {
    return Object.hash(runtimeType,text);
}

@override
String toString() {
    return 'BridgeEvent.clipboard(text: $text)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ClipboardCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ClipboardCopyWith(BridgeEvent_Clipboard value, $Res Function(BridgeEvent_Clipboard) _then) = _$BridgeEvent_ClipboardCopyWithImpl;
@useResult
$Res call({
 String text
});




}
/// @nodoc
class _$BridgeEvent_ClipboardCopyWithImpl<$Res>
    implements $BridgeEvent_ClipboardCopyWith<$Res> {
  _$BridgeEvent_ClipboardCopyWithImpl(this._self, this._then);

  final BridgeEvent_Clipboard _self;
  final $Res Function(BridgeEvent_Clipboard) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? text = null,}) {
  return _then(BridgeEvent_Clipboard(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_Disconnected extends BridgeEvent {
  const BridgeEvent_Disconnected({this.reason}): super._();
  

 final  String? reason;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_DisconnectedCopyWith<BridgeEvent_Disconnected> get copyWith => _$BridgeEvent_DisconnectedCopyWithImpl<BridgeEvent_Disconnected>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Disconnected&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode {
    return Object.hash(runtimeType,reason);
}

@override
String toString() {
    return 'BridgeEvent.disconnected(reason: $reason)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_DisconnectedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_DisconnectedCopyWith(BridgeEvent_Disconnected value, $Res Function(BridgeEvent_Disconnected) _then) = _$BridgeEvent_DisconnectedCopyWithImpl;
@useResult
$Res call({
 String? reason
});




}
/// @nodoc
class _$BridgeEvent_DisconnectedCopyWithImpl<$Res>
    implements $BridgeEvent_DisconnectedCopyWith<$Res> {
  _$BridgeEvent_DisconnectedCopyWithImpl(this._self, this._then);

  final BridgeEvent_Disconnected _self;
  final $Res Function(BridgeEvent_Disconnected) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? reason = freezed,}) {
  return _then(BridgeEvent_Disconnected(
reason: freezed == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class BridgeEvent_Error extends BridgeEvent {
  const BridgeEvent_Error({required this.message}): super._();
  

 final  String message;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ErrorCopyWith<BridgeEvent_Error> get copyWith => _$BridgeEvent_ErrorCopyWithImpl<BridgeEvent_Error>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Error&&(identical(other.message, message) || other.message == message));
}


@override
int get hashCode {
    return Object.hash(runtimeType,message);
}

@override
String toString() {
    return 'BridgeEvent.error(message: $message)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ErrorCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ErrorCopyWith(BridgeEvent_Error value, $Res Function(BridgeEvent_Error) _then) = _$BridgeEvent_ErrorCopyWithImpl;
@useResult
$Res call({
 String message
});




}
/// @nodoc
class _$BridgeEvent_ErrorCopyWithImpl<$Res>
    implements $BridgeEvent_ErrorCopyWith<$Res> {
  _$BridgeEvent_ErrorCopyWithImpl(this._self, this._then);

  final BridgeEvent_Error _self;
  final $Res Function(BridgeEvent_Error) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? message = null,}) {
  return _then(BridgeEvent_Error(
message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_CursorShape extends BridgeEvent {
  const BridgeEvent_CursorShape({required this.width, required this.height, required this.hotX, required this.hotY, required this.rgba}): super._();
  

 final  int width;
 final  int height;
 final  int hotX;
 final  int hotY;
 final  Uint8List rgba;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_CursorShapeCopyWith<BridgeEvent_CursorShape> get copyWith => _$BridgeEvent_CursorShapeCopyWithImpl<BridgeEvent_CursorShape>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_CursorShape&&(identical(other.width, width) || other.width == width)&&(identical(other.height, height) || other.height == height)&&(identical(other.hotX, hotX) || other.hotX == hotX)&&(identical(other.hotY, hotY) || other.hotY == hotY)&&const DeepCollectionEquality().equals(other.rgba, rgba));
}


@override
int get hashCode {
    return Object.hash(runtimeType,width,height,hotX,hotY,const DeepCollectionEquality().hash(rgba));
}

@override
String toString() {
    return 'BridgeEvent.cursorShape(width: $width, height: $height, hotX: $hotX, hotY: $hotY, rgba: $rgba)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_CursorShapeCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_CursorShapeCopyWith(BridgeEvent_CursorShape value, $Res Function(BridgeEvent_CursorShape) _then) = _$BridgeEvent_CursorShapeCopyWithImpl;
@useResult
$Res call({
 int width, int height, int hotX, int hotY, Uint8List rgba
});




}
/// @nodoc
class _$BridgeEvent_CursorShapeCopyWithImpl<$Res>
    implements $BridgeEvent_CursorShapeCopyWith<$Res> {
  _$BridgeEvent_CursorShapeCopyWithImpl(this._self, this._then);

  final BridgeEvent_CursorShape _self;
  final $Res Function(BridgeEvent_CursorShape) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? width = null,Object? height = null,Object? hotX = null,Object? hotY = null,Object? rgba = null,}) {
  return _then(BridgeEvent_CursorShape(
width: null == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int,height: null == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int,hotX: null == hotX ? _self.hotX : hotX // ignore: cast_nullable_to_non_nullable
as int,hotY: null == hotY ? _self.hotY : hotY // ignore: cast_nullable_to_non_nullable
as int,rgba: null == rgba ? _self.rgba : rgba // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class BridgeEvent_CursorDefault extends BridgeEvent {
  const BridgeEvent_CursorDefault(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_CursorDefault);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.cursorDefault()';
}


}




/// @nodoc


class BridgeEvent_CursorHidden extends BridgeEvent {
  const BridgeEvent_CursorHidden(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_CursorHidden);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.cursorHidden()';
}


}




/// @nodoc


class BridgeEvent_Bell extends BridgeEvent {
  const BridgeEvent_Bell(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Bell);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.bell()';
}


}




/// @nodoc


class BridgeEvent_Monitors extends BridgeEvent {
  const BridgeEvent_Monitors({required  List<BridgeMonitor> monitors}): _monitors = monitors,super._();
  

 final  List<BridgeMonitor> _monitors;
 List<BridgeMonitor> get monitors {
  if (_monitors is EqualUnmodifiableListView) return _monitors;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_monitors);
}


/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_MonitorsCopyWith<BridgeEvent_Monitors> get copyWith => _$BridgeEvent_MonitorsCopyWithImpl<BridgeEvent_Monitors>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Monitors&&const DeepCollectionEquality().equals(other.monitors, _monitors));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_monitors));
}

@override
String toString() {
    return 'BridgeEvent.monitors(monitors: $monitors)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_MonitorsCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_MonitorsCopyWith(BridgeEvent_Monitors value, $Res Function(BridgeEvent_Monitors) _then) = _$BridgeEvent_MonitorsCopyWithImpl;
@useResult
$Res call({
 List<BridgeMonitor> monitors
});




}
/// @nodoc
class _$BridgeEvent_MonitorsCopyWithImpl<$Res>
    implements $BridgeEvent_MonitorsCopyWith<$Res> {
  _$BridgeEvent_MonitorsCopyWithImpl(this._self, this._then);

  final BridgeEvent_Monitors _self;
  final $Res Function(BridgeEvent_Monitors) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? monitors = null,}) {
  return _then(BridgeEvent_Monitors(
monitors: null == monitors ? _self._monitors : monitors // ignore: cast_nullable_to_non_nullable
as List<BridgeMonitor>,
  ));
}


}

/// @nodoc


class BridgeEvent_ServerPlatform extends BridgeEvent {
  const BridgeEvent_ServerPlatform({required this.platform, this.windowsBuild}): super._();
  

 final  String platform;
/// The Windows build, from the NTLM challenge, when there was one.
 final  int? windowsBuild;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ServerPlatformCopyWith<BridgeEvent_ServerPlatform> get copyWith => _$BridgeEvent_ServerPlatformCopyWithImpl<BridgeEvent_ServerPlatform>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_ServerPlatform&&(identical(other.platform, platform) || other.platform == platform)&&(identical(other.windowsBuild, windowsBuild) || other.windowsBuild == windowsBuild));
}


@override
int get hashCode {
    return Object.hash(runtimeType,platform,windowsBuild);
}

@override
String toString() {
    return 'BridgeEvent.serverPlatform(platform: $platform, windowsBuild: $windowsBuild)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ServerPlatformCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ServerPlatformCopyWith(BridgeEvent_ServerPlatform value, $Res Function(BridgeEvent_ServerPlatform) _then) = _$BridgeEvent_ServerPlatformCopyWithImpl;
@useResult
$Res call({
 String platform, int? windowsBuild
});




}
/// @nodoc
class _$BridgeEvent_ServerPlatformCopyWithImpl<$Res>
    implements $BridgeEvent_ServerPlatformCopyWith<$Res> {
  _$BridgeEvent_ServerPlatformCopyWithImpl(this._self, this._then);

  final BridgeEvent_ServerPlatform _self;
  final $Res Function(BridgeEvent_ServerPlatform) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? platform = null,Object? windowsBuild = freezed,}) {
  return _then(BridgeEvent_ServerPlatform(
platform: null == platform ? _self.platform : platform // ignore: cast_nullable_to_non_nullable
as String,windowsBuild: freezed == windowsBuild ? _self.windowsBuild : windowsBuild // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class BridgeEvent_ServerVersion extends BridgeEvent {
  const BridgeEvent_ServerVersion({required this.version}): super._();
  

 final  String version;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_ServerVersionCopyWith<BridgeEvent_ServerVersion> get copyWith => _$BridgeEvent_ServerVersionCopyWithImpl<BridgeEvent_ServerVersion>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_ServerVersion&&(identical(other.version, version) || other.version == version));
}


@override
int get hashCode {
    return Object.hash(runtimeType,version);
}

@override
String toString() {
    return 'BridgeEvent.serverVersion(version: $version)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_ServerVersionCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_ServerVersionCopyWith(BridgeEvent_ServerVersion value, $Res Function(BridgeEvent_ServerVersion) _then) = _$BridgeEvent_ServerVersionCopyWithImpl;
@useResult
$Res call({
 String version
});




}
/// @nodoc
class _$BridgeEvent_ServerVersionCopyWithImpl<$Res>
    implements $BridgeEvent_ServerVersionCopyWith<$Res> {
  _$BridgeEvent_ServerVersionCopyWithImpl(this._self, this._then);

  final BridgeEvent_ServerVersion _self;
  final $Res Function(BridgeEvent_ServerVersion) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? version = null,}) {
  return _then(BridgeEvent_ServerVersion(
version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_Security extends BridgeEvent {
  const BridgeEvent_Security({required this.encrypted, required this.verified}): super._();
  

 final  bool encrypted;
 final  bool verified;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_SecurityCopyWith<BridgeEvent_Security> get copyWith => _$BridgeEvent_SecurityCopyWithImpl<BridgeEvent_Security>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Security&&(identical(other.encrypted, encrypted) || other.encrypted == encrypted)&&(identical(other.verified, verified) || other.verified == verified));
}


@override
int get hashCode {
    return Object.hash(runtimeType,encrypted,verified);
}

@override
String toString() {
    return 'BridgeEvent.security(encrypted: $encrypted, verified: $verified)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_SecurityCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_SecurityCopyWith(BridgeEvent_Security value, $Res Function(BridgeEvent_Security) _then) = _$BridgeEvent_SecurityCopyWithImpl;
@useResult
$Res call({
 bool encrypted, bool verified
});




}
/// @nodoc
class _$BridgeEvent_SecurityCopyWithImpl<$Res>
    implements $BridgeEvent_SecurityCopyWith<$Res> {
  _$BridgeEvent_SecurityCopyWithImpl(this._self, this._then);

  final BridgeEvent_Security _self;
  final $Res Function(BridgeEvent_Security) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? encrypted = null,Object? verified = null,}) {
  return _then(BridgeEvent_Security(
encrypted: null == encrypted ? _self.encrypted : encrypted // ignore: cast_nullable_to_non_nullable
as bool,verified: null == verified ? _self.verified : verified // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_DesktopName extends BridgeEvent {
  const BridgeEvent_DesktopName({required this.name}): super._();
  

 final  String name;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_DesktopNameCopyWith<BridgeEvent_DesktopName> get copyWith => _$BridgeEvent_DesktopNameCopyWithImpl<BridgeEvent_DesktopName>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_DesktopName&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name);
}

@override
String toString() {
    return 'BridgeEvent.desktopName(name: $name)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_DesktopNameCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_DesktopNameCopyWith(BridgeEvent_DesktopName value, $Res Function(BridgeEvent_DesktopName) _then) = _$BridgeEvent_DesktopNameCopyWithImpl;
@useResult
$Res call({
 String name
});




}
/// @nodoc
class _$BridgeEvent_DesktopNameCopyWithImpl<$Res>
    implements $BridgeEvent_DesktopNameCopyWith<$Res> {
  _$BridgeEvent_DesktopNameCopyWithImpl(this._self, this._then);

  final BridgeEvent_DesktopName _self;
  final $Res Function(BridgeEvent_DesktopName) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,}) {
  return _then(BridgeEvent_DesktopName(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_Stats extends BridgeEvent {
  const BridgeEvent_Stats({required this.fps, required this.kbps, this.rttMs, this.codec, this.decodeMs, required this.width, required this.height, this.dropped, this.gaps}): super._();
  

 final  double fps;
 final  int kbps;
 final  int? rttMs;
 final  String? codec;
/// Agent sessions: how long a picture took to decode, in ms.
 final  double? decodeMs;
 final  int width;
 final  int height;
/// Agent sessions: pictures skipped in the last second because the
/// decoder was behind, and gaps (lost packets) in what arrived.
 final  int? dropped;
 final  int? gaps;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_StatsCopyWith<BridgeEvent_Stats> get copyWith => _$BridgeEvent_StatsCopyWithImpl<BridgeEvent_Stats>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Stats&&(identical(other.fps, fps) || other.fps == fps)&&(identical(other.kbps, kbps) || other.kbps == kbps)&&(identical(other.rttMs, rttMs) || other.rttMs == rttMs)&&(identical(other.codec, codec) || other.codec == codec)&&(identical(other.decodeMs, decodeMs) || other.decodeMs == decodeMs)&&(identical(other.width, width) || other.width == width)&&(identical(other.height, height) || other.height == height)&&(identical(other.dropped, dropped) || other.dropped == dropped)&&(identical(other.gaps, gaps) || other.gaps == gaps));
}


@override
int get hashCode {
    return Object.hash(runtimeType,fps,kbps,rttMs,codec,decodeMs,width,height,dropped,gaps);
}

@override
String toString() {
    return 'BridgeEvent.stats(fps: $fps, kbps: $kbps, rttMs: $rttMs, codec: $codec, decodeMs: $decodeMs, width: $width, height: $height, dropped: $dropped, gaps: $gaps)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_StatsCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_StatsCopyWith(BridgeEvent_Stats value, $Res Function(BridgeEvent_Stats) _then) = _$BridgeEvent_StatsCopyWithImpl;
@useResult
$Res call({
 double fps, int kbps, int? rttMs, String? codec, double? decodeMs, int width, int height, int? dropped, int? gaps
});




}
/// @nodoc
class _$BridgeEvent_StatsCopyWithImpl<$Res>
    implements $BridgeEvent_StatsCopyWith<$Res> {
  _$BridgeEvent_StatsCopyWithImpl(this._self, this._then);

  final BridgeEvent_Stats _self;
  final $Res Function(BridgeEvent_Stats) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? fps = null,Object? kbps = null,Object? rttMs = freezed,Object? codec = freezed,Object? decodeMs = freezed,Object? width = null,Object? height = null,Object? dropped = freezed,Object? gaps = freezed,}) {
  return _then(BridgeEvent_Stats(
fps: null == fps ? _self.fps : fps // ignore: cast_nullable_to_non_nullable
as double,kbps: null == kbps ? _self.kbps : kbps // ignore: cast_nullable_to_non_nullable
as int,rttMs: freezed == rttMs ? _self.rttMs : rttMs // ignore: cast_nullable_to_non_nullable
as int?,codec: freezed == codec ? _self.codec : codec // ignore: cast_nullable_to_non_nullable
as String?,decodeMs: freezed == decodeMs ? _self.decodeMs : decodeMs // ignore: cast_nullable_to_non_nullable
as double?,width: null == width ? _self.width : width // ignore: cast_nullable_to_non_nullable
as int,height: null == height ? _self.height : height // ignore: cast_nullable_to_non_nullable
as int,dropped: freezed == dropped ? _self.dropped : dropped // ignore: cast_nullable_to_non_nullable
as int?,gaps: freezed == gaps ? _self.gaps : gaps // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class BridgeEvent_FilesSupported extends BridgeEvent {
  const BridgeEvent_FilesSupported({required this.supported}): super._();
  

 final  bool supported;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_FilesSupportedCopyWith<BridgeEvent_FilesSupported> get copyWith => _$BridgeEvent_FilesSupportedCopyWithImpl<BridgeEvent_FilesSupported>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_FilesSupported&&(identical(other.supported, supported) || other.supported == supported));
}


@override
int get hashCode {
    return Object.hash(runtimeType,supported);
}

@override
String toString() {
    return 'BridgeEvent.filesSupported(supported: $supported)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_FilesSupportedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_FilesSupportedCopyWith(BridgeEvent_FilesSupported value, $Res Function(BridgeEvent_FilesSupported) _then) = _$BridgeEvent_FilesSupportedCopyWithImpl;
@useResult
$Res call({
 bool supported
});




}
/// @nodoc
class _$BridgeEvent_FilesSupportedCopyWithImpl<$Res>
    implements $BridgeEvent_FilesSupportedCopyWith<$Res> {
  _$BridgeEvent_FilesSupportedCopyWithImpl(this._self, this._then);

  final BridgeEvent_FilesSupported _self;
  final $Res Function(BridgeEvent_FilesSupported) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? supported = null,}) {
  return _then(BridgeEvent_FilesSupported(
supported: null == supported ? _self.supported : supported // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_RemoteFiles extends BridgeEvent {
  const BridgeEvent_RemoteFiles({required  List<BridgeRemoteFile> files}): _files = files,super._();
  

 final  List<BridgeRemoteFile> _files;
 List<BridgeRemoteFile> get files {
  if (_files is EqualUnmodifiableListView) return _files;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_files);
}


/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_RemoteFilesCopyWith<BridgeEvent_RemoteFiles> get copyWith => _$BridgeEvent_RemoteFilesCopyWithImpl<BridgeEvent_RemoteFiles>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_RemoteFiles&&const DeepCollectionEquality().equals(other.files, _files));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_files));
}

@override
String toString() {
    return 'BridgeEvent.remoteFiles(files: $files)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_RemoteFilesCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_RemoteFilesCopyWith(BridgeEvent_RemoteFiles value, $Res Function(BridgeEvent_RemoteFiles) _then) = _$BridgeEvent_RemoteFilesCopyWithImpl;
@useResult
$Res call({
 List<BridgeRemoteFile> files
});




}
/// @nodoc
class _$BridgeEvent_RemoteFilesCopyWithImpl<$Res>
    implements $BridgeEvent_RemoteFilesCopyWith<$Res> {
  _$BridgeEvent_RemoteFilesCopyWithImpl(this._self, this._then);

  final BridgeEvent_RemoteFiles _self;
  final $Res Function(BridgeEvent_RemoteFiles) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? files = null,}) {
  return _then(BridgeEvent_RemoteFiles(
files: null == files ? _self._files : files // ignore: cast_nullable_to_non_nullable
as List<BridgeRemoteFile>,
  ));
}


}

/// @nodoc


class BridgeEvent_RemoteFilesHere extends BridgeEvent {
  const BridgeEvent_RemoteFilesHere({required  List<String> paths}): _paths = paths,super._();
  

 final  List<String> _paths;
 List<String> get paths {
  if (_paths is EqualUnmodifiableListView) return _paths;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_paths);
}


/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_RemoteFilesHereCopyWith<BridgeEvent_RemoteFilesHere> get copyWith => _$BridgeEvent_RemoteFilesHereCopyWithImpl<BridgeEvent_RemoteFilesHere>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_RemoteFilesHere&&const DeepCollectionEquality().equals(other.paths, _paths));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_paths));
}

@override
String toString() {
    return 'BridgeEvent.remoteFilesHere(paths: $paths)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_RemoteFilesHereCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_RemoteFilesHereCopyWith(BridgeEvent_RemoteFilesHere value, $Res Function(BridgeEvent_RemoteFilesHere) _then) = _$BridgeEvent_RemoteFilesHereCopyWithImpl;
@useResult
$Res call({
 List<String> paths
});




}
/// @nodoc
class _$BridgeEvent_RemoteFilesHereCopyWithImpl<$Res>
    implements $BridgeEvent_RemoteFilesHereCopyWith<$Res> {
  _$BridgeEvent_RemoteFilesHereCopyWithImpl(this._self, this._then);

  final BridgeEvent_RemoteFilesHere _self;
  final $Res Function(BridgeEvent_RemoteFilesHere) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? paths = null,}) {
  return _then(BridgeEvent_RemoteFilesHere(
paths: null == paths ? _self._paths : paths // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}


}

/// @nodoc


class BridgeEvent_FilesOffered extends BridgeEvent {
  const BridgeEvent_FilesOffered({required this.ok}): super._();
  

 final  bool ok;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_FilesOfferedCopyWith<BridgeEvent_FilesOffered> get copyWith => _$BridgeEvent_FilesOfferedCopyWithImpl<BridgeEvent_FilesOffered>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_FilesOffered&&(identical(other.ok, ok) || other.ok == ok));
}


@override
int get hashCode {
    return Object.hash(runtimeType,ok);
}

@override
String toString() {
    return 'BridgeEvent.filesOffered(ok: $ok)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_FilesOfferedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_FilesOfferedCopyWith(BridgeEvent_FilesOffered value, $Res Function(BridgeEvent_FilesOffered) _then) = _$BridgeEvent_FilesOfferedCopyWithImpl;
@useResult
$Res call({
 bool ok
});




}
/// @nodoc
class _$BridgeEvent_FilesOfferedCopyWithImpl<$Res>
    implements $BridgeEvent_FilesOfferedCopyWith<$Res> {
  _$BridgeEvent_FilesOfferedCopyWithImpl(this._self, this._then);

  final BridgeEvent_FilesOffered _self;
  final $Res Function(BridgeEvent_FilesOffered) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? ok = null,}) {
  return _then(BridgeEvent_FilesOffered(
ok: null == ok ? _self.ok : ok // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_FileTransfer extends BridgeEvent {
  const BridgeEvent_FileTransfer({required this.progress}): super._();
  

 final  BridgeTransfer progress;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_FileTransferCopyWith<BridgeEvent_FileTransfer> get copyWith => _$BridgeEvent_FileTransferCopyWithImpl<BridgeEvent_FileTransfer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_FileTransfer&&(identical(other.progress, progress) || other.progress == progress));
}


@override
int get hashCode {
    return Object.hash(runtimeType,progress);
}

@override
String toString() {
    return 'BridgeEvent.fileTransfer(progress: $progress)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_FileTransferCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_FileTransferCopyWith(BridgeEvent_FileTransfer value, $Res Function(BridgeEvent_FileTransfer) _then) = _$BridgeEvent_FileTransferCopyWithImpl;
@useResult
$Res call({
 BridgeTransfer progress
});




}
/// @nodoc
class _$BridgeEvent_FileTransferCopyWithImpl<$Res>
    implements $BridgeEvent_FileTransferCopyWith<$Res> {
  _$BridgeEvent_FileTransferCopyWithImpl(this._self, this._then);

  final BridgeEvent_FileTransfer _self;
  final $Res Function(BridgeEvent_FileTransfer) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? progress = null,}) {
  return _then(BridgeEvent_FileTransfer(
progress: null == progress ? _self.progress : progress // ignore: cast_nullable_to_non_nullable
as BridgeTransfer,
  ));
}


}

/// @nodoc


class BridgeEvent_Certificate extends BridgeEvent {
  const BridgeEvent_Certificate({required this.sha256, required this.subject, required this.issuer, required this.notAfter, this.previous}): super._();
  

 final  String sha256;
 final  String subject;
 final  String issuer;
 final  String notAfter;
/// What was pinned before; `None` on first contact.
 final  String? previous;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_CertificateCopyWith<BridgeEvent_Certificate> get copyWith => _$BridgeEvent_CertificateCopyWithImpl<BridgeEvent_Certificate>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Certificate&&(identical(other.sha256, sha256) || other.sha256 == sha256)&&(identical(other.subject, subject) || other.subject == subject)&&(identical(other.issuer, issuer) || other.issuer == issuer)&&(identical(other.notAfter, notAfter) || other.notAfter == notAfter)&&(identical(other.previous, previous) || other.previous == previous));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sha256,subject,issuer,notAfter,previous);
}

@override
String toString() {
    return 'BridgeEvent.certificate(sha256: $sha256, subject: $subject, issuer: $issuer, notAfter: $notAfter, previous: $previous)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_CertificateCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_CertificateCopyWith(BridgeEvent_Certificate value, $Res Function(BridgeEvent_Certificate) _then) = _$BridgeEvent_CertificateCopyWithImpl;
@useResult
$Res call({
 String sha256, String subject, String issuer, String notAfter, String? previous
});




}
/// @nodoc
class _$BridgeEvent_CertificateCopyWithImpl<$Res>
    implements $BridgeEvent_CertificateCopyWith<$Res> {
  _$BridgeEvent_CertificateCopyWithImpl(this._self, this._then);

  final BridgeEvent_Certificate _self;
  final $Res Function(BridgeEvent_Certificate) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sha256 = null,Object? subject = null,Object? issuer = null,Object? notAfter = null,Object? previous = freezed,}) {
  return _then(BridgeEvent_Certificate(
sha256: null == sha256 ? _self.sha256 : sha256 // ignore: cast_nullable_to_non_nullable
as String,subject: null == subject ? _self.subject : subject // ignore: cast_nullable_to_non_nullable
as String,issuer: null == issuer ? _self.issuer : issuer // ignore: cast_nullable_to_non_nullable
as String,notAfter: null == notAfter ? _self.notAfter : notAfter // ignore: cast_nullable_to_non_nullable
as String,previous: freezed == previous ? _self.previous : previous // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentAuth extends BridgeEvent {
  const BridgeEvent_AgentAuth({required this.state, required  List<String> methods, required this.code}): _methods = methods,super._();
  

 final  String state;
 final  List<String> _methods;
 List<String> get methods {
  if (_methods is EqualUnmodifiableListView) return _methods;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_methods);
}

 final  String code;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentAuthCopyWith<BridgeEvent_AgentAuth> get copyWith => _$BridgeEvent_AgentAuthCopyWithImpl<BridgeEvent_AgentAuth>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentAuth&&(identical(other.state, state) || other.state == state)&&const DeepCollectionEquality().equals(other.methods, _methods)&&(identical(other.code, code) || other.code == code));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state,const DeepCollectionEquality().hash(_methods),code);
}

@override
String toString() {
    return 'BridgeEvent.agentAuth(state: $state, methods: $methods, code: $code)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentAuthCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentAuthCopyWith(BridgeEvent_AgentAuth value, $Res Function(BridgeEvent_AgentAuth) _then) = _$BridgeEvent_AgentAuthCopyWithImpl;
@useResult
$Res call({
 String state, List<String> methods, String code
});




}
/// @nodoc
class _$BridgeEvent_AgentAuthCopyWithImpl<$Res>
    implements $BridgeEvent_AgentAuthCopyWith<$Res> {
  _$BridgeEvent_AgentAuthCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentAuth _self;
  final $Res Function(BridgeEvent_AgentAuth) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,Object? methods = null,Object? code = null,}) {
  return _then(BridgeEvent_AgentAuth(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as String,methods: null == methods ? _self._methods : methods // ignore: cast_nullable_to_non_nullable
as List<String>,code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentTrusted extends BridgeEvent {
  const BridgeEvent_AgentTrusted({required this.sha256}): super._();
  

 final  String sha256;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentTrustedCopyWith<BridgeEvent_AgentTrusted> get copyWith => _$BridgeEvent_AgentTrustedCopyWithImpl<BridgeEvent_AgentTrusted>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentTrusted&&(identical(other.sha256, sha256) || other.sha256 == sha256));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sha256);
}

@override
String toString() {
    return 'BridgeEvent.agentTrusted(sha256: $sha256)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentTrustedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentTrustedCopyWith(BridgeEvent_AgentTrusted value, $Res Function(BridgeEvent_AgentTrusted) _then) = _$BridgeEvent_AgentTrustedCopyWithImpl;
@useResult
$Res call({
 String sha256
});




}
/// @nodoc
class _$BridgeEvent_AgentTrustedCopyWithImpl<$Res>
    implements $BridgeEvent_AgentTrustedCopyWith<$Res> {
  _$BridgeEvent_AgentTrustedCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentTrusted _self;
  final $Res Function(BridgeEvent_AgentTrusted) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sha256 = null,}) {
  return _then(BridgeEvent_AgentTrusted(
sha256: null == sha256 ? _self.sha256 : sha256 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentOffer extends BridgeEvent {
  const BridgeEvent_AgentOffer({required this.sdp}): super._();
  

 final  String sdp;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentOfferCopyWith<BridgeEvent_AgentOffer> get copyWith => _$BridgeEvent_AgentOfferCopyWithImpl<BridgeEvent_AgentOffer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentOffer&&(identical(other.sdp, sdp) || other.sdp == sdp));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sdp);
}

@override
String toString() {
    return 'BridgeEvent.agentOffer(sdp: $sdp)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentOfferCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentOfferCopyWith(BridgeEvent_AgentOffer value, $Res Function(BridgeEvent_AgentOffer) _then) = _$BridgeEvent_AgentOfferCopyWithImpl;
@useResult
$Res call({
 String sdp
});




}
/// @nodoc
class _$BridgeEvent_AgentOfferCopyWithImpl<$Res>
    implements $BridgeEvent_AgentOfferCopyWith<$Res> {
  _$BridgeEvent_AgentOfferCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentOffer _self;
  final $Res Function(BridgeEvent_AgentOffer) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sdp = null,}) {
  return _then(BridgeEvent_AgentOffer(
sdp: null == sdp ? _self.sdp : sdp // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentQuality extends BridgeEvent {
  const BridgeEvent_AgentQuality({required this.level, this.rttMs, required this.loss, required this.kbps, required this.fullKbps, required this.fps, required this.fullFps, this.side, required this.path}): super._();
  

 final  String level;
 final  int? rttMs;
 final  int loss;
 final  int kbps;
 final  int fullKbps;
 final  int fps;
 final  int fullFps;
 final  int? side;
 final  String path;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentQualityCopyWith<BridgeEvent_AgentQuality> get copyWith => _$BridgeEvent_AgentQualityCopyWithImpl<BridgeEvent_AgentQuality>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentQuality&&(identical(other.level, level) || other.level == level)&&(identical(other.rttMs, rttMs) || other.rttMs == rttMs)&&(identical(other.loss, loss) || other.loss == loss)&&(identical(other.kbps, kbps) || other.kbps == kbps)&&(identical(other.fullKbps, fullKbps) || other.fullKbps == fullKbps)&&(identical(other.fps, fps) || other.fps == fps)&&(identical(other.fullFps, fullFps) || other.fullFps == fullFps)&&(identical(other.side, side) || other.side == side)&&(identical(other.path, path) || other.path == path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,level,rttMs,loss,kbps,fullKbps,fps,fullFps,side,path);
}

@override
String toString() {
    return 'BridgeEvent.agentQuality(level: $level, rttMs: $rttMs, loss: $loss, kbps: $kbps, fullKbps: $fullKbps, fps: $fps, fullFps: $fullFps, side: $side, path: $path)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentQualityCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentQualityCopyWith(BridgeEvent_AgentQuality value, $Res Function(BridgeEvent_AgentQuality) _then) = _$BridgeEvent_AgentQualityCopyWithImpl;
@useResult
$Res call({
 String level, int? rttMs, int loss, int kbps, int fullKbps, int fps, int fullFps, int? side, String path
});




}
/// @nodoc
class _$BridgeEvent_AgentQualityCopyWithImpl<$Res>
    implements $BridgeEvent_AgentQualityCopyWith<$Res> {
  _$BridgeEvent_AgentQualityCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentQuality _self;
  final $Res Function(BridgeEvent_AgentQuality) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? level = null,Object? rttMs = freezed,Object? loss = null,Object? kbps = null,Object? fullKbps = null,Object? fps = null,Object? fullFps = null,Object? side = freezed,Object? path = null,}) {
  return _then(BridgeEvent_AgentQuality(
level: null == level ? _self.level : level // ignore: cast_nullable_to_non_nullable
as String,rttMs: freezed == rttMs ? _self.rttMs : rttMs // ignore: cast_nullable_to_non_nullable
as int?,loss: null == loss ? _self.loss : loss // ignore: cast_nullable_to_non_nullable
as int,kbps: null == kbps ? _self.kbps : kbps // ignore: cast_nullable_to_non_nullable
as int,fullKbps: null == fullKbps ? _self.fullKbps : fullKbps // ignore: cast_nullable_to_non_nullable
as int,fps: null == fps ? _self.fps : fps // ignore: cast_nullable_to_non_nullable
as int,fullFps: null == fullFps ? _self.fullFps : fullFps // ignore: cast_nullable_to_non_nullable
as int,side: freezed == side ? _self.side : side // ignore: cast_nullable_to_non_nullable
as int?,path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentReconnecting extends BridgeEvent {
  const BridgeEvent_AgentReconnecting(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentReconnecting);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.agentReconnecting()';
}


}




/// @nodoc


class BridgeEvent_AgentPointer extends BridgeEvent {
  const BridgeEvent_AgentPointer({required this.x, required this.y, required this.shown}): super._();
  

 final  double x;
 final  double y;
 final  bool shown;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPointerCopyWith<BridgeEvent_AgentPointer> get copyWith => _$BridgeEvent_AgentPointerCopyWithImpl<BridgeEvent_AgentPointer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPointer&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y)&&(identical(other.shown, shown) || other.shown == shown));
}


@override
int get hashCode {
    return Object.hash(runtimeType,x,y,shown);
}

@override
String toString() {
    return 'BridgeEvent.agentPointer(x: $x, y: $y, shown: $shown)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPointerCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPointerCopyWith(BridgeEvent_AgentPointer value, $Res Function(BridgeEvent_AgentPointer) _then) = _$BridgeEvent_AgentPointerCopyWithImpl;
@useResult
$Res call({
 double x, double y, bool shown
});




}
/// @nodoc
class _$BridgeEvent_AgentPointerCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPointerCopyWith<$Res> {
  _$BridgeEvent_AgentPointerCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPointer _self;
  final $Res Function(BridgeEvent_AgentPointer) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,Object? shown = null,}) {
  return _then(BridgeEvent_AgentPointer(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,shown: null == shown ? _self.shown : shown // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentVirtualDisplay extends BridgeEvent {
  const BridgeEvent_AgentVirtualDisplay({this.screen}): super._();
  

 final  int? screen;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentVirtualDisplayCopyWith<BridgeEvent_AgentVirtualDisplay> get copyWith => _$BridgeEvent_AgentVirtualDisplayCopyWithImpl<BridgeEvent_AgentVirtualDisplay>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentVirtualDisplay&&(identical(other.screen, screen) || other.screen == screen));
}


@override
int get hashCode {
    return Object.hash(runtimeType,screen);
}

@override
String toString() {
    return 'BridgeEvent.agentVirtualDisplay(screen: $screen)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentVirtualDisplayCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentVirtualDisplayCopyWith(BridgeEvent_AgentVirtualDisplay value, $Res Function(BridgeEvent_AgentVirtualDisplay) _then) = _$BridgeEvent_AgentVirtualDisplayCopyWithImpl;
@useResult
$Res call({
 int? screen
});




}
/// @nodoc
class _$BridgeEvent_AgentVirtualDisplayCopyWithImpl<$Res>
    implements $BridgeEvent_AgentVirtualDisplayCopyWith<$Res> {
  _$BridgeEvent_AgentVirtualDisplayCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentVirtualDisplay _self;
  final $Res Function(BridgeEvent_AgentVirtualDisplay) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? screen = freezed,}) {
  return _then(BridgeEvent_AgentVirtualDisplay(
screen: freezed == screen ? _self.screen : screen // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentFollow extends BridgeEvent {
  const BridgeEvent_AgentFollow({this.cursor, this.focus}): super._();
  

 final  int? cursor;
 final  int? focus;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentFollowCopyWith<BridgeEvent_AgentFollow> get copyWith => _$BridgeEvent_AgentFollowCopyWithImpl<BridgeEvent_AgentFollow>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentFollow&&(identical(other.cursor, cursor) || other.cursor == cursor)&&(identical(other.focus, focus) || other.focus == focus));
}


@override
int get hashCode {
    return Object.hash(runtimeType,cursor,focus);
}

@override
String toString() {
    return 'BridgeEvent.agentFollow(cursor: $cursor, focus: $focus)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentFollowCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentFollowCopyWith(BridgeEvent_AgentFollow value, $Res Function(BridgeEvent_AgentFollow) _then) = _$BridgeEvent_AgentFollowCopyWithImpl;
@useResult
$Res call({
 int? cursor, int? focus
});




}
/// @nodoc
class _$BridgeEvent_AgentFollowCopyWithImpl<$Res>
    implements $BridgeEvent_AgentFollowCopyWith<$Res> {
  _$BridgeEvent_AgentFollowCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentFollow _self;
  final $Res Function(BridgeEvent_AgentFollow) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? cursor = freezed,Object? focus = freezed,}) {
  return _then(BridgeEvent_AgentFollow(
cursor: freezed == cursor ? _self.cursor : cursor // ignore: cast_nullable_to_non_nullable
as int?,focus: freezed == focus ? _self.focus : focus // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentSignInScreen extends BridgeEvent {
  const BridgeEvent_AgentSignInScreen({required this.up}): super._();
  

 final  bool up;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentSignInScreenCopyWith<BridgeEvent_AgentSignInScreen> get copyWith => _$BridgeEvent_AgentSignInScreenCopyWithImpl<BridgeEvent_AgentSignInScreen>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentSignInScreen&&(identical(other.up, up) || other.up == up));
}


@override
int get hashCode {
    return Object.hash(runtimeType,up);
}

@override
String toString() {
    return 'BridgeEvent.agentSignInScreen(up: $up)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentSignInScreenCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentSignInScreenCopyWith(BridgeEvent_AgentSignInScreen value, $Res Function(BridgeEvent_AgentSignInScreen) _then) = _$BridgeEvent_AgentSignInScreenCopyWithImpl;
@useResult
$Res call({
 bool up
});




}
/// @nodoc
class _$BridgeEvent_AgentSignInScreenCopyWithImpl<$Res>
    implements $BridgeEvent_AgentSignInScreenCopyWith<$Res> {
  _$BridgeEvent_AgentSignInScreenCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentSignInScreen _self;
  final $Res Function(BridgeEvent_AgentSignInScreen) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? up = null,}) {
  return _then(BridgeEvent_AgentSignInScreen(
up: null == up ? _self.up : up // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentPicturesOnCard extends BridgeEvent {
  const BridgeEvent_AgentPicturesOnCard({required this.fromCard}): super._();
  

 final  bool fromCard;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPicturesOnCardCopyWith<BridgeEvent_AgentPicturesOnCard> get copyWith => _$BridgeEvent_AgentPicturesOnCardCopyWithImpl<BridgeEvent_AgentPicturesOnCard>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPicturesOnCard&&(identical(other.fromCard, fromCard) || other.fromCard == fromCard));
}


@override
int get hashCode {
    return Object.hash(runtimeType,fromCard);
}

@override
String toString() {
    return 'BridgeEvent.agentPicturesOnCard(fromCard: $fromCard)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPicturesOnCardCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPicturesOnCardCopyWith(BridgeEvent_AgentPicturesOnCard value, $Res Function(BridgeEvent_AgentPicturesOnCard) _then) = _$BridgeEvent_AgentPicturesOnCardCopyWithImpl;
@useResult
$Res call({
 bool fromCard
});




}
/// @nodoc
class _$BridgeEvent_AgentPicturesOnCardCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPicturesOnCardCopyWith<$Res> {
  _$BridgeEvent_AgentPicturesOnCardCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPicturesOnCard _self;
  final $Res Function(BridgeEvent_AgentPicturesOnCard) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? fromCard = null,}) {
  return _then(BridgeEvent_AgentPicturesOnCard(
fromCard: null == fromCard ? _self.fromCard : fromCard // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentInputBlock extends BridgeEvent {
  const BridgeEvent_AgentInputBlock({required this.state, this.why}): super._();
  

 final  String state;
 final  String? why;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentInputBlockCopyWith<BridgeEvent_AgentInputBlock> get copyWith => _$BridgeEvent_AgentInputBlockCopyWithImpl<BridgeEvent_AgentInputBlock>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentInputBlock&&(identical(other.state, state) || other.state == state)&&(identical(other.why, why) || other.why == why));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state,why);
}

@override
String toString() {
    return 'BridgeEvent.agentInputBlock(state: $state, why: $why)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentInputBlockCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentInputBlockCopyWith(BridgeEvent_AgentInputBlock value, $Res Function(BridgeEvent_AgentInputBlock) _then) = _$BridgeEvent_AgentInputBlockCopyWithImpl;
@useResult
$Res call({
 String state, String? why
});




}
/// @nodoc
class _$BridgeEvent_AgentInputBlockCopyWithImpl<$Res>
    implements $BridgeEvent_AgentInputBlockCopyWith<$Res> {
  _$BridgeEvent_AgentInputBlockCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentInputBlock _self;
  final $Res Function(BridgeEvent_AgentInputBlock) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,Object? why = freezed,}) {
  return _then(BridgeEvent_AgentInputBlock(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as String,why: freezed == why ? _self.why : why // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentPrivacy extends BridgeEvent {
  const BridgeEvent_AgentPrivacy({required this.state, this.why, this.words}): super._();
  

 final  String state;
 final  String? why;
 final  String? words;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPrivacyCopyWith<BridgeEvent_AgentPrivacy> get copyWith => _$BridgeEvent_AgentPrivacyCopyWithImpl<BridgeEvent_AgentPrivacy>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPrivacy&&(identical(other.state, state) || other.state == state)&&(identical(other.why, why) || other.why == why)&&(identical(other.words, words) || other.words == words));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state,why,words);
}

@override
String toString() {
    return 'BridgeEvent.agentPrivacy(state: $state, why: $why, words: $words)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPrivacyCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPrivacyCopyWith(BridgeEvent_AgentPrivacy value, $Res Function(BridgeEvent_AgentPrivacy) _then) = _$BridgeEvent_AgentPrivacyCopyWithImpl;
@useResult
$Res call({
 String state, String? why, String? words
});




}
/// @nodoc
class _$BridgeEvent_AgentPrivacyCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPrivacyCopyWith<$Res> {
  _$BridgeEvent_AgentPrivacyCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPrivacy _self;
  final $Res Function(BridgeEvent_AgentPrivacy) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,Object? why = freezed,Object? words = freezed,}) {
  return _then(BridgeEvent_AgentPrivacy(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as String,why: freezed == why ? _self.why : why // ignore: cast_nullable_to_non_nullable
as String?,words: freezed == words ? _self.words : words // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentHandoff extends BridgeEvent {
  const BridgeEvent_AgentHandoff({required this.device}): super._();
  

 final  PlatformInt64 device;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentHandoffCopyWith<BridgeEvent_AgentHandoff> get copyWith => _$BridgeEvent_AgentHandoffCopyWithImpl<BridgeEvent_AgentHandoff>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentHandoff&&(identical(other.device, device) || other.device == device));
}


@override
int get hashCode {
    return Object.hash(runtimeType,device);
}

@override
String toString() {
    return 'BridgeEvent.agentHandoff(device: $device)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentHandoffCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentHandoffCopyWith(BridgeEvent_AgentHandoff value, $Res Function(BridgeEvent_AgentHandoff) _then) = _$BridgeEvent_AgentHandoffCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 device
});




}
/// @nodoc
class _$BridgeEvent_AgentHandoffCopyWithImpl<$Res>
    implements $BridgeEvent_AgentHandoffCopyWith<$Res> {
  _$BridgeEvent_AgentHandoffCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentHandoff _self;
  final $Res Function(BridgeEvent_AgentHandoff) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? device = null,}) {
  return _then(BridgeEvent_AgentHandoff(
device: null == device ? _self.device : device // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentChat extends BridgeEvent {
  const BridgeEvent_AgentChat({required this.id, required this.from, required this.text, required this.at}): super._();
  

 final  String id;
 final  String from;
 final  String text;
 final  PlatformInt64 at;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentChatCopyWith<BridgeEvent_AgentChat> get copyWith => _$BridgeEvent_AgentChatCopyWithImpl<BridgeEvent_AgentChat>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentChat&&(identical(other.id, id) || other.id == id)&&(identical(other.from, from) || other.from == from)&&(identical(other.text, text) || other.text == text)&&(identical(other.at, at) || other.at == at));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,from,text,at);
}

@override
String toString() {
    return 'BridgeEvent.agentChat(id: $id, from: $from, text: $text, at: $at)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentChatCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentChatCopyWith(BridgeEvent_AgentChat value, $Res Function(BridgeEvent_AgentChat) _then) = _$BridgeEvent_AgentChatCopyWithImpl;
@useResult
$Res call({
 String id, String from, String text, PlatformInt64 at
});




}
/// @nodoc
class _$BridgeEvent_AgentChatCopyWithImpl<$Res>
    implements $BridgeEvent_AgentChatCopyWith<$Res> {
  _$BridgeEvent_AgentChatCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentChat _self;
  final $Res Function(BridgeEvent_AgentChat) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,Object? from = null,Object? text = null,Object? at = null,}) {
  return _then(BridgeEvent_AgentChat(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,from: null == from ? _self.from : from // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentChatAck extends BridgeEvent {
  const BridgeEvent_AgentChatAck({required this.id}): super._();
  

 final  String id;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentChatAckCopyWith<BridgeEvent_AgentChatAck> get copyWith => _$BridgeEvent_AgentChatAckCopyWithImpl<BridgeEvent_AgentChatAck>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentChatAck&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'BridgeEvent.agentChatAck(id: $id)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentChatAckCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentChatAckCopyWith(BridgeEvent_AgentChatAck value, $Res Function(BridgeEvent_AgentChatAck) _then) = _$BridgeEvent_AgentChatAckCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$BridgeEvent_AgentChatAckCopyWithImpl<$Res>
    implements $BridgeEvent_AgentChatAckCopyWith<$Res> {
  _$BridgeEvent_AgentChatAckCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentChatAck _self;
  final $Res Function(BridgeEvent_AgentChatAck) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(BridgeEvent_AgentChatAck(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentChatSeen extends BridgeEvent {
  const BridgeEvent_AgentChatSeen({required this.id}): super._();
  

 final  String id;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentChatSeenCopyWith<BridgeEvent_AgentChatSeen> get copyWith => _$BridgeEvent_AgentChatSeenCopyWithImpl<BridgeEvent_AgentChatSeen>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentChatSeen&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'BridgeEvent.agentChatSeen(id: $id)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentChatSeenCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentChatSeenCopyWith(BridgeEvent_AgentChatSeen value, $Res Function(BridgeEvent_AgentChatSeen) _then) = _$BridgeEvent_AgentChatSeenCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$BridgeEvent_AgentChatSeenCopyWithImpl<$Res>
    implements $BridgeEvent_AgentChatSeenCopyWith<$Res> {
  _$BridgeEvent_AgentChatSeenCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentChatSeen _self;
  final $Res Function(BridgeEvent_AgentChatSeen) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(BridgeEvent_AgentChatSeen(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentChatTyping extends BridgeEvent {
  const BridgeEvent_AgentChatTyping({required this.typing}): super._();
  

 final  bool typing;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentChatTypingCopyWith<BridgeEvent_AgentChatTyping> get copyWith => _$BridgeEvent_AgentChatTypingCopyWithImpl<BridgeEvent_AgentChatTyping>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentChatTyping&&(identical(other.typing, typing) || other.typing == typing));
}


@override
int get hashCode {
    return Object.hash(runtimeType,typing);
}

@override
String toString() {
    return 'BridgeEvent.agentChatTyping(typing: $typing)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentChatTypingCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentChatTypingCopyWith(BridgeEvent_AgentChatTyping value, $Res Function(BridgeEvent_AgentChatTyping) _then) = _$BridgeEvent_AgentChatTypingCopyWithImpl;
@useResult
$Res call({
 bool typing
});




}
/// @nodoc
class _$BridgeEvent_AgentChatTypingCopyWithImpl<$Res>
    implements $BridgeEvent_AgentChatTypingCopyWith<$Res> {
  _$BridgeEvent_AgentChatTypingCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentChatTyping _self;
  final $Res Function(BridgeEvent_AgentChatTyping) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? typing = null,}) {
  return _then(BridgeEvent_AgentChatTyping(
typing: null == typing ? _self.typing : typing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentDraw extends BridgeEvent {
  const BridgeEvent_AgentDraw({required this.json}): super._();
  

 final  String json;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentDrawCopyWith<BridgeEvent_AgentDraw> get copyWith => _$BridgeEvent_AgentDrawCopyWithImpl<BridgeEvent_AgentDraw>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentDraw&&(identical(other.json, json) || other.json == json));
}


@override
int get hashCode {
    return Object.hash(runtimeType,json);
}

@override
String toString() {
    return 'BridgeEvent.agentDraw(json: $json)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentDrawCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentDrawCopyWith(BridgeEvent_AgentDraw value, $Res Function(BridgeEvent_AgentDraw) _then) = _$BridgeEvent_AgentDrawCopyWithImpl;
@useResult
$Res call({
 String json
});




}
/// @nodoc
class _$BridgeEvent_AgentDrawCopyWithImpl<$Res>
    implements $BridgeEvent_AgentDrawCopyWith<$Res> {
  _$BridgeEvent_AgentDrawCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentDraw _self;
  final $Res Function(BridgeEvent_AgentDraw) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? json = null,}) {
  return _then(BridgeEvent_AgentDraw(
json: null == json ? _self.json : json // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentPeople extends BridgeEvent {
  const BridgeEvent_AgentPeople({required this.json}): super._();
  

 final  String json;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPeopleCopyWith<BridgeEvent_AgentPeople> get copyWith => _$BridgeEvent_AgentPeopleCopyWithImpl<BridgeEvent_AgentPeople>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPeople&&(identical(other.json, json) || other.json == json));
}


@override
int get hashCode {
    return Object.hash(runtimeType,json);
}

@override
String toString() {
    return 'BridgeEvent.agentPeople(json: $json)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPeopleCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPeopleCopyWith(BridgeEvent_AgentPeople value, $Res Function(BridgeEvent_AgentPeople) _then) = _$BridgeEvent_AgentPeopleCopyWithImpl;
@useResult
$Res call({
 String json
});




}
/// @nodoc
class _$BridgeEvent_AgentPeopleCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPeopleCopyWith<$Res> {
  _$BridgeEvent_AgentPeopleCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPeople _self;
  final $Res Function(BridgeEvent_AgentPeople) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? json = null,}) {
  return _then(BridgeEvent_AgentPeople(
json: null == json ? _self.json : json // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentPersonPointer extends BridgeEvent {
  const BridgeEvent_AgentPersonPointer({required this.id, required this.x, required this.y, required this.shown}): super._();
  

 final  int id;
 final  double x;
 final  double y;
 final  bool shown;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPersonPointerCopyWith<BridgeEvent_AgentPersonPointer> get copyWith => _$BridgeEvent_AgentPersonPointerCopyWithImpl<BridgeEvent_AgentPersonPointer>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPersonPointer&&(identical(other.id, id) || other.id == id)&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y)&&(identical(other.shown, shown) || other.shown == shown));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,x,y,shown);
}

@override
String toString() {
    return 'BridgeEvent.agentPersonPointer(id: $id, x: $x, y: $y, shown: $shown)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPersonPointerCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPersonPointerCopyWith(BridgeEvent_AgentPersonPointer value, $Res Function(BridgeEvent_AgentPersonPointer) _then) = _$BridgeEvent_AgentPersonPointerCopyWithImpl;
@useResult
$Res call({
 int id, double x, double y, bool shown
});




}
/// @nodoc
class _$BridgeEvent_AgentPersonPointerCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPersonPointerCopyWith<$Res> {
  _$BridgeEvent_AgentPersonPointerCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPersonPointer _self;
  final $Res Function(BridgeEvent_AgentPersonPointer) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,Object? x = null,Object? y = null,Object? shown = null,}) {
  return _then(BridgeEvent_AgentPersonPointer(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,shown: null == shown ? _self.shown : shown // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentGoings extends BridgeEvent {
  const BridgeEvent_AgentGoings({required this.json}): super._();
  

 final  String json;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentGoingsCopyWith<BridgeEvent_AgentGoings> get copyWith => _$BridgeEvent_AgentGoingsCopyWithImpl<BridgeEvent_AgentGoings>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentGoings&&(identical(other.json, json) || other.json == json));
}


@override
int get hashCode {
    return Object.hash(runtimeType,json);
}

@override
String toString() {
    return 'BridgeEvent.agentGoings(json: $json)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentGoingsCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentGoingsCopyWith(BridgeEvent_AgentGoings value, $Res Function(BridgeEvent_AgentGoings) _then) = _$BridgeEvent_AgentGoingsCopyWithImpl;
@useResult
$Res call({
 String json
});




}
/// @nodoc
class _$BridgeEvent_AgentGoingsCopyWithImpl<$Res>
    implements $BridgeEvent_AgentGoingsCopyWith<$Res> {
  _$BridgeEvent_AgentGoingsCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentGoings _self;
  final $Res Function(BridgeEvent_AgentGoings) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? json = null,}) {
  return _then(BridgeEvent_AgentGoings(
json: null == json ? _self.json : json // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_Microphone extends BridgeEvent {
  const BridgeEvent_Microphone({required this.open}): super._();
  

 final  bool open;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_MicrophoneCopyWith<BridgeEvent_Microphone> get copyWith => _$BridgeEvent_MicrophoneCopyWithImpl<BridgeEvent_Microphone>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_Microphone&&(identical(other.open, open) || other.open == open));
}


@override
int get hashCode {
    return Object.hash(runtimeType,open);
}

@override
String toString() {
    return 'BridgeEvent.microphone(open: $open)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_MicrophoneCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_MicrophoneCopyWith(BridgeEvent_Microphone value, $Res Function(BridgeEvent_Microphone) _then) = _$BridgeEvent_MicrophoneCopyWithImpl;
@useResult
$Res call({
 bool open
});




}
/// @nodoc
class _$BridgeEvent_MicrophoneCopyWithImpl<$Res>
    implements $BridgeEvent_MicrophoneCopyWith<$Res> {
  _$BridgeEvent_MicrophoneCopyWithImpl(this._self, this._then);

  final BridgeEvent_Microphone _self;
  final $Res Function(BridgeEvent_Microphone) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? open = null,}) {
  return _then(BridgeEvent_Microphone(
open: null == open ? _self.open : open // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class BridgeEvent_MicrophoneFailed extends BridgeEvent {
  const BridgeEvent_MicrophoneFailed(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_MicrophoneFailed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'BridgeEvent.microphoneFailed()';
}


}




/// @nodoc


class BridgeEvent_AgentClipboardImage extends BridgeEvent {
  const BridgeEvent_AgentClipboardImage({required this.png}): super._();
  

 final  Uint8List png;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentClipboardImageCopyWith<BridgeEvent_AgentClipboardImage> get copyWith => _$BridgeEvent_AgentClipboardImageCopyWithImpl<BridgeEvent_AgentClipboardImage>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentClipboardImage&&const DeepCollectionEquality().equals(other.png, png));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(png));
}

@override
String toString() {
    return 'BridgeEvent.agentClipboardImage(png: $png)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentClipboardImageCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentClipboardImageCopyWith(BridgeEvent_AgentClipboardImage value, $Res Function(BridgeEvent_AgentClipboardImage) _then) = _$BridgeEvent_AgentClipboardImageCopyWithImpl;
@useResult
$Res call({
 Uint8List png
});




}
/// @nodoc
class _$BridgeEvent_AgentClipboardImageCopyWithImpl<$Res>
    implements $BridgeEvent_AgentClipboardImageCopyWith<$Res> {
  _$BridgeEvent_AgentClipboardImageCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentClipboardImage _self;
  final $Res Function(BridgeEvent_AgentClipboardImage) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? png = null,}) {
  return _then(BridgeEvent_AgentClipboardImage(
png: null == png ? _self.png : png // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentPrinted extends BridgeEvent {
  const BridgeEvent_AgentPrinted({required this.name, this.pages, required this.pdf}): super._();
  

 final  String name;
 final  int? pages;
 final  Uint8List pdf;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentPrintedCopyWith<BridgeEvent_AgentPrinted> get copyWith => _$BridgeEvent_AgentPrintedCopyWithImpl<BridgeEvent_AgentPrinted>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentPrinted&&(identical(other.name, name) || other.name == name)&&(identical(other.pages, pages) || other.pages == pages)&&const DeepCollectionEquality().equals(other.pdf, pdf));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name,pages,const DeepCollectionEquality().hash(pdf));
}

@override
String toString() {
    return 'BridgeEvent.agentPrinted(name: $name, pages: $pages, pdf: $pdf)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentPrintedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentPrintedCopyWith(BridgeEvent_AgentPrinted value, $Res Function(BridgeEvent_AgentPrinted) _then) = _$BridgeEvent_AgentPrintedCopyWithImpl;
@useResult
$Res call({
 String name, int? pages, Uint8List pdf
});




}
/// @nodoc
class _$BridgeEvent_AgentPrintedCopyWithImpl<$Res>
    implements $BridgeEvent_AgentPrintedCopyWith<$Res> {
  _$BridgeEvent_AgentPrintedCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentPrinted _self;
  final $Res Function(BridgeEvent_AgentPrinted) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,Object? pages = freezed,Object? pdf = null,}) {
  return _then(BridgeEvent_AgentPrinted(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,pages: freezed == pages ? _self.pages : pages // ignore: cast_nullable_to_non_nullable
as int?,pdf: null == pdf ? _self.pdf : pdf // ignore: cast_nullable_to_non_nullable
as Uint8List,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentFilesCopied extends BridgeEvent {
  const BridgeEvent_AgentFilesCopied({required  List<AgentCopiedFile> files}): _files = files,super._();
  

 final  List<AgentCopiedFile> _files;
 List<AgentCopiedFile> get files {
  if (_files is EqualUnmodifiableListView) return _files;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_files);
}


/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentFilesCopiedCopyWith<BridgeEvent_AgentFilesCopied> get copyWith => _$BridgeEvent_AgentFilesCopiedCopyWithImpl<BridgeEvent_AgentFilesCopied>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentFilesCopied&&const DeepCollectionEquality().equals(other.files, _files));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_files));
}

@override
String toString() {
    return 'BridgeEvent.agentFilesCopied(files: $files)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentFilesCopiedCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentFilesCopiedCopyWith(BridgeEvent_AgentFilesCopied value, $Res Function(BridgeEvent_AgentFilesCopied) _then) = _$BridgeEvent_AgentFilesCopiedCopyWithImpl;
@useResult
$Res call({
 List<AgentCopiedFile> files
});




}
/// @nodoc
class _$BridgeEvent_AgentFilesCopiedCopyWithImpl<$Res>
    implements $BridgeEvent_AgentFilesCopiedCopyWith<$Res> {
  _$BridgeEvent_AgentFilesCopiedCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentFilesCopied _self;
  final $Res Function(BridgeEvent_AgentFilesCopied) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? files = null,}) {
  return _then(BridgeEvent_AgentFilesCopied(
files: null == files ? _self._files : files // ignore: cast_nullable_to_non_nullable
as List<AgentCopiedFile>,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentControllerSeen extends BridgeEvent {
  const BridgeEvent_AgentControllerSeen({required this.description}): super._();
  

 final  String description;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentControllerSeenCopyWith<BridgeEvent_AgentControllerSeen> get copyWith => _$BridgeEvent_AgentControllerSeenCopyWithImpl<BridgeEvent_AgentControllerSeen>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentControllerSeen&&(identical(other.description, description) || other.description == description));
}


@override
int get hashCode {
    return Object.hash(runtimeType,description);
}

@override
String toString() {
    return 'BridgeEvent.agentControllerSeen(description: $description)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentControllerSeenCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentControllerSeenCopyWith(BridgeEvent_AgentControllerSeen value, $Res Function(BridgeEvent_AgentControllerSeen) _then) = _$BridgeEvent_AgentControllerSeenCopyWithImpl;
@useResult
$Res call({
 String description
});




}
/// @nodoc
class _$BridgeEvent_AgentControllerSeenCopyWithImpl<$Res>
    implements $BridgeEvent_AgentControllerSeenCopyWith<$Res> {
  _$BridgeEvent_AgentControllerSeenCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentControllerSeen _self;
  final $Res Function(BridgeEvent_AgentControllerSeen) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? description = null,}) {
  return _then(BridgeEvent_AgentControllerSeen(
description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class BridgeEvent_AgentAbout extends BridgeEvent {
  const BridgeEvent_AgentAbout({this.osId, this.osName, this.osVersion, this.kernel, this.arch, this.host, this.desktop, this.session, this.gpu, this.encoder, required this.files, required this.gamepads, required this.virtualDisplay, required this.chat, required this.chatLive, required this.gameMode, required this.blockInput, this.lockOnDisconnect, required  List<String> limits, required this.points, required this.draws, required this.drawsInPicture, required this.privacy, this.privacyWhy, this.privacyName, required this.viewers, this.notes, this.followsCursor, this.followsFocus, this.forwards, this.pen, this.penWhy, this.recorded, this.printing}): _limits = limits,super._();
  

 final  String? osId;
 final  String? osName;
 final  String? osVersion;
 final  String? kernel;
 final  String? arch;
 final  String? host;
 final  String? desktop;
 final  String? session;
 final  String? gpu;
 final  String? encoder;
/// Its files can be browsed and sent over the session.
 final  bool files;
/// Game controllers held here can play on it.
 final  bool gamepads;
/// A virtual display can be made there for this screen.
 final  bool virtualDisplay;
/// Chat with whoever's at it.
 final  bool chat;
/// Its chat says Sent, Seen and typing (and takes them from here).
 final  bool chatLive;
/// Game Mode there.
 final  bool gameMode;
/// Blocking the keyboard and mouse there, for this viewer.
 final  bool blockInput;
/// Lock on Disconnect for this session, said only to a viewer who
/// may change it (its owner or an admin, with control); None
/// otherwise, or from an agent from before it.
 final  bool? lockOnDisconnect;
/// What this viewer may not do there ("control": only watch), as
/// the browser viewer reads it.
 final  List<String> _limits;
/// What this viewer may not do there ("control": only watch), as
/// the browser viewer reads it.
 List<String> get limits {
  if (_limits is EqualUnmodifiableListView) return _limits;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_limits);
}

/// It shows where a viewer that may only watch points (a browser
/// being helped; a phone says so by its id).
 final  bool points;
/// A viewer's drawing shows there (Draw is offered).
 final  bool draws;
/// What's drawn there is in its picture too (else the viewer draws
/// its own strokes over the picture).
 final  bool drawsInPicture;
/// Privacy Mode can be turned on there by this viewer.
 final  bool privacy;
/// Why not, as a word (see the agent's privacy.rs): "windows",
/// "service", "linux", "other", "off", "rights", "layer". None when
/// it can, or it isn't offered at all (a help session, watching
/// only, an agent from before it).
 final  String? privacyWhy;
/// The name the computer's Privacy Mode page shows for this viewer
/// (for the confirm); None from an older agent.
 final  String? privacyName;
/// How many people may be on it at once (Together); 0 from an agent
/// from before it, which has one at a time.
 final  int viewers;
/// Leave a Note: kept and shown there (true), can't be shown there
/// (false: no desktop for the card), or None from an agent from
/// before notes.
 final  bool? notes;
/// It says which monitor its pointer is on (Follow Remote Cursor);
/// None from an agent from before it.
 final  bool? followsCursor;
/// It says which monitor the window in use is on (Follow Remote
/// Window Focus; not on Wayland); None from an agent from before it.
 final  bool? followsFocus;
/// Port Forwarding for this viewer: "local" (to the computer
/// itself), "lan" (to others near it too), or why not ("off",
/// "rights", "help"); None from an agent from before it.
 final  String? forwards;
/// A pen here goes as a pen there ("i", see agent_pen): Some(true);
/// Some(false) where it can't (pen_why says why); None from an
/// agent from before it.
 final  bool? pen;
/// Why not: "uinput", "windows" or "other".
 final  String? penWhy;
/// The session is recorded and kept on the computer's Periscope
/// Server (Record Sessions): Some(true); None from an agent from
/// before it.
 final  bool? recorded;
/// Remote Printing for this viewer: "on", or why not ("off",
/// "rights", "setup", "cups", "service", "other"); None from an
/// agent from before it.
 final  String? printing;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BridgeEvent_AgentAboutCopyWith<BridgeEvent_AgentAbout> get copyWith => _$BridgeEvent_AgentAboutCopyWithImpl<BridgeEvent_AgentAbout>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is BridgeEvent_AgentAbout&&(identical(other.osId, osId) || other.osId == osId)&&(identical(other.osName, osName) || other.osName == osName)&&(identical(other.osVersion, osVersion) || other.osVersion == osVersion)&&(identical(other.kernel, kernel) || other.kernel == kernel)&&(identical(other.arch, arch) || other.arch == arch)&&(identical(other.host, host) || other.host == host)&&(identical(other.desktop, desktop) || other.desktop == desktop)&&(identical(other.session, session) || other.session == session)&&(identical(other.gpu, gpu) || other.gpu == gpu)&&(identical(other.encoder, encoder) || other.encoder == encoder)&&(identical(other.files, files) || other.files == files)&&(identical(other.gamepads, gamepads) || other.gamepads == gamepads)&&(identical(other.virtualDisplay, virtualDisplay) || other.virtualDisplay == virtualDisplay)&&(identical(other.chat, chat) || other.chat == chat)&&(identical(other.chatLive, chatLive) || other.chatLive == chatLive)&&(identical(other.gameMode, gameMode) || other.gameMode == gameMode)&&(identical(other.blockInput, blockInput) || other.blockInput == blockInput)&&(identical(other.lockOnDisconnect, lockOnDisconnect) || other.lockOnDisconnect == lockOnDisconnect)&&const DeepCollectionEquality().equals(other.limits, _limits)&&(identical(other.points, points) || other.points == points)&&(identical(other.draws, draws) || other.draws == draws)&&(identical(other.drawsInPicture, drawsInPicture) || other.drawsInPicture == drawsInPicture)&&(identical(other.privacy, privacy) || other.privacy == privacy)&&(identical(other.privacyWhy, privacyWhy) || other.privacyWhy == privacyWhy)&&(identical(other.privacyName, privacyName) || other.privacyName == privacyName)&&(identical(other.viewers, viewers) || other.viewers == viewers)&&(identical(other.notes, notes) || other.notes == notes)&&(identical(other.followsCursor, followsCursor) || other.followsCursor == followsCursor)&&(identical(other.followsFocus, followsFocus) || other.followsFocus == followsFocus)&&(identical(other.forwards, forwards) || other.forwards == forwards)&&(identical(other.pen, pen) || other.pen == pen)&&(identical(other.penWhy, penWhy) || other.penWhy == penWhy)&&(identical(other.recorded, recorded) || other.recorded == recorded)&&(identical(other.printing, printing) || other.printing == printing));
}


@override
int get hashCode {
    return Object.hashAll([runtimeType,osId,osName,osVersion,kernel,arch,host,desktop,session,gpu,encoder,files,gamepads,virtualDisplay,chat,chatLive,gameMode,blockInput,lockOnDisconnect,const DeepCollectionEquality().hash(_limits),points,draws,drawsInPicture,privacy,privacyWhy,privacyName,viewers,notes,followsCursor,followsFocus,forwards,pen,penWhy,recorded,printing]);
}

@override
String toString() {
    return 'BridgeEvent.agentAbout(osId: $osId, osName: $osName, osVersion: $osVersion, kernel: $kernel, arch: $arch, host: $host, desktop: $desktop, session: $session, gpu: $gpu, encoder: $encoder, files: $files, gamepads: $gamepads, virtualDisplay: $virtualDisplay, chat: $chat, chatLive: $chatLive, gameMode: $gameMode, blockInput: $blockInput, lockOnDisconnect: $lockOnDisconnect, limits: $limits, points: $points, draws: $draws, drawsInPicture: $drawsInPicture, privacy: $privacy, privacyWhy: $privacyWhy, privacyName: $privacyName, viewers: $viewers, notes: $notes, followsCursor: $followsCursor, followsFocus: $followsFocus, forwards: $forwards, pen: $pen, penWhy: $penWhy, recorded: $recorded, printing: $printing)';
}


}

/// @nodoc
abstract mixin class $BridgeEvent_AgentAboutCopyWith<$Res> implements $BridgeEventCopyWith<$Res> {
  factory $BridgeEvent_AgentAboutCopyWith(BridgeEvent_AgentAbout value, $Res Function(BridgeEvent_AgentAbout) _then) = _$BridgeEvent_AgentAboutCopyWithImpl;
@useResult
$Res call({
 String? osId, String? osName, String? osVersion, String? kernel, String? arch, String? host, String? desktop, String? session, String? gpu, String? encoder, bool files, bool gamepads, bool virtualDisplay, bool chat, bool chatLive, bool gameMode, bool blockInput, bool? lockOnDisconnect, List<String> limits, bool points, bool draws, bool drawsInPicture, bool privacy, String? privacyWhy, String? privacyName, int viewers, bool? notes, bool? followsCursor, bool? followsFocus, String? forwards, bool? pen, String? penWhy, bool? recorded, String? printing
});




}
/// @nodoc
class _$BridgeEvent_AgentAboutCopyWithImpl<$Res>
    implements $BridgeEvent_AgentAboutCopyWith<$Res> {
  _$BridgeEvent_AgentAboutCopyWithImpl(this._self, this._then);

  final BridgeEvent_AgentAbout _self;
  final $Res Function(BridgeEvent_AgentAbout) _then;

/// Create a copy of BridgeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? osId = freezed,Object? osName = freezed,Object? osVersion = freezed,Object? kernel = freezed,Object? arch = freezed,Object? host = freezed,Object? desktop = freezed,Object? session = freezed,Object? gpu = freezed,Object? encoder = freezed,Object? files = null,Object? gamepads = null,Object? virtualDisplay = null,Object? chat = null,Object? chatLive = null,Object? gameMode = null,Object? blockInput = null,Object? lockOnDisconnect = freezed,Object? limits = null,Object? points = null,Object? draws = null,Object? drawsInPicture = null,Object? privacy = null,Object? privacyWhy = freezed,Object? privacyName = freezed,Object? viewers = null,Object? notes = freezed,Object? followsCursor = freezed,Object? followsFocus = freezed,Object? forwards = freezed,Object? pen = freezed,Object? penWhy = freezed,Object? recorded = freezed,Object? printing = freezed,}) {
  return _then(BridgeEvent_AgentAbout(
osId: freezed == osId ? _self.osId : osId // ignore: cast_nullable_to_non_nullable
as String?,osName: freezed == osName ? _self.osName : osName // ignore: cast_nullable_to_non_nullable
as String?,osVersion: freezed == osVersion ? _self.osVersion : osVersion // ignore: cast_nullable_to_non_nullable
as String?,kernel: freezed == kernel ? _self.kernel : kernel // ignore: cast_nullable_to_non_nullable
as String?,arch: freezed == arch ? _self.arch : arch // ignore: cast_nullable_to_non_nullable
as String?,host: freezed == host ? _self.host : host // ignore: cast_nullable_to_non_nullable
as String?,desktop: freezed == desktop ? _self.desktop : desktop // ignore: cast_nullable_to_non_nullable
as String?,session: freezed == session ? _self.session : session // ignore: cast_nullable_to_non_nullable
as String?,gpu: freezed == gpu ? _self.gpu : gpu // ignore: cast_nullable_to_non_nullable
as String?,encoder: freezed == encoder ? _self.encoder : encoder // ignore: cast_nullable_to_non_nullable
as String?,files: null == files ? _self.files : files // ignore: cast_nullable_to_non_nullable
as bool,gamepads: null == gamepads ? _self.gamepads : gamepads // ignore: cast_nullable_to_non_nullable
as bool,virtualDisplay: null == virtualDisplay ? _self.virtualDisplay : virtualDisplay // ignore: cast_nullable_to_non_nullable
as bool,chat: null == chat ? _self.chat : chat // ignore: cast_nullable_to_non_nullable
as bool,chatLive: null == chatLive ? _self.chatLive : chatLive // ignore: cast_nullable_to_non_nullable
as bool,gameMode: null == gameMode ? _self.gameMode : gameMode // ignore: cast_nullable_to_non_nullable
as bool,blockInput: null == blockInput ? _self.blockInput : blockInput // ignore: cast_nullable_to_non_nullable
as bool,lockOnDisconnect: freezed == lockOnDisconnect ? _self.lockOnDisconnect : lockOnDisconnect // ignore: cast_nullable_to_non_nullable
as bool?,limits: null == limits ? _self._limits : limits // ignore: cast_nullable_to_non_nullable
as List<String>,points: null == points ? _self.points : points // ignore: cast_nullable_to_non_nullable
as bool,draws: null == draws ? _self.draws : draws // ignore: cast_nullable_to_non_nullable
as bool,drawsInPicture: null == drawsInPicture ? _self.drawsInPicture : drawsInPicture // ignore: cast_nullable_to_non_nullable
as bool,privacy: null == privacy ? _self.privacy : privacy // ignore: cast_nullable_to_non_nullable
as bool,privacyWhy: freezed == privacyWhy ? _self.privacyWhy : privacyWhy // ignore: cast_nullable_to_non_nullable
as String?,privacyName: freezed == privacyName ? _self.privacyName : privacyName // ignore: cast_nullable_to_non_nullable
as String?,viewers: null == viewers ? _self.viewers : viewers // ignore: cast_nullable_to_non_nullable
as int,notes: freezed == notes ? _self.notes : notes // ignore: cast_nullable_to_non_nullable
as bool?,followsCursor: freezed == followsCursor ? _self.followsCursor : followsCursor // ignore: cast_nullable_to_non_nullable
as bool?,followsFocus: freezed == followsFocus ? _self.followsFocus : followsFocus // ignore: cast_nullable_to_non_nullable
as bool?,forwards: freezed == forwards ? _self.forwards : forwards // ignore: cast_nullable_to_non_nullable
as String?,pen: freezed == pen ? _self.pen : pen // ignore: cast_nullable_to_non_nullable
as bool?,penWhy: freezed == penWhy ? _self.penWhy : penWhy // ignore: cast_nullable_to_non_nullable
as String?,recorded: freezed == recorded ? _self.recorded : recorded // ignore: cast_nullable_to_non_nullable
as bool?,printing: freezed == printing ? _self.printing : printing // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
