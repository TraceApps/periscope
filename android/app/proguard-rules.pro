# Release builds shrink and rename Java code with R8, which cannot see calls
# made by name from native code. The Rust side (irondash) creates the desktop
# texture over JNI; with these renamed, every connection crashed with
# NoSuchMethodError the moment it started.

# Looked up by name: getTextureRegistry and friends, and NativeNotifier.
-keep class dev.irondash.** { *; }

# Part of those signatures, then called into: createSurfaceTexture, and on
# the entry it returns, surfaceTexture, id and release. Flutter's own rules
# only keep plugin classes, so R8 renames these unless told not to.
-keep class io.flutter.view.TextureRegistry { *; }
-keep class io.flutter.view.TextureRegistry$* { *; }
