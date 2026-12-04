import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef _VersionNative = ffi.Pointer<Utf8> Function();
typedef _VersionDart = ffi.Pointer<Utf8> Function();

typedef _FreeStringNative = ffi.Void Function(ffi.Pointer<Utf8>);
typedef _FreeStringDart = void Function(ffi.Pointer<Utf8>);

typedef _FormatSizeNative = ffi.Pointer<Utf8> Function(ffi.Uint64);
typedef _FormatSizeDart = ffi.Pointer<Utf8> Function(int);

typedef _PathOpNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);
typedef _PathOpDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>);

typedef _CopyFileNative = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);
typedef _CopyFileDart = ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Pointer<Utf8>);

class RustBridge {
  static ffi.DynamicLibrary? _lib;

  static ffi.DynamicLibrary _open() {
    if (_lib != null) return _lib!;
    if (Platform.isAndroid || Platform.isLinux) {
      _lib = ffi.DynamicLibrary.open('libjack_transfer_core.so');
    } else if (Platform.isMacOS) {
      _lib = ffi.DynamicLibrary.open('libjack_transfer_core.dylib');
    } else if (Platform.isWindows) {
      _lib = ffi.DynamicLibrary.open('jack_transfer_core.dll');
    } else {
      throw UnsupportedError('Unsupported platform');
    }
    return _lib!;
  }

  static String _consumeAndFree(ffi.Pointer<Utf8> ptr) {
    final freeFn =
        _open().lookupFunction<_FreeStringNative, _FreeStringDart>('jack_transfer_free_string');
    try {
      return ptr.toDartString();
    } finally {
      freeFn(ptr);
    }
  }

  static String getVersion() {
    try {
      final fn =
          _open().lookupFunction<_VersionNative, _VersionDart>('jack_transfer_version');
      return _consumeAndFree(fn());
    } catch (e) {
      return 'Rust FFI unavailable ($e)';
    }
  }

  static String formatBytes(int bytes) {
    try {
      final fn =
          _open().lookupFunction<_FormatSizeNative, _FormatSizeDart>('jack_transfer_format_size');
      return _consumeAndFree(fn(bytes < 0 ? 0 : bytes));
    } catch (_) {
      return '$bytes B';
    }
  }

  static String hashFile(String filePath) {
    try {
      final fn =
          _open().lookupFunction<_PathOpNative, _PathOpDart>('jack_transfer_fnv1a_file');
      final cPath = filePath.toNativeUtf8();
      try {
        return _consumeAndFree(fn(cPath));
      } finally {
        malloc.free(cPath);
      }
    } catch (e) {
      return 'ERR:$e';
    }
  }

  static String copyFile(String srcPath, String dstPath) {
    try {
      final fn =
          _open().lookupFunction<_CopyFileNative, _CopyFileDart>('jack_transfer_copy_file');
      final cSrc = srcPath.toNativeUtf8();
      final cDst = dstPath.toNativeUtf8();
      try {
        return _consumeAndFree(fn(cSrc, cDst));
      } finally {
        malloc.free(cSrc);
        malloc.free(cDst);
      }
    } catch (e) {
      return 'ERR:$e';
    }
  }
}
