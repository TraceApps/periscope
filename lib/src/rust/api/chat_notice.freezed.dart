// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'chat_notice.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ChatNoticeEvent {

 String get key;
/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatNoticeEventCopyWith<ChatNoticeEvent> get copyWith => _$ChatNoticeEventCopyWithImpl<ChatNoticeEvent>(this as ChatNoticeEvent, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as ChatNoticeEvent;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatNoticeEvent&&(identical(other.key, _this.key) || other.key == _this.key));
}


@override
int get hashCode {
  final _this = this as ChatNoticeEvent;
  return Object.hash(runtimeType,_this.key);
}

@override
String toString() {
  final _this = this as ChatNoticeEvent;
  return 'ChatNoticeEvent(key: ${_this.key})';
}


}

/// @nodoc
abstract mixin class $ChatNoticeEventCopyWith<$Res>  {
  factory $ChatNoticeEventCopyWith(ChatNoticeEvent value, $Res Function(ChatNoticeEvent) _then) = _$ChatNoticeEventCopyWithImpl;
@useResult
$Res call({
 String key
});




}
/// @nodoc
class _$ChatNoticeEventCopyWithImpl<$Res>
    implements $ChatNoticeEventCopyWith<$Res> {
  _$ChatNoticeEventCopyWithImpl(this._self, this._then);

  final ChatNoticeEvent _self;
  final $Res Function(ChatNoticeEvent) _then;

/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? key = null,}) {
  return _then(_self.copyWith(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [ChatNoticeEvent].
extension ChatNoticeEventPatterns on ChatNoticeEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ChatNoticeEvent_Open value)?  open,TResult Function( ChatNoticeEvent_Reply value)?  reply,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ChatNoticeEvent_Open() when open != null:
return open(_that);case ChatNoticeEvent_Reply() when reply != null:
return reply(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ChatNoticeEvent_Open value)  open,required TResult Function( ChatNoticeEvent_Reply value)  reply,}){
final _that = this;
switch (_that) {
case ChatNoticeEvent_Open():
return open(_that);case ChatNoticeEvent_Reply():
return reply(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ChatNoticeEvent_Open value)?  open,TResult? Function( ChatNoticeEvent_Reply value)?  reply,}){
final _that = this;
switch (_that) {
case ChatNoticeEvent_Open() when open != null:
return open(_that);case ChatNoticeEvent_Reply() when reply != null:
return reply(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String key,  String? token)?  open,TResult Function( String key,  String text)?  reply,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ChatNoticeEvent_Open() when open != null:
return open(_that.key,_that.token);case ChatNoticeEvent_Reply() when reply != null:
return reply(_that.key,_that.text);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String key,  String? token)  open,required TResult Function( String key,  String text)  reply,}) {final _that = this;
switch (_that) {
case ChatNoticeEvent_Open():
return open(_that.key,_that.token);case ChatNoticeEvent_Reply():
return reply(_that.key,_that.text);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String key,  String? token)?  open,TResult? Function( String key,  String text)?  reply,}) {final _that = this;
switch (_that) {
case ChatNoticeEvent_Open() when open != null:
return open(_that.key,_that.token);case ChatNoticeEvent_Reply() when reply != null:
return reply(_that.key,_that.text);case _:
  return null;

}
}

}

/// @nodoc


class ChatNoticeEvent_Open extends ChatNoticeEvent {
  const ChatNoticeEvent_Open({required this.key, this.token}): super._();
  

@override final  String key;
 final  String? token;

/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatNoticeEvent_OpenCopyWith<ChatNoticeEvent_Open> get copyWith => _$ChatNoticeEvent_OpenCopyWithImpl<ChatNoticeEvent_Open>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatNoticeEvent_Open&&(identical(other.key, key) || other.key == key)&&(identical(other.token, token) || other.token == token));
}


@override
int get hashCode {
    return Object.hash(runtimeType,key,token);
}

@override
String toString() {
    return 'ChatNoticeEvent.open(key: $key, token: $token)';
}


}

/// @nodoc
abstract mixin class $ChatNoticeEvent_OpenCopyWith<$Res> implements $ChatNoticeEventCopyWith<$Res> {
  factory $ChatNoticeEvent_OpenCopyWith(ChatNoticeEvent_Open value, $Res Function(ChatNoticeEvent_Open) _then) = _$ChatNoticeEvent_OpenCopyWithImpl;
@override @useResult
$Res call({
 String key, String? token
});




}
/// @nodoc
class _$ChatNoticeEvent_OpenCopyWithImpl<$Res>
    implements $ChatNoticeEvent_OpenCopyWith<$Res> {
  _$ChatNoticeEvent_OpenCopyWithImpl(this._self, this._then);

  final ChatNoticeEvent_Open _self;
  final $Res Function(ChatNoticeEvent_Open) _then;

/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? key = null,Object? token = freezed,}) {
  return _then(ChatNoticeEvent_Open(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,token: freezed == token ? _self.token : token // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class ChatNoticeEvent_Reply extends ChatNoticeEvent {
  const ChatNoticeEvent_Reply({required this.key, required this.text}): super._();
  

@override final  String key;
 final  String text;

/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ChatNoticeEvent_ReplyCopyWith<ChatNoticeEvent_Reply> get copyWith => _$ChatNoticeEvent_ReplyCopyWithImpl<ChatNoticeEvent_Reply>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is ChatNoticeEvent_Reply&&(identical(other.key, key) || other.key == key)&&(identical(other.text, text) || other.text == text));
}


@override
int get hashCode {
    return Object.hash(runtimeType,key,text);
}

@override
String toString() {
    return 'ChatNoticeEvent.reply(key: $key, text: $text)';
}


}

/// @nodoc
abstract mixin class $ChatNoticeEvent_ReplyCopyWith<$Res> implements $ChatNoticeEventCopyWith<$Res> {
  factory $ChatNoticeEvent_ReplyCopyWith(ChatNoticeEvent_Reply value, $Res Function(ChatNoticeEvent_Reply) _then) = _$ChatNoticeEvent_ReplyCopyWithImpl;
@override @useResult
$Res call({
 String key, String text
});




}
/// @nodoc
class _$ChatNoticeEvent_ReplyCopyWithImpl<$Res>
    implements $ChatNoticeEvent_ReplyCopyWith<$Res> {
  _$ChatNoticeEvent_ReplyCopyWithImpl(this._self, this._then);

  final ChatNoticeEvent_Reply _self;
  final $Res Function(ChatNoticeEvent_Reply) _then;

/// Create a copy of ChatNoticeEvent
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? key = null,Object? text = null,}) {
  return _then(ChatNoticeEvent_Reply(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,text: null == text ? _self.text : text // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
