import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/core/connection_delta.dart';
import 'package:fl_clash/models/models.dart';

const binFrameMagic = 0xF1;
const binFrameVersion = 1;
const binFrameHeaderSize = 8;

const binKindResponseJson = 1;
const binKindEventBatchJson = 2;
const binKindTrafficPair = 3;
const binKindConnDelta = 4;
const binKindControl = 5;

const binFlagStateEvent = 1 << 0;
const binFlagDeltaFull = 1 << 0;

const binCtrlShmAttach = 1;
const binCtrlShmReady = 2;
const binCtrlDoorbell = 3;
const binCtrlEnableBinary = 4;

bool isBinaryCoreFrame(Uint8List frame) {
  return frame.length >= binFrameHeaderSize &&
      frame[0] == binFrameMagic &&
      frame[1] == binFrameVersion;
}

int binaryFrameKind(Uint8List frame) => frame[2];

int binaryFrameFlags(Uint8List frame) => frame[3];

int binaryFrameReqId(Uint8List frame) {
  final view = ByteData.sublistView(frame);
  return view.getUint32(4, Endian.little);
}

Uint8List encodeBinaryControlFrame(
  int flags, {
  int reqId = 0,
  Uint8List? payload,
}) {
  final extra = payload?.length ?? 0;
  final out = Uint8List(binFrameHeaderSize + extra);
  out[0] = binFrameMagic;
  out[1] = binFrameVersion;
  out[2] = binKindControl;
  out[3] = flags;
  ByteData.sublistView(out).setUint32(4, reqId, Endian.little);
  if (payload != null && extra > 0) {
    out.setRange(binFrameHeaderSize, out.length, payload);
  }
  return out;
}

Map<String, Object?> decodeBinaryTrafficPairFrame(Uint8List frame) {
  if (frame.length < binFrameHeaderSize + 16) {
    throw const FormatException('Truncated binary traffic frame');
  }
  final data = ByteData.sublistView(frame);
  final reqId = data.getUint32(4, Endian.little);
  final up = data.getInt64(8, Endian.little);
  final down = data.getInt64(16, Endian.little);
  return {
    'id': '$reqId',
    'result': {'up': up, 'down': down},
  };
}

void _requireBytes(Uint8List frame, int pos, int need) {
  if (pos < 0 || need < 0 || pos + need > frame.length) {
    throw const FormatException('Truncated binary connections delta frame');
  }
}

String _decodeAsciiOrUtf8(Uint8List frame, int start, int length) {
  final end = start + length;
  for (var i = start; i < end; i++) {
    if (frame[i] >= 0x80) {
      return utf8.decode(Uint8List.sublistView(frame, start, end));
    }
  }
  return String.fromCharCodes(frame, start, end);
}

ConnectionsDelta decodeBinaryConnectionsDeltaPayload(
  Uint8List frame,
  int offset,
  Converter<List<int>, Object?> jsonUtf8Decoder,
) {
  _requireBytes(frame, offset, 25);
  final data = ByteData.sublistView(frame);
  var pos = offset;
  final epoch = data.getUint64(pos, Endian.little);
  pos += 8;
  final flags = frame[pos];
  pos += 1;
  final full = (flags & binFlagDeltaFull) != 0;
  final total = data.getUint32(pos, Endian.little);
  pos += 4;
  final elapsedUs = data.getInt64(pos, Endian.little);
  pos += 8;
  final addedLen = data.getUint32(pos, Endian.little);
  pos += 4;
  List<TrackerInfo> added = const [];
  if (addedLen > 0) {
    _requireBytes(frame, pos, addedLen);
    final addedSlice = Uint8List.sublistView(frame, pos, pos + addedLen);
    pos += addedLen;
    final rawAdded = jsonUtf8Decoder.convert(addedSlice);
    if (rawAdded is List) {
      added = [
        for (final item in rawAdded)
          if (item is Map<String, Object?>)
            TrackerInfo.fromJson(item)
          else if (item is Map)
            TrackerInfo.fromJson(Map<String, Object?>.from(item)),
      ];
    }
  }
  _requireBytes(frame, pos, 4);
  final updatesCount = data.getUint32(pos, Endian.little);
  pos += 4;
  if (updatesCount > (frame.length - pos) ~/ 18) {
    throw const FormatException('Truncated binary connections delta frame');
  }
  final updates = updatesCount == 0
      ? const <ConnectionCounterDelta>[]
      : List<ConnectionCounterDelta>.generate(updatesCount, (_) {
          _requireBytes(frame, pos, 2);
          final idLen = data.getUint16(pos, Endian.little);
          pos += 2;
          _requireBytes(frame, pos, idLen + 16);
          final id = _decodeAsciiOrUtf8(frame, pos, idLen);
          pos += idLen;
          final upload = data.getInt64(pos, Endian.little);
          pos += 8;
          final download = data.getInt64(pos, Endian.little);
          pos += 8;
          return ConnectionCounterDelta(
            id: id,
            upload: upload,
            download: download,
          );
        }, growable: false);
  _requireBytes(frame, pos, 4);
  final closedCount = data.getUint32(pos, Endian.little);
  pos += 4;
  if (closedCount > (frame.length - pos) ~/ 2) {
    throw const FormatException('Truncated binary connections delta frame');
  }
  final closed = closedCount == 0
      ? const <String>[]
      : List<String>.generate(closedCount, (_) {
          _requireBytes(frame, pos, 2);
          final idLen = data.getUint16(pos, Endian.little);
          pos += 2;
          _requireBytes(frame, pos, idLen);
          final id = _decodeAsciiOrUtf8(frame, pos, idLen);
          pos += idLen;
          return id;
        }, growable: false);
  return ConnectionsDelta(
    epoch: epoch,
    full: full,
    total: total,
    elapsedUs: elapsedUs,
    added: added,
    updates: updates,
    closed: closed,
  );
}
