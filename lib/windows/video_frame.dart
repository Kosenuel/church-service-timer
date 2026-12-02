/// The first frame of a video on Windows, read with Media Foundation's
/// Source Reader: the same decoder that plays it (`video_player_win`), so a
/// video whose first frame cannot be read here cannot be played here
/// either. No library is added: `mfplat.dll` and `mfreadwrite.dll` are part
/// of Windows. It runs once, when a video is added, in an isolate of its
/// own, so the window does not wait on it.
library;

import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

/// The first frame of the video at [path] as JPEG, turned upright by
/// [rotation] degrees (Media Foundation gives the frame as it was filmed)
/// and at most [slidePictureLongest] px on its longer side; [width] and
/// [height] are the size the MP4 check found, which the frame is cut to
/// (a decoder may give 1920 × 1088 for 1080). Null when it cannot be read.
Future<Uint8List?> windowsVideoFirstFrame(
  String path, {
  int rotation = 0,
  int width = 0,
  int height = 0,
}) => Isolate.run(() {
  try {
    final read = _readFirstFrame(path);
    if (read == null) return null;
    // The size as filmed, before the turn.
    final side = rotation % 180 != 0;
    final frame = cutFrame(read, side ? height : width, side ? width : height);
    var image = img.Image.fromBytes(
      width: frame.width,
      height: frame.height,
      bytes: frame.bgra.buffer,
      numChannels: 4,
      order: img.ChannelOrder.bgra,
    );
    // The frame has no see-through parts: drawn on black as a screen does.
    image = image.convert(numChannels: 3);
    if (rotation % 360 != 0) image = img.copyRotate(image, angle: rotation);
    final longest = math.max(image.width, image.height);
    if (longest > slidePictureLongest) {
      final f = slidePictureLongest / longest;
      image = img.copyResize(
        image,
        width: math.max(1, (image.width * f).round()),
        height: math.max(1, (image.height * f).round()),
        interpolation: img.Interpolation.average,
      );
    }
    return img.encodeJpg(image, quality: 88);
  } catch (_) {
    return null;
  }
});

// ---- Media Foundation ------------------------------------------------------

const _mfVersion = 0x00020070; // MF_SDK_VERSION << 16 | MF_API_VERSION
const _mfStartupLite = 1;
const _firstVideoStream = 0xFFFFFFFC; // MF_SOURCE_READER_FIRST_VIDEO_STREAM
const _allStreams = 0xFFFFFFFE; // MF_SOURCE_READER_ALL_STREAMS
const _endOfStream = 0x2; // MF_SOURCE_READERF_ENDOFSTREAM
const _coinitMultithreaded = 0;

final class _Guid extends Struct {
  @Uint32()
  external int data1;
  @Uint16()
  external int data2;
  @Uint16()
  external int data3;
  @Array(8)
  external Array<Uint8> data4;
}

/// A GUID written as Windows writes it, in memory that [arena] frees.
Pointer<_Guid> _guid(Arena arena, String text) {
  final hex = text.replaceAll('-', '');
  final g = arena<_Guid>();
  g.ref.data1 = int.parse(hex.substring(0, 8), radix: 16);
  g.ref.data2 = int.parse(hex.substring(8, 12), radix: 16);
  g.ref.data3 = int.parse(hex.substring(12, 16), radix: 16);
  for (var i = 0; i < 8; i++) {
    g.ref.data4[i] = int.parse(
      hex.substring(16 + i * 2, 18 + i * 2),
      radix: 16,
    );
  }
  return g;
}

const _enableVideoProcessing = 'fb394f3d-ccf1-42ee-bbb3-f9b845d5681d';
const _mtMajorType = '48eba18e-f8c9-4687-bf11-0a74c9f96a8f';
const _mtSubtype = 'f7e34c9a-42e8-4714-b74b-cb29d72c35e5';
const _mtFrameSize = '1652c33d-d6b2-4012-b834-72030849a37d';
const _mtDefaultStride = '644b4e48-1e02-4516-b0eb-c01ca9d49ac6';
const _mediaTypeVideo = '73646976-0000-0010-8000-00aa00389b71';
const _videoFormatRgb32 = '00000016-0000-0010-8000-00aa00389b71';
const _iid2dBuffer = '7dc9d5f9-9ed9-44ec-9bbf-0600bb589fbb';

/// The function at [index] of a COM object's table.
Pointer<NativeFunction<T>> _method<T extends Function>(
  Pointer<Void> object,
  int index,
) {
  final table = object.cast<Pointer<IntPtr>>().value;
  return Pointer<NativeFunction<T>>.fromAddress(table[index]);
}

void _release(Pointer<Void> object) {
  if (object == nullptr) return;
  _method<Uint32 Function(Pointer<Void>)>(
    object,
    2,
  ).asFunction<int Function(Pointer<Void>)>()(object);
}

// IMFAttributes: SetUINT32 is 21, SetGUID 24, GetUINT32 7, GetUINT64 8.
int _setUint32(Pointer<Void> a, Pointer<_Guid> key, int value) =>
    _method<Int32 Function(Pointer<Void>, Pointer<_Guid>, Uint32)>(
      a,
      21,
    ).asFunction<int Function(Pointer<Void>, Pointer<_Guid>, int)>()(
      a,
      key,
      value,
    );

int _setGuid(Pointer<Void> a, Pointer<_Guid> key, Pointer<_Guid> value) =>
    _method<Int32 Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>)>(
      a,
      24,
    ).asFunction<int Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>)>()(
      a,
      key,
      value,
    );

int _getUint32(Pointer<Void> a, Pointer<_Guid> key, Pointer<Uint32> out) =>
    _method<Int32 Function(Pointer<Void>, Pointer<_Guid>, Pointer<Uint32>)>(
          a,
          7,
        )
        .asFunction<
          int Function(Pointer<Void>, Pointer<_Guid>, Pointer<Uint32>)
        >()(a, key, out);

int _getUint64(Pointer<Void> a, Pointer<_Guid> key, Pointer<Uint64> out) =>
    _method<Int32 Function(Pointer<Void>, Pointer<_Guid>, Pointer<Uint64>)>(
          a,
          8,
        )
        .asFunction<
          int Function(Pointer<Void>, Pointer<_Guid>, Pointer<Uint64>)
        >()(a, key, out);

({int width, int height, Uint8List bgra})? _readFirstFrame(String path) {
  final ole = DynamicLibrary.open('ole32.dll');
  final plat = DynamicLibrary.open('mfplat.dll');
  final rw = DynamicLibrary.open('mfreadwrite.dll');
  final coInit = ole
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int)
      >('CoInitializeEx');
  final coUninit = ole.lookupFunction<Void Function(), void Function()>(
    'CoUninitialize',
  );
  final startup = plat
      .lookupFunction<Int32 Function(Uint32, Uint32), int Function(int, int)>(
        'MFStartup',
      );
  final shutdown = plat.lookupFunction<Int32 Function(), int Function()>(
    'MFShutdown',
  );
  final createAttributes = plat
      .lookupFunction<
        Int32 Function(Pointer<Pointer<Void>>, Uint32),
        int Function(Pointer<Pointer<Void>>, int)
      >('MFCreateAttributes');
  final createMediaType = plat
      .lookupFunction<
        Int32 Function(Pointer<Pointer<Void>>),
        int Function(Pointer<Pointer<Void>>)
      >('MFCreateMediaType');
  final createReader = rw
      .lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<Void>, Pointer<Pointer<Void>>),
        int Function(Pointer<Utf16>, Pointer<Void>, Pointer<Pointer<Void>>)
      >('MFCreateSourceReaderFromURL');

  final com = coInit(nullptr, _coinitMultithreaded);
  // S_OK or S_FALSE: this thread's COM is ours to close; a thread already
  // set up otherwise (RPC_E_CHANGED_MODE) is used as it is.
  final ownCom = com == 0 || com == 1;
  if (startup(_mfVersion, _mfStartupLite) < 0) {
    if (ownCom) coUninit();
    return null;
  }
  try {
    return using((arena) {
      final attrs = arena<Pointer<Void>>();
      final reader = arena<Pointer<Void>>();
      final type = arena<Pointer<Void>>();
      final current = arena<Pointer<Void>>();
      final sample = arena<Pointer<Void>>();
      final buffer = arena<Pointer<Void>>();
      final buffer2d = arena<Pointer<Void>>();
      attrs.value = reader.value = type.value = current.value = nullptr;
      sample.value = buffer.value = buffer2d.value = nullptr;
      try {
        if (createAttributes(attrs, 1) < 0) return null;
        // The reader converts the decoded frame to plain 32-bit colour.
        _setUint32(attrs.value, _guid(arena, _enableVideoProcessing), 1);
        if (createReader(
              path.toNativeUtf16(allocator: arena),
              attrs.value,
              reader,
            ) <
            0) {
          return null;
        }
        final r = reader.value;
        // IMFSourceReader: SetStreamSelection 4, GetCurrentMediaType 6,
        // SetCurrentMediaType 7, ReadSample 9.
        final select = _method<Int32 Function(Pointer<Void>, Uint32, Int32)>(
          r,
          4,
        ).asFunction<int Function(Pointer<Void>, int, int)>();
        select(r, _allStreams, 0);
        if (select(r, _firstVideoStream, 1) < 0) return null;
        if (createMediaType(type) < 0) return null;
        _setGuid(
          type.value,
          _guid(arena, _mtMajorType),
          _guid(arena, _mediaTypeVideo),
        );
        _setGuid(
          type.value,
          _guid(arena, _mtSubtype),
          _guid(arena, _videoFormatRgb32),
        );
        final setType =
            _method<
                  Int32 Function(
                    Pointer<Void>,
                    Uint32,
                    Pointer<Void>,
                    Pointer<Void>,
                  )
                >(r, 7)
                .asFunction<
                  int Function(Pointer<Void>, int, Pointer<Void>, Pointer<Void>)
                >();
        if (setType(r, _firstVideoStream, nullptr, type.value) < 0) return null;
        final getType =
            _method<
                  Int32 Function(Pointer<Void>, Uint32, Pointer<Pointer<Void>>)
                >(r, 6)
                .asFunction<
                  int Function(Pointer<Void>, int, Pointer<Pointer<Void>>)
                >();
        if (getType(r, _firstVideoStream, current) < 0) return null;
        final size = arena<Uint64>();
        if (_getUint64(current.value, _guid(arena, _mtFrameSize), size) < 0) {
          return null;
        }
        final width = size.value >> 32, height = size.value & 0xffffffff;
        if (width <= 0 || height <= 0 || width > 8192 || height > 8192) {
          return null;
        }
        final strideOut = arena<Uint32>();
        var stride = width * 4;
        if (_getUint32(
              current.value,
              _guid(arena, _mtDefaultStride),
              strideOut,
            ) >=
            0) {
          stride = strideOut.value.toSigned(32);
        }
        final readSample =
            _method<
                  Int32 Function(
                    Pointer<Void>,
                    Uint32,
                    Uint32,
                    Pointer<Uint32>,
                    Pointer<Uint32>,
                    Pointer<Int64>,
                    Pointer<Pointer<Void>>,
                  )
                >(r, 9)
                .asFunction<
                  int Function(
                    Pointer<Void>,
                    int,
                    int,
                    Pointer<Uint32>,
                    Pointer<Uint32>,
                    Pointer<Int64>,
                    Pointer<Pointer<Void>>,
                  )
                >();
        final actual = arena<Uint32>(), flags = arena<Uint32>();
        final time = arena<Int64>();
        // The first call may give no sample (a stream starting): a few
        // more, until a frame or the end.
        for (var i = 0; i < 30 && sample.value == nullptr; i++) {
          if (readSample(r, _firstVideoStream, 0, actual, flags, time, sample) <
              0) {
            return null;
          }
          if (flags.value & _endOfStream != 0) break;
        }
        if (sample.value == nullptr) return null;
        // IMFSample: ConvertToContiguousBuffer is 41.
        final contiguous =
            _method<Int32 Function(Pointer<Void>, Pointer<Pointer<Void>>)>(
              sample.value,
              41,
            ).asFunction<int Function(Pointer<Void>, Pointer<Pointer<Void>>)>();
        if (contiguous(sample.value, buffer) < 0) return null;
        final out = Uint8List(width * height * 4);
        // IMF2DBuffer (QueryInterface, 0) says where the first row is and
        // which way the rows run; Lock2D is 3, Unlock2D 4.
        final query =
            _method<
                  Int32 Function(
                    Pointer<Void>,
                    Pointer<_Guid>,
                    Pointer<Pointer<Void>>,
                  )
                >(buffer.value, 0)
                .asFunction<
                  int Function(
                    Pointer<Void>,
                    Pointer<_Guid>,
                    Pointer<Pointer<Void>>,
                  )
                >();
        final row0 = arena<Pointer<Uint8>>(), pitch = arena<Int32>();
        if (query(buffer.value, _guid(arena, _iid2dBuffer), buffer2d) >= 0) {
          final b = buffer2d.value;
          final lock =
              _method<
                    Int32 Function(
                      Pointer<Void>,
                      Pointer<Pointer<Uint8>>,
                      Pointer<Int32>,
                    )
                  >(b, 3)
                  .asFunction<
                    int Function(
                      Pointer<Void>,
                      Pointer<Pointer<Uint8>>,
                      Pointer<Int32>,
                    )
                  >();
          if (lock(b, row0, pitch) < 0) return null;
          _copyRows(out, row0.value, pitch.value, width, height);
          _method<Int32 Function(Pointer<Void>)>(
            b,
            4,
          ).asFunction<int Function(Pointer<Void>)>()(b);
        } else {
          // IMFMediaBuffer: Lock is 3, Unlock 4.
          final b = buffer.value;
          final max = arena<Uint32>(), length = arena<Uint32>();
          final lock =
              _method<
                    Int32 Function(
                      Pointer<Void>,
                      Pointer<Pointer<Uint8>>,
                      Pointer<Uint32>,
                      Pointer<Uint32>,
                    )
                  >(b, 3)
                  .asFunction<
                    int Function(
                      Pointer<Void>,
                      Pointer<Pointer<Uint8>>,
                      Pointer<Uint32>,
                      Pointer<Uint32>,
                    )
                  >();
          if (lock(b, row0, max, length) < 0) return null;
          if (length.value >= stride.abs() * height) {
            // A row run from the bottom starts at the last row.
            final start = stride < 0
                ? row0.value + (height - 1) * stride.abs()
                : row0.value;
            _copyRows(out, start, stride, width, height);
          }
          _method<Int32 Function(Pointer<Void>)>(
            b,
            4,
          ).asFunction<int Function(Pointer<Void>)>()(b);
        }
        return (width: width, height: height, bgra: out);
      } finally {
        for (final p in [
          buffer2d,
          buffer,
          sample,
          current,
          type,
          reader,
          attrs,
        ]) {
          _release(p.value);
        }
      }
    });
  } finally {
    shutdown();
    if (ownCom) coUninit();
  }
}

/// Copies [height] rows of [width] pixels from [row0], each [pitch] bytes
/// after the one before (negative for a picture stored bottom up), into
/// [out], top row first, every pixel opaque.
void _copyRows(
  Uint8List out,
  Pointer<Uint8> row0,
  int pitch,
  int width,
  int height,
) {
  final rowBytes = width * 4;
  for (var y = 0; y < height; y++) {
    final row = (row0 + y * pitch).asTypedList(rowBytes);
    out.setRange(y * rowBytes, (y + 1) * rowBytes, row);
  }
  for (var i = 3; i < out.length; i += 4) {
    out[i] = 255;
  }
}

/// The frame cut to [width] × [height] from the top left (a decoder may
/// give a few rows more than the video shows, 1088 for 1080).
({int width, int height, Uint8List bgra}) cutFrame(
  ({int width, int height, Uint8List bgra}) frame,
  int width,
  int height,
) {
  if (width <= 0 ||
      height <= 0 ||
      (width >= frame.width && height >= frame.height)) {
    return frame;
  }
  final w = math.min(width, frame.width), h = math.min(height, frame.height);
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    out.setRange(y * w * 4, (y + 1) * w * 4, frame.bgra, y * frame.width * 4);
  }
  return (width: w, height: h, bgra: out);
}
