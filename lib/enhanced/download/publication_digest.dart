import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';

/// File and image checks all use SHA-256. Keep the same byte stream, including
/// the last short read. No result is shared across a rename or a reopen.
typedef DigestWrite = void Function(Uint8List bytes, int count);
typedef _Native = String Function(void Function(DigestWrite) feed);

const _block = 64 * 1024;
final _Native? _backend = _select();

bool get usesSystemDigest => _backend != null;

_Native? _select() {
  try {
    final _Native backend;
    if (Platform.isIOS || Platform.isMacOS) {
      backend = _CommonCrypto(DynamicLibrary.process()).digest;
    } else if (Platform.isWindows) {
      backend = _Cng(DynamicLibrary.open('bcrypt.dll')).digest;
    } else {
      return null;
    }
    // A fresh isolate checks the platform provider before using it. Only
    // initialization can fall back. Never retry or skip an input callback.
    final sample = Uint8List.fromList([0, 0xff, 7, 3]);
    if (backend((add) => add(sample, sample.length)) ==
        sha256.convert(sample).toString()) {
      return backend;
    }
  } on ArgumentError {
    // Missing system symbol.
  } on _DigestFailure {
    // Unsupported provider.
  }
  return null;
}

String publicationDigest(void Function(DigestWrite add) feed) {
  final backend = _backend;
  if (backend != null) return backend(feed);
  final result = DigestSink();
  final hash = sha256.startChunkedConversion(result);
  feed((bytes, count) {
    RangeError.checkValidRange(0, count, bytes.length);
    hash.addSlice(bytes, 0, count, false);
  });
  hash.close();
  return result.value.toString();
}

String photoDigest(Uint8List bytes) => bytes.length < 16384
    ? sha256.convert(bytes).toString()
    : publicationDigest((add) => add(bytes, bytes.length));

class DigestSink implements Sink<Digest> {
  late final Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

class _DigestFailure extends StateError {
  _DigestFailure() : super('文件摘要计算失败');
}

void _feed(
  Arena arena,
  void Function(DigestWrite) feed,
  void Function(Pointer<Uint8>, int) update,
) {
  final ptr = arena<Uint8>(_block);
  final scratch = ptr.asTypedList(_block);
  var active = true;
  try {
    feed((bytes, count) {
      if (!active) throw StateError('摘要输入已结束');
      RangeError.checkValidRange(0, count, bytes.length);
      for (var from = 0; from < count; from += _block) {
        final n = (count - from).clamp(0, _block);
        scratch.setRange(0, n, bytes, from);
        update(ptr, n);
      }
    });
  } finally {
    active = false;
  }
}

// Public CommonCrypto/CommonDigest.h ABI. CC_SHA256_CTX consists of
// CC_LONG count[2], hash[8], wbuf[16]. The storage is local to this call.
class _CommonCrypto {
  _CommonCrypto(DynamicLibrary lib)
    : init = lib
          .lookupFunction<
            Int32 Function(Pointer<Uint32>),
            int Function(Pointer<Uint32>)
          >('CC_SHA256_Init'),
      update = lib
          .lookupFunction<
            Int32 Function(Pointer<Uint32>, Pointer<Uint8>, Uint32),
            int Function(Pointer<Uint32>, Pointer<Uint8>, int)
          >('CC_SHA256_Update'),
      finish = lib
          .lookupFunction<
            Int32 Function(Pointer<Uint8>, Pointer<Uint32>),
            int Function(Pointer<Uint8>, Pointer<Uint32>)
          >('CC_SHA256_Final');
  final int Function(Pointer<Uint32>) init;
  final int Function(Pointer<Uint32>, Pointer<Uint8>, int) update;
  final int Function(Pointer<Uint8>, Pointer<Uint32>) finish;

  String digest(void Function(DigestWrite) feed) => using((arena) {
    final ctx = arena<Uint32>(2 + 8 + 16);
    final output = arena<Uint8>(32);
    if (init(ctx) != 1) throw _DigestFailure();
    _feed(arena, feed, (p, n) {
      if (update(ctx, p, n) != 1) throw _DigestFailure();
    });
    if (finish(output, ctx) != 1) throw _DigestFailure();
    return Digest(output.asTypedList(32)).toString();
  });
}

typedef _Handle = Pointer<Void>;

class _Cng {
  _Cng(DynamicLibrary lib)
    : create = lib
          .lookupFunction<
            Int32 Function(
              _Handle,
              Pointer<_Handle>,
              Pointer<Uint8>,
              Uint32,
              Pointer<Uint8>,
              Uint32,
              Uint32,
            ),
            int Function(
              _Handle,
              Pointer<_Handle>,
              Pointer<Uint8>,
              int,
              Pointer<Uint8>,
              int,
              int,
            )
          >('BCryptCreateHash'),
      update = lib
          .lookupFunction<
            Int32 Function(_Handle, Pointer<Uint8>, Uint32, Uint32),
            int Function(_Handle, Pointer<Uint8>, int, int)
          >('BCryptHashData'),
      finish = lib
          .lookupFunction<
            Int32 Function(_Handle, Pointer<Uint8>, Uint32, Uint32),
            int Function(_Handle, Pointer<Uint8>, int, int)
          >('BCryptFinishHash'),
      destroy = lib
          .lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(
            'BCryptDestroyHash',
          );

  final int Function(
    _Handle,
    Pointer<_Handle>,
    Pointer<Uint8>,
    int,
    Pointer<Uint8>,
    int,
    int,
  )
  create;
  final int Function(_Handle, Pointer<Uint8>, int, int) update, finish;
  final int Function(_Handle) destroy;

  String digest(void Function(DigestWrite) feed) => using((arena) {
    final handle = arena<_Handle>();
    final output = arena<Uint8>(32);
    // Windows SDK bcrypt.h BCRYPT_SHA256_ALG_HANDLE (Windows 10+).
    final provider = Pointer<Void>.fromAddress(0x41);
    if (create(provider, handle, nullptr, 0, nullptr, 0, 0) != 0) {
      throw _DigestFailure();
    }
    final ctx = handle.value;
    try {
      _feed(arena, feed, (p, n) {
        if (update(ctx, p, n, 0) != 0) throw _DigestFailure();
      });
      if (finish(ctx, output, 32, 0) != 0) throw _DigestFailure();
      return Digest(output.asTypedList(32)).toString();
    } finally {
      destroy(ctx);
    }
  });
}
