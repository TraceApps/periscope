// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'help.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$HelpEvent {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'HelpEvent()';
}


}

/// @nodoc
class $HelpEventCopyWith<$Res>  {
$HelpEventCopyWith(HelpEvent _, $Res Function(HelpEvent) __);
}


/// Adds pattern-matching-related methods to [HelpEvent].
extension HelpEventPatterns on HelpEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( HelpEvent_Asking value)?  asking,TResult Function( HelpEvent_Watching value)?  watching,TResult Function( HelpEvent_Tap value)?  tap,TResult Function( HelpEvent_LongPress value)?  longPress,TResult Function( HelpEvent_Swipe value)?  swipe,TResult Function( HelpEvent_Scroll value)?  scroll,TResult Function( HelpEvent_Text value)?  text,TResult Function( HelpEvent_Key value)?  key,TResult Function( HelpEvent_Chat value)?  chat,TResult Function( HelpEvent_ChatAck value)?  chatAck,TResult Function( HelpEvent_ChatSeen value)?  chatSeen,TResult Function( HelpEvent_ChatTyping value)?  chatTyping,TResult Function( HelpEvent_ChatUnsent value)?  chatUnsent,TResult Function( HelpEvent_Received value)?  received,TResult Function( HelpEvent_Fetched value)?  fetched,TResult Function( HelpEvent_Transfers value)?  transfers,TResult Function( HelpEvent_TransferStopped value)?  transferStopped,TResult Function( HelpEvent_Point value)?  point,TResult Function( HelpEvent_Draw value)?  draw,required TResult orElse(),}){
final _that = this;
switch (_that) {
case HelpEvent_Asking() when asking != null:
return asking(_that);case HelpEvent_Watching() when watching != null:
return watching(_that);case HelpEvent_Tap() when tap != null:
return tap(_that);case HelpEvent_LongPress() when longPress != null:
return longPress(_that);case HelpEvent_Swipe() when swipe != null:
return swipe(_that);case HelpEvent_Scroll() when scroll != null:
return scroll(_that);case HelpEvent_Text() when text != null:
return text(_that);case HelpEvent_Key() when key != null:
return key(_that);case HelpEvent_Chat() when chat != null:
return chat(_that);case HelpEvent_ChatAck() when chatAck != null:
return chatAck(_that);case HelpEvent_ChatSeen() when chatSeen != null:
return chatSeen(_that);case HelpEvent_ChatTyping() when chatTyping != null:
return chatTyping(_that);case HelpEvent_ChatUnsent() when chatUnsent != null:
return chatUnsent(_that);case HelpEvent_Received() when received != null:
return received(_that);case HelpEvent_Fetched() when fetched != null:
return fetched(_that);case HelpEvent_Transfers() when transfers != null:
return transfers(_that);case HelpEvent_TransferStopped() when transferStopped != null:
return transferStopped(_that);case HelpEvent_Point() when point != null:
return point(_that);case HelpEvent_Draw() when draw != null:
return draw(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( HelpEvent_Asking value)  asking,required TResult Function( HelpEvent_Watching value)  watching,required TResult Function( HelpEvent_Tap value)  tap,required TResult Function( HelpEvent_LongPress value)  longPress,required TResult Function( HelpEvent_Swipe value)  swipe,required TResult Function( HelpEvent_Scroll value)  scroll,required TResult Function( HelpEvent_Text value)  text,required TResult Function( HelpEvent_Key value)  key,required TResult Function( HelpEvent_Chat value)  chat,required TResult Function( HelpEvent_ChatAck value)  chatAck,required TResult Function( HelpEvent_ChatSeen value)  chatSeen,required TResult Function( HelpEvent_ChatTyping value)  chatTyping,required TResult Function( HelpEvent_ChatUnsent value)  chatUnsent,required TResult Function( HelpEvent_Received value)  received,required TResult Function( HelpEvent_Fetched value)  fetched,required TResult Function( HelpEvent_Transfers value)  transfers,required TResult Function( HelpEvent_TransferStopped value)  transferStopped,required TResult Function( HelpEvent_Point value)  point,required TResult Function( HelpEvent_Draw value)  draw,}){
final _that = this;
switch (_that) {
case HelpEvent_Asking():
return asking(_that);case HelpEvent_Watching():
return watching(_that);case HelpEvent_Tap():
return tap(_that);case HelpEvent_LongPress():
return longPress(_that);case HelpEvent_Swipe():
return swipe(_that);case HelpEvent_Scroll():
return scroll(_that);case HelpEvent_Text():
return text(_that);case HelpEvent_Key():
return key(_that);case HelpEvent_Chat():
return chat(_that);case HelpEvent_ChatAck():
return chatAck(_that);case HelpEvent_ChatSeen():
return chatSeen(_that);case HelpEvent_ChatTyping():
return chatTyping(_that);case HelpEvent_ChatUnsent():
return chatUnsent(_that);case HelpEvent_Received():
return received(_that);case HelpEvent_Fetched():
return fetched(_that);case HelpEvent_Transfers():
return transfers(_that);case HelpEvent_TransferStopped():
return transferStopped(_that);case HelpEvent_Point():
return point(_that);case HelpEvent_Draw():
return draw(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( HelpEvent_Asking value)?  asking,TResult? Function( HelpEvent_Watching value)?  watching,TResult? Function( HelpEvent_Tap value)?  tap,TResult? Function( HelpEvent_LongPress value)?  longPress,TResult? Function( HelpEvent_Swipe value)?  swipe,TResult? Function( HelpEvent_Scroll value)?  scroll,TResult? Function( HelpEvent_Text value)?  text,TResult? Function( HelpEvent_Key value)?  key,TResult? Function( HelpEvent_Chat value)?  chat,TResult? Function( HelpEvent_ChatAck value)?  chatAck,TResult? Function( HelpEvent_ChatSeen value)?  chatSeen,TResult? Function( HelpEvent_ChatTyping value)?  chatTyping,TResult? Function( HelpEvent_ChatUnsent value)?  chatUnsent,TResult? Function( HelpEvent_Received value)?  received,TResult? Function( HelpEvent_Fetched value)?  fetched,TResult? Function( HelpEvent_Transfers value)?  transfers,TResult? Function( HelpEvent_TransferStopped value)?  transferStopped,TResult? Function( HelpEvent_Point value)?  point,TResult? Function( HelpEvent_Draw value)?  draw,}){
final _that = this;
switch (_that) {
case HelpEvent_Asking() when asking != null:
return asking(_that);case HelpEvent_Watching() when watching != null:
return watching(_that);case HelpEvent_Tap() when tap != null:
return tap(_that);case HelpEvent_LongPress() when longPress != null:
return longPress(_that);case HelpEvent_Swipe() when swipe != null:
return swipe(_that);case HelpEvent_Scroll() when scroll != null:
return scroll(_that);case HelpEvent_Text() when text != null:
return text(_that);case HelpEvent_Key() when key != null:
return key(_that);case HelpEvent_Chat() when chat != null:
return chat(_that);case HelpEvent_ChatAck() when chatAck != null:
return chatAck(_that);case HelpEvent_ChatSeen() when chatSeen != null:
return chatSeen(_that);case HelpEvent_ChatTyping() when chatTyping != null:
return chatTyping(_that);case HelpEvent_ChatUnsent() when chatUnsent != null:
return chatUnsent(_that);case HelpEvent_Received() when received != null:
return received(_that);case HelpEvent_Fetched() when fetched != null:
return fetched(_that);case HelpEvent_Transfers() when transfers != null:
return transfers(_that);case HelpEvent_TransferStopped() when transferStopped != null:
return transferStopped(_that);case HelpEvent_Point() when point != null:
return point(_that);case HelpEvent_Draw() when draw != null:
return draw(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String by,  String code)?  asking,TResult Function( String? by,  bool viewOnly)?  watching,TResult Function( double x,  double y)?  tap,TResult Function( double x,  double y,  int ms)?  longPress,TResult Function( Float64List xs,  Float64List ys,  int ms)?  swipe,TResult Function( double x,  double y,  int dx,  int dy)?  scroll,TResult Function( String text)?  text,TResult Function( String key)?  key,TResult Function( String id,  String from,  String text,  BigInt at)?  chat,TResult Function( String id)?  chatAck,TResult Function( String id)?  chatSeen,TResult Function( bool typing)?  chatTyping,TResult Function( String id)?  chatUnsent,TResult Function( String path)?  received,TResult Function( int id,  String path)?  fetched,TResult Function( List<HelpTransfer> transfers)?  transfers,TResult Function( int id)?  transferStopped,TResult Function( double x,  double y)?  point,TResult Function( String json)?  draw,required TResult orElse(),}) {final _that = this;
switch (_that) {
case HelpEvent_Asking() when asking != null:
return asking(_that.by,_that.code);case HelpEvent_Watching() when watching != null:
return watching(_that.by,_that.viewOnly);case HelpEvent_Tap() when tap != null:
return tap(_that.x,_that.y);case HelpEvent_LongPress() when longPress != null:
return longPress(_that.x,_that.y,_that.ms);case HelpEvent_Swipe() when swipe != null:
return swipe(_that.xs,_that.ys,_that.ms);case HelpEvent_Scroll() when scroll != null:
return scroll(_that.x,_that.y,_that.dx,_that.dy);case HelpEvent_Text() when text != null:
return text(_that.text);case HelpEvent_Key() when key != null:
return key(_that.key);case HelpEvent_Chat() when chat != null:
return chat(_that.id,_that.from,_that.text,_that.at);case HelpEvent_ChatAck() when chatAck != null:
return chatAck(_that.id);case HelpEvent_ChatSeen() when chatSeen != null:
return chatSeen(_that.id);case HelpEvent_ChatTyping() when chatTyping != null:
return chatTyping(_that.typing);case HelpEvent_ChatUnsent() when chatUnsent != null:
return chatUnsent(_that.id);case HelpEvent_Received() when received != null:
return received(_that.path);case HelpEvent_Fetched() when fetched != null:
return fetched(_that.id,_that.path);case HelpEvent_Transfers() when transfers != null:
return transfers(_that.transfers);case HelpEvent_TransferStopped() when transferStopped != null:
return transferStopped(_that.id);case HelpEvent_Point() when point != null:
return point(_that.x,_that.y);case HelpEvent_Draw() when draw != null:
return draw(_that.json);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String by,  String code)  asking,required TResult Function( String? by,  bool viewOnly)  watching,required TResult Function( double x,  double y)  tap,required TResult Function( double x,  double y,  int ms)  longPress,required TResult Function( Float64List xs,  Float64List ys,  int ms)  swipe,required TResult Function( double x,  double y,  int dx,  int dy)  scroll,required TResult Function( String text)  text,required TResult Function( String key)  key,required TResult Function( String id,  String from,  String text,  BigInt at)  chat,required TResult Function( String id)  chatAck,required TResult Function( String id)  chatSeen,required TResult Function( bool typing)  chatTyping,required TResult Function( String id)  chatUnsent,required TResult Function( String path)  received,required TResult Function( int id,  String path)  fetched,required TResult Function( List<HelpTransfer> transfers)  transfers,required TResult Function( int id)  transferStopped,required TResult Function( double x,  double y)  point,required TResult Function( String json)  draw,}) {final _that = this;
switch (_that) {
case HelpEvent_Asking():
return asking(_that.by,_that.code);case HelpEvent_Watching():
return watching(_that.by,_that.viewOnly);case HelpEvent_Tap():
return tap(_that.x,_that.y);case HelpEvent_LongPress():
return longPress(_that.x,_that.y,_that.ms);case HelpEvent_Swipe():
return swipe(_that.xs,_that.ys,_that.ms);case HelpEvent_Scroll():
return scroll(_that.x,_that.y,_that.dx,_that.dy);case HelpEvent_Text():
return text(_that.text);case HelpEvent_Key():
return key(_that.key);case HelpEvent_Chat():
return chat(_that.id,_that.from,_that.text,_that.at);case HelpEvent_ChatAck():
return chatAck(_that.id);case HelpEvent_ChatSeen():
return chatSeen(_that.id);case HelpEvent_ChatTyping():
return chatTyping(_that.typing);case HelpEvent_ChatUnsent():
return chatUnsent(_that.id);case HelpEvent_Received():
return received(_that.path);case HelpEvent_Fetched():
return fetched(_that.id,_that.path);case HelpEvent_Transfers():
return transfers(_that.transfers);case HelpEvent_TransferStopped():
return transferStopped(_that.id);case HelpEvent_Point():
return point(_that.x,_that.y);case HelpEvent_Draw():
return draw(_that.json);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String by,  String code)?  asking,TResult? Function( String? by,  bool viewOnly)?  watching,TResult? Function( double x,  double y)?  tap,TResult? Function( double x,  double y,  int ms)?  longPress,TResult? Function( Float64List xs,  Float64List ys,  int ms)?  swipe,TResult? Function( double x,  double y,  int dx,  int dy)?  scroll,TResult? Function( String text)?  text,TResult? Function( String key)?  key,TResult? Function( String id,  String from,  String text,  BigInt at)?  chat,TResult? Function( String id)?  chatAck,TResult? Function( String id)?  chatSeen,TResult? Function( bool typing)?  chatTyping,TResult? Function( String id)?  chatUnsent,TResult? Function( String path)?  received,TResult? Function( int id,  String path)?  fetched,TResult? Function( List<HelpTransfer> transfers)?  transfers,TResult? Function( int id)?  transferStopped,TResult? Function( double x,  double y)?  point,TResult? Function( String json)?  draw,}) {final _that = this;
switch (_that) {
case HelpEvent_Asking() when asking != null:
return asking(_that.by,_that.code);case HelpEvent_Watching() when watching != null:
return watching(_that.by,_that.viewOnly);case HelpEvent_Tap() when tap != null:
return tap(_that.x,_that.y);case HelpEvent_LongPress() when longPress != null:
return longPress(_that.x,_that.y,_that.ms);case HelpEvent_Swipe() when swipe != null:
return swipe(_that.xs,_that.ys,_that.ms);case HelpEvent_Scroll() when scroll != null:
return scroll(_that.x,_that.y,_that.dx,_that.dy);case HelpEvent_Text() when text != null:
return text(_that.text);case HelpEvent_Key() when key != null:
return key(_that.key);case HelpEvent_Chat() when chat != null:
return chat(_that.id,_that.from,_that.text,_that.at);case HelpEvent_ChatAck() when chatAck != null:
return chatAck(_that.id);case HelpEvent_ChatSeen() when chatSeen != null:
return chatSeen(_that.id);case HelpEvent_ChatTyping() when chatTyping != null:
return chatTyping(_that.typing);case HelpEvent_ChatUnsent() when chatUnsent != null:
return chatUnsent(_that.id);case HelpEvent_Received() when received != null:
return received(_that.path);case HelpEvent_Fetched() when fetched != null:
return fetched(_that.id,_that.path);case HelpEvent_Transfers() when transfers != null:
return transfers(_that.transfers);case HelpEvent_TransferStopped() when transferStopped != null:
return transferStopped(_that.id);case HelpEvent_Point() when point != null:
return point(_that.x,_that.y);case HelpEvent_Draw() when draw != null:
return draw(_that.json);case _:
  return null;

}
}

}

/// @nodoc


class HelpEvent_Asking extends HelpEvent {
  const HelpEvent_Asking({required this.by, required this.code}): super._();
  

 final  String by;
 final  String code;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_AskingCopyWith<HelpEvent_Asking> get copyWith => _$HelpEvent_AskingCopyWithImpl<HelpEvent_Asking>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Asking&&(identical(other.by, by) || other.by == by)&&(identical(other.code, code) || other.code == code));
}


@override
int get hashCode {
    return Object.hash(runtimeType,by,code);
}

@override
String toString() {
    return 'HelpEvent.asking(by: $by, code: $code)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_AskingCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_AskingCopyWith(HelpEvent_Asking value, $Res Function(HelpEvent_Asking) _then) = _$HelpEvent_AskingCopyWithImpl;
@useResult
$Res call({
 String by, String code
});




}
/// @nodoc
class _$HelpEvent_AskingCopyWithImpl<$Res>
    implements $HelpEvent_AskingCopyWith<$Res> {
  _$HelpEvent_AskingCopyWithImpl(this._self, this._then);

  final HelpEvent_Asking _self;
  final $Res Function(HelpEvent_Asking) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? by = null,Object? code = null,}) {
  return _then(HelpEvent_Asking(
by: null == by ? _self.by : by // ignore: cast_nullable_to_non_nullable
as String,code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Watching extends HelpEvent {
  const HelpEvent_Watching({this.by, required this.viewOnly}): super._();
  

 final  String? by;
 final  bool viewOnly;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_WatchingCopyWith<HelpEvent_Watching> get copyWith => _$HelpEvent_WatchingCopyWithImpl<HelpEvent_Watching>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Watching&&(identical(other.by, by) || other.by == by)&&(identical(other.viewOnly, viewOnly) || other.viewOnly == viewOnly));
}


@override
int get hashCode {
    return Object.hash(runtimeType,by,viewOnly);
}

@override
String toString() {
    return 'HelpEvent.watching(by: $by, viewOnly: $viewOnly)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_WatchingCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_WatchingCopyWith(HelpEvent_Watching value, $Res Function(HelpEvent_Watching) _then) = _$HelpEvent_WatchingCopyWithImpl;
@useResult
$Res call({
 String? by, bool viewOnly
});




}
/// @nodoc
class _$HelpEvent_WatchingCopyWithImpl<$Res>
    implements $HelpEvent_WatchingCopyWith<$Res> {
  _$HelpEvent_WatchingCopyWithImpl(this._self, this._then);

  final HelpEvent_Watching _self;
  final $Res Function(HelpEvent_Watching) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? by = freezed,Object? viewOnly = null,}) {
  return _then(HelpEvent_Watching(
by: freezed == by ? _self.by : by // ignore: cast_nullable_to_non_nullable
as String?,viewOnly: null == viewOnly ? _self.viewOnly : viewOnly // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class HelpEvent_Tap extends HelpEvent {
  const HelpEvent_Tap({required this.x, required this.y}): super._();
  

 final  double x;
 final  double y;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_TapCopyWith<HelpEvent_Tap> get copyWith => _$HelpEvent_TapCopyWithImpl<HelpEvent_Tap>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Tap&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode {
    return Object.hash(runtimeType,x,y);
}

@override
String toString() {
    return 'HelpEvent.tap(x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_TapCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_TapCopyWith(HelpEvent_Tap value, $Res Function(HelpEvent_Tap) _then) = _$HelpEvent_TapCopyWithImpl;
@useResult
$Res call({
 double x, double y
});




}
/// @nodoc
class _$HelpEvent_TapCopyWithImpl<$Res>
    implements $HelpEvent_TapCopyWith<$Res> {
  _$HelpEvent_TapCopyWithImpl(this._self, this._then);

  final HelpEvent_Tap _self;
  final $Res Function(HelpEvent_Tap) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,}) {
  return _then(HelpEvent_Tap(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class HelpEvent_LongPress extends HelpEvent {
  const HelpEvent_LongPress({required this.x, required this.y, required this.ms}): super._();
  

 final  double x;
 final  double y;
 final  int ms;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_LongPressCopyWith<HelpEvent_LongPress> get copyWith => _$HelpEvent_LongPressCopyWithImpl<HelpEvent_LongPress>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_LongPress&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y)&&(identical(other.ms, ms) || other.ms == ms));
}


@override
int get hashCode {
    return Object.hash(runtimeType,x,y,ms);
}

@override
String toString() {
    return 'HelpEvent.longPress(x: $x, y: $y, ms: $ms)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_LongPressCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_LongPressCopyWith(HelpEvent_LongPress value, $Res Function(HelpEvent_LongPress) _then) = _$HelpEvent_LongPressCopyWithImpl;
@useResult
$Res call({
 double x, double y, int ms
});




}
/// @nodoc
class _$HelpEvent_LongPressCopyWithImpl<$Res>
    implements $HelpEvent_LongPressCopyWith<$Res> {
  _$HelpEvent_LongPressCopyWithImpl(this._self, this._then);

  final HelpEvent_LongPress _self;
  final $Res Function(HelpEvent_LongPress) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,Object? ms = null,}) {
  return _then(HelpEvent_LongPress(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,ms: null == ms ? _self.ms : ms // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class HelpEvent_Swipe extends HelpEvent {
  const HelpEvent_Swipe({required this.xs, required this.ys, required this.ms}): super._();
  

 final  Float64List xs;
 final  Float64List ys;
 final  int ms;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_SwipeCopyWith<HelpEvent_Swipe> get copyWith => _$HelpEvent_SwipeCopyWithImpl<HelpEvent_Swipe>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Swipe&&const DeepCollectionEquality().equals(other.xs, xs)&&const DeepCollectionEquality().equals(other.ys, ys)&&(identical(other.ms, ms) || other.ms == ms));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(xs),const DeepCollectionEquality().hash(ys),ms);
}

@override
String toString() {
    return 'HelpEvent.swipe(xs: $xs, ys: $ys, ms: $ms)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_SwipeCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_SwipeCopyWith(HelpEvent_Swipe value, $Res Function(HelpEvent_Swipe) _then) = _$HelpEvent_SwipeCopyWithImpl;
@useResult
$Res call({
 Float64List xs, Float64List ys, int ms
});




}
/// @nodoc
class _$HelpEvent_SwipeCopyWithImpl<$Res>
    implements $HelpEvent_SwipeCopyWith<$Res> {
  _$HelpEvent_SwipeCopyWithImpl(this._self, this._then);

  final HelpEvent_Swipe _self;
  final $Res Function(HelpEvent_Swipe) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? xs = null,Object? ys = null,Object? ms = null,}) {
  return _then(HelpEvent_Swipe(
xs: null == xs ? _self.xs : xs // ignore: cast_nullable_to_non_nullable
as Float64List,ys: null == ys ? _self.ys : ys // ignore: cast_nullable_to_non_nullable
as Float64List,ms: null == ms ? _self.ms : ms // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class HelpEvent_Scroll extends HelpEvent {
  const HelpEvent_Scroll({required this.x, required this.y, required this.dx, required this.dy}): super._();
  

 final  double x;
 final  double y;
 final  int dx;
 final  int dy;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ScrollCopyWith<HelpEvent_Scroll> get copyWith => _$HelpEvent_ScrollCopyWithImpl<HelpEvent_Scroll>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Scroll&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y)&&(identical(other.dx, dx) || other.dx == dx)&&(identical(other.dy, dy) || other.dy == dy));
}


@override
int get hashCode {
    return Object.hash(runtimeType,x,y,dx,dy);
}

@override
String toString() {
    return 'HelpEvent.scroll(x: $x, y: $y, dx: $dx, dy: $dy)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ScrollCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ScrollCopyWith(HelpEvent_Scroll value, $Res Function(HelpEvent_Scroll) _then) = _$HelpEvent_ScrollCopyWithImpl;
@useResult
$Res call({
 double x, double y, int dx, int dy
});




}
/// @nodoc
class _$HelpEvent_ScrollCopyWithImpl<$Res>
    implements $HelpEvent_ScrollCopyWith<$Res> {
  _$HelpEvent_ScrollCopyWithImpl(this._self, this._then);

  final HelpEvent_Scroll _self;
  final $Res Function(HelpEvent_Scroll) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,Object? dx = null,Object? dy = null,}) {
  return _then(HelpEvent_Scroll(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,dx: null == dx ? _self.dx : dx // ignore: cast_nullable_to_non_nullable
as int,dy: null == dy ? _self.dy : dy // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class HelpEvent_Text extends HelpEvent {
  const HelpEvent_Text({required this.text}): super._();
  

 final  String text;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_TextCopyWith<HelpEvent_Text> get copyWith => _$HelpEvent_TextCopyWithImpl<HelpEvent_Text>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Text&&(identical(other.text, text) || other.text == text));
}


@override
int get hashCode {
    return Object.hash(runtimeType,text);
}

@override
String toString() {
    return 'HelpEvent.text(text: $text)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_TextCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_TextCopyWith(HelpEvent_Text value, $Res Function(HelpEvent_Text) _then) = _$HelpEvent_TextCopyWithImpl;
@useResult
$Res call({
 String text
});




}
/// @nodoc
class _$HelpEvent_TextCopyWithImpl<$Res>
    implements $HelpEvent_TextCopyWith<$Res> {
  _$HelpEvent_TextCopyWithImpl(this._self, this._then);

  final HelpEvent_Text _self;
  final $Res Function(HelpEvent_Text) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? text = null,}) {
  return _then(HelpEvent_Text(
text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Key extends HelpEvent {
  const HelpEvent_Key({required this.key}): super._();
  

 final  String key;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_KeyCopyWith<HelpEvent_Key> get copyWith => _$HelpEvent_KeyCopyWithImpl<HelpEvent_Key>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Key&&(identical(other.key, key) || other.key == key));
}


@override
int get hashCode {
    return Object.hash(runtimeType,key);
}

@override
String toString() {
    return 'HelpEvent.key(key: $key)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_KeyCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_KeyCopyWith(HelpEvent_Key value, $Res Function(HelpEvent_Key) _then) = _$HelpEvent_KeyCopyWithImpl;
@useResult
$Res call({
 String key
});




}
/// @nodoc
class _$HelpEvent_KeyCopyWithImpl<$Res>
    implements $HelpEvent_KeyCopyWith<$Res> {
  _$HelpEvent_KeyCopyWithImpl(this._self, this._then);

  final HelpEvent_Key _self;
  final $Res Function(HelpEvent_Key) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? key = null,}) {
  return _then(HelpEvent_Key(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Chat extends HelpEvent {
  const HelpEvent_Chat({required this.id, required this.from, required this.text, required this.at}): super._();
  

 final  String id;
 final  String from;
 final  String text;
 final  BigInt at;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ChatCopyWith<HelpEvent_Chat> get copyWith => _$HelpEvent_ChatCopyWithImpl<HelpEvent_Chat>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Chat&&(identical(other.id, id) || other.id == id)&&(identical(other.from, from) || other.from == from)&&(identical(other.text, text) || other.text == text)&&(identical(other.at, at) || other.at == at));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,from,text,at);
}

@override
String toString() {
    return 'HelpEvent.chat(id: $id, from: $from, text: $text, at: $at)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ChatCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ChatCopyWith(HelpEvent_Chat value, $Res Function(HelpEvent_Chat) _then) = _$HelpEvent_ChatCopyWithImpl;
@useResult
$Res call({
 String id, String from, String text, BigInt at
});




}
/// @nodoc
class _$HelpEvent_ChatCopyWithImpl<$Res>
    implements $HelpEvent_ChatCopyWith<$Res> {
  _$HelpEvent_ChatCopyWithImpl(this._self, this._then);

  final HelpEvent_Chat _self;
  final $Res Function(HelpEvent_Chat) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,Object? from = null,Object? text = null,Object? at = null,}) {
  return _then(HelpEvent_Chat(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,from: null == from ? _self.from : from // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,at: null == at ? _self.at : at // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class HelpEvent_ChatAck extends HelpEvent {
  const HelpEvent_ChatAck({required this.id}): super._();
  

 final  String id;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ChatAckCopyWith<HelpEvent_ChatAck> get copyWith => _$HelpEvent_ChatAckCopyWithImpl<HelpEvent_ChatAck>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_ChatAck&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'HelpEvent.chatAck(id: $id)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ChatAckCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ChatAckCopyWith(HelpEvent_ChatAck value, $Res Function(HelpEvent_ChatAck) _then) = _$HelpEvent_ChatAckCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$HelpEvent_ChatAckCopyWithImpl<$Res>
    implements $HelpEvent_ChatAckCopyWith<$Res> {
  _$HelpEvent_ChatAckCopyWithImpl(this._self, this._then);

  final HelpEvent_ChatAck _self;
  final $Res Function(HelpEvent_ChatAck) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(HelpEvent_ChatAck(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_ChatSeen extends HelpEvent {
  const HelpEvent_ChatSeen({required this.id}): super._();
  

 final  String id;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ChatSeenCopyWith<HelpEvent_ChatSeen> get copyWith => _$HelpEvent_ChatSeenCopyWithImpl<HelpEvent_ChatSeen>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_ChatSeen&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'HelpEvent.chatSeen(id: $id)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ChatSeenCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ChatSeenCopyWith(HelpEvent_ChatSeen value, $Res Function(HelpEvent_ChatSeen) _then) = _$HelpEvent_ChatSeenCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$HelpEvent_ChatSeenCopyWithImpl<$Res>
    implements $HelpEvent_ChatSeenCopyWith<$Res> {
  _$HelpEvent_ChatSeenCopyWithImpl(this._self, this._then);

  final HelpEvent_ChatSeen _self;
  final $Res Function(HelpEvent_ChatSeen) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(HelpEvent_ChatSeen(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_ChatTyping extends HelpEvent {
  const HelpEvent_ChatTyping({required this.typing}): super._();
  

 final  bool typing;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ChatTypingCopyWith<HelpEvent_ChatTyping> get copyWith => _$HelpEvent_ChatTypingCopyWithImpl<HelpEvent_ChatTyping>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_ChatTyping&&(identical(other.typing, typing) || other.typing == typing));
}


@override
int get hashCode {
    return Object.hash(runtimeType,typing);
}

@override
String toString() {
    return 'HelpEvent.chatTyping(typing: $typing)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ChatTypingCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ChatTypingCopyWith(HelpEvent_ChatTyping value, $Res Function(HelpEvent_ChatTyping) _then) = _$HelpEvent_ChatTypingCopyWithImpl;
@useResult
$Res call({
 bool typing
});




}
/// @nodoc
class _$HelpEvent_ChatTypingCopyWithImpl<$Res>
    implements $HelpEvent_ChatTypingCopyWith<$Res> {
  _$HelpEvent_ChatTypingCopyWithImpl(this._self, this._then);

  final HelpEvent_ChatTyping _self;
  final $Res Function(HelpEvent_ChatTyping) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? typing = null,}) {
  return _then(HelpEvent_ChatTyping(
typing: null == typing ? _self.typing : typing // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class HelpEvent_ChatUnsent extends HelpEvent {
  const HelpEvent_ChatUnsent({required this.id}): super._();
  

 final  String id;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ChatUnsentCopyWith<HelpEvent_ChatUnsent> get copyWith => _$HelpEvent_ChatUnsentCopyWithImpl<HelpEvent_ChatUnsent>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_ChatUnsent&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'HelpEvent.chatUnsent(id: $id)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ChatUnsentCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ChatUnsentCopyWith(HelpEvent_ChatUnsent value, $Res Function(HelpEvent_ChatUnsent) _then) = _$HelpEvent_ChatUnsentCopyWithImpl;
@useResult
$Res call({
 String id
});




}
/// @nodoc
class _$HelpEvent_ChatUnsentCopyWithImpl<$Res>
    implements $HelpEvent_ChatUnsentCopyWith<$Res> {
  _$HelpEvent_ChatUnsentCopyWithImpl(this._self, this._then);

  final HelpEvent_ChatUnsent _self;
  final $Res Function(HelpEvent_ChatUnsent) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(HelpEvent_ChatUnsent(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Received extends HelpEvent {
  const HelpEvent_Received({required this.path}): super._();
  

 final  String path;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_ReceivedCopyWith<HelpEvent_Received> get copyWith => _$HelpEvent_ReceivedCopyWithImpl<HelpEvent_Received>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Received&&(identical(other.path, path) || other.path == path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,path);
}

@override
String toString() {
    return 'HelpEvent.received(path: $path)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_ReceivedCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_ReceivedCopyWith(HelpEvent_Received value, $Res Function(HelpEvent_Received) _then) = _$HelpEvent_ReceivedCopyWithImpl;
@useResult
$Res call({
 String path
});




}
/// @nodoc
class _$HelpEvent_ReceivedCopyWithImpl<$Res>
    implements $HelpEvent_ReceivedCopyWith<$Res> {
  _$HelpEvent_ReceivedCopyWithImpl(this._self, this._then);

  final HelpEvent_Received _self;
  final $Res Function(HelpEvent_Received) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? path = null,}) {
  return _then(HelpEvent_Received(
path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Fetched extends HelpEvent {
  const HelpEvent_Fetched({required this.id, required this.path}): super._();
  

 final  int id;
 final  String path;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_FetchedCopyWith<HelpEvent_Fetched> get copyWith => _$HelpEvent_FetchedCopyWithImpl<HelpEvent_Fetched>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Fetched&&(identical(other.id, id) || other.id == id)&&(identical(other.path, path) || other.path == path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id,path);
}

@override
String toString() {
    return 'HelpEvent.fetched(id: $id, path: $path)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_FetchedCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_FetchedCopyWith(HelpEvent_Fetched value, $Res Function(HelpEvent_Fetched) _then) = _$HelpEvent_FetchedCopyWithImpl;
@useResult
$Res call({
 int id, String path
});




}
/// @nodoc
class _$HelpEvent_FetchedCopyWithImpl<$Res>
    implements $HelpEvent_FetchedCopyWith<$Res> {
  _$HelpEvent_FetchedCopyWithImpl(this._self, this._then);

  final HelpEvent_Fetched _self;
  final $Res Function(HelpEvent_Fetched) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,Object? path = null,}) {
  return _then(HelpEvent_Fetched(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class HelpEvent_Transfers extends HelpEvent {
  const HelpEvent_Transfers({required  List<HelpTransfer> transfers}): _transfers = transfers,super._();
  

 final  List<HelpTransfer> _transfers;
 List<HelpTransfer> get transfers {
  if (_transfers is EqualUnmodifiableListView) return _transfers;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_transfers);
}


/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_TransfersCopyWith<HelpEvent_Transfers> get copyWith => _$HelpEvent_TransfersCopyWithImpl<HelpEvent_Transfers>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Transfers&&const DeepCollectionEquality().equals(other.transfers, _transfers));
}


@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_transfers));
}

@override
String toString() {
    return 'HelpEvent.transfers(transfers: $transfers)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_TransfersCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_TransfersCopyWith(HelpEvent_Transfers value, $Res Function(HelpEvent_Transfers) _then) = _$HelpEvent_TransfersCopyWithImpl;
@useResult
$Res call({
 List<HelpTransfer> transfers
});




}
/// @nodoc
class _$HelpEvent_TransfersCopyWithImpl<$Res>
    implements $HelpEvent_TransfersCopyWith<$Res> {
  _$HelpEvent_TransfersCopyWithImpl(this._self, this._then);

  final HelpEvent_Transfers _self;
  final $Res Function(HelpEvent_Transfers) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? transfers = null,}) {
  return _then(HelpEvent_Transfers(
transfers: null == transfers ? _self._transfers : transfers // ignore: cast_nullable_to_non_nullable
as List<HelpTransfer>,
  ));
}


}

/// @nodoc


class HelpEvent_TransferStopped extends HelpEvent {
  const HelpEvent_TransferStopped({required this.id}): super._();
  

 final  int id;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_TransferStoppedCopyWith<HelpEvent_TransferStopped> get copyWith => _$HelpEvent_TransferStoppedCopyWithImpl<HelpEvent_TransferStopped>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_TransferStopped&&(identical(other.id, id) || other.id == id));
}


@override
int get hashCode {
    return Object.hash(runtimeType,id);
}

@override
String toString() {
    return 'HelpEvent.transferStopped(id: $id)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_TransferStoppedCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_TransferStoppedCopyWith(HelpEvent_TransferStopped value, $Res Function(HelpEvent_TransferStopped) _then) = _$HelpEvent_TransferStoppedCopyWithImpl;
@useResult
$Res call({
 int id
});




}
/// @nodoc
class _$HelpEvent_TransferStoppedCopyWithImpl<$Res>
    implements $HelpEvent_TransferStoppedCopyWith<$Res> {
  _$HelpEvent_TransferStoppedCopyWithImpl(this._self, this._then);

  final HelpEvent_TransferStopped _self;
  final $Res Function(HelpEvent_TransferStopped) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? id = null,}) {
  return _then(HelpEvent_TransferStopped(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class HelpEvent_Point extends HelpEvent {
  const HelpEvent_Point({required this.x, required this.y}): super._();
  

 final  double x;
 final  double y;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_PointCopyWith<HelpEvent_Point> get copyWith => _$HelpEvent_PointCopyWithImpl<HelpEvent_Point>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Point&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode {
    return Object.hash(runtimeType,x,y);
}

@override
String toString() {
    return 'HelpEvent.point(x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_PointCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_PointCopyWith(HelpEvent_Point value, $Res Function(HelpEvent_Point) _then) = _$HelpEvent_PointCopyWithImpl;
@useResult
$Res call({
 double x, double y
});




}
/// @nodoc
class _$HelpEvent_PointCopyWithImpl<$Res>
    implements $HelpEvent_PointCopyWith<$Res> {
  _$HelpEvent_PointCopyWithImpl(this._self, this._then);

  final HelpEvent_Point _self;
  final $Res Function(HelpEvent_Point) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,}) {
  return _then(HelpEvent_Point(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class HelpEvent_Draw extends HelpEvent {
  const HelpEvent_Draw({required this.json}): super._();
  

 final  String json;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$HelpEvent_DrawCopyWith<HelpEvent_Draw> get copyWith => _$HelpEvent_DrawCopyWithImpl<HelpEvent_Draw>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is HelpEvent_Draw&&(identical(other.json, json) || other.json == json));
}


@override
int get hashCode {
    return Object.hash(runtimeType,json);
}

@override
String toString() {
    return 'HelpEvent.draw(json: $json)';
}


}

/// @nodoc
abstract mixin class $HelpEvent_DrawCopyWith<$Res> implements $HelpEventCopyWith<$Res> {
  factory $HelpEvent_DrawCopyWith(HelpEvent_Draw value, $Res Function(HelpEvent_Draw) _then) = _$HelpEvent_DrawCopyWithImpl;
@useResult
$Res call({
 String json
});




}
/// @nodoc
class _$HelpEvent_DrawCopyWithImpl<$Res>
    implements $HelpEvent_DrawCopyWith<$Res> {
  _$HelpEvent_DrawCopyWithImpl(this._self, this._then);

  final HelpEvent_Draw _self;
  final $Res Function(HelpEvent_Draw) _then;

/// Create a copy of HelpEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? json = null,}) {
  return _then(HelpEvent_Draw(
json: null == json ? _self.json : json // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
