import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/core/binary_proto.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final decoder = utf8.decoder.fuse(json.decoder);

  test('encodes binary control frame header and payload', () {
    final frame = encodeBinaryControlFrame(
      binCtrlShmAttach,
      reqId: 9,
      payload: Uint8List.fromList([1, 2, 3]),
    );

    expect(isBinaryCoreFrame(frame), isTrue);
    expect(binaryFrameKind(frame), binKindControl);
    expect(binaryFrameFlags(frame), binCtrlShmAttach);
    expect(binaryFrameReqId(frame), 9);
    expect(frame.sublist(binFrameHeaderSize), [1, 2, 3]);
  });

  test('decodes binary traffic pair and rejects truncated frame', () {
    final frame = Uint8List(binFrameHeaderSize + 16);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindTrafficPair;
    final view = ByteData.sublistView(frame);
    view.setUint32(4, 15, Endian.little);
    view.setInt64(8, 1024, Endian.little);
    view.setInt64(16, 2048, Endian.little);

    expect(decodeBinaryTrafficPairFrame(frame), {
      'id': '15',
      'result': {'up': 1024, 'down': 2048},
    });
    expect(
      () => decodeBinaryTrafficPairFrame(Uint8List(12)),
      throwsFormatException,
    );
  });

  test('decodes binary connections delta and rejects truncation', () {
    final id1 = utf8.encode('c1');
    final id2 = utf8.encode('c2');
    final totalLen =
        binFrameHeaderSize +
        8 +
        1 +
        4 +
        8 +
        4 +
        4 +
        2 +
        id1.length +
        16 +
        4 +
        2 +
        id2.length;
    final frame = Uint8List(totalLen);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindConnDelta;
    final view = ByteData.sublistView(frame);
    var pos = 4;
    view.setUint32(pos, 7, Endian.little);
    pos += 4;
    view.setUint64(pos, 3, Endian.little);
    pos += 8;
    frame[pos++] = 0;
    view.setUint32(pos, 2, Endian.little);
    pos += 4;
    view.setInt64(pos, 990000, Endian.little);
    pos += 8;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, 1, Endian.little);
    pos += 4;
    view.setUint16(pos, id1.length, Endian.little);
    pos += 2;
    frame.setRange(pos, pos + id1.length, id1);
    pos += id1.length;
    view.setInt64(pos, 11, Endian.little);
    pos += 8;
    view.setInt64(pos, 22, Endian.little);
    pos += 8;
    view.setUint32(pos, 1, Endian.little);
    pos += 4;
    view.setUint16(pos, id2.length, Endian.little);
    pos += 2;
    frame.setRange(pos, pos + id2.length, id2);

    final delta = decodeBinaryConnectionsDeltaPayload(
      frame,
      binFrameHeaderSize,
      decoder,
    );
    expect(delta.epoch, 3);
    expect(delta.full, isFalse);
    expect(delta.total, 2);
    expect(delta.elapsedUs, 990000);
    expect(delta.updates.single.id, 'c1');
    expect(delta.updates.single.upload, 11);
    expect(delta.updates.single.download, 22);
    expect(delta.closed, ['c2']);

    expect(
      () => decodeBinaryConnectionsDeltaPayload(
        Uint8List.sublistView(frame, 0, frame.length - 1),
        binFrameHeaderSize,
        decoder,
      ),
      throwsFormatException,
    );
  });

  test('decodes full binary connections delta with added tracker', () {
    final addedJson = utf8.encode(
      jsonEncode([
        TrackerInfo(
          id: 'a1',
          upload: 10,
          download: 20,
          start: DateTime.utc(2026),
          metadata: const Metadata(host: 'example.com'),
          chains: const ['DIRECT'],
          rule: 'MATCH',
          rulePayload: '',
        ).toJson(),
      ]),
    );
    final totalLen =
        binFrameHeaderSize + 8 + 1 + 4 + 8 + 4 + addedJson.length + 4 + 4;
    final frame = Uint8List(totalLen);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindConnDelta;
    final view = ByteData.sublistView(frame);
    var pos = 4;
    view.setUint32(pos, 5, Endian.little);
    pos += 4;
    view.setUint64(pos, 8, Endian.little);
    pos += 8;
    frame[pos++] = binFlagDeltaFull;
    view.setUint32(pos, 1, Endian.little);
    pos += 4;
    view.setInt64(pos, 0, Endian.little);
    pos += 8;
    view.setUint32(pos, addedJson.length, Endian.little);
    pos += 4;
    frame.setRange(pos, pos + addedJson.length, addedJson);
    pos += addedJson.length;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, 0, Endian.little);

    final delta = decodeBinaryConnectionsDeltaPayload(
      frame,
      binFrameHeaderSize,
      decoder,
    );
    expect(delta.full, isTrue);
    expect(delta.epoch, 8);
    expect(delta.added.single.id, 'a1');
    expect(delta.added.single.metadata.host, 'example.com');
  });

  test('rejects huge updates or closed counts before allocating', () {
    final frame = Uint8List(binFrameHeaderSize + 25 + 4);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindConnDelta;
    final view = ByteData.sublistView(frame);
    view.setUint32(4, 1, Endian.little);
    view.setUint32(binFrameHeaderSize + 25, 0xFFFFFFFF, Endian.little);
    expect(
      () => decodeBinaryConnectionsDeltaPayload(
        frame,
        binFrameHeaderSize,
        decoder,
      ),
      throwsFormatException,
    );

    final closedFrame = Uint8List(binFrameHeaderSize + 25 + 8);
    closedFrame[0] = binFrameMagic;
    closedFrame[1] = binFrameVersion;
    closedFrame[2] = binKindConnDelta;
    final closedView = ByteData.sublistView(closedFrame);
    closedView.setUint32(4, 1, Endian.little);
    closedView.setUint32(
      binFrameHeaderSize + 25 + 4,
      0xFFFFFFFF,
      Endian.little,
    );
    expect(
      () => decodeBinaryConnectionsDeltaPayload(
        closedFrame,
        binFrameHeaderSize,
        decoder,
      ),
      throwsFormatException,
    );
  });

  test('decodes non-ASCII UTF-8 connection ids in binary delta', () {
    final id = utf8.encode('conn-αβ');
    final frame = Uint8List(binFrameHeaderSize + 25 + 4 + 4 + 2 + id.length);
    frame[0] = binFrameMagic;
    frame[1] = binFrameVersion;
    frame[2] = binKindConnDelta;
    final view = ByteData.sublistView(frame);
    var pos = 4;
    view.setUint32(pos, 5, Endian.little);
    pos += 4;
    view.setUint64(pos, 11, Endian.little);
    pos += 8;
    frame[pos++] = 0;
    view.setUint32(pos, 1, Endian.little);
    pos += 4;
    view.setInt64(pos, 500000, Endian.little);
    pos += 8;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, 0, Endian.little);
    pos += 4;
    view.setUint32(pos, 1, Endian.little);
    pos += 4;
    view.setUint16(pos, id.length, Endian.little);
    pos += 2;
    frame.setRange(pos, pos + id.length, id);

    final delta = decodeBinaryConnectionsDeltaPayload(
      frame,
      binFrameHeaderSize,
      decoder,
    );
    expect(delta.closed, ['conn-αβ']);
  });
}
