import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:rust_api/editor.dart';
import 'package:rust_api/rust_api.dart' show isRustLibInitialized;

const _inlineLimit = 1 << 16;
const _codec = JSONMethodCodec();

// One Binder call carries under 1 MiB and a clip takes a byte or more per
// UTF-16 unit, so Android is sure to refuse a clip this long.
const _androidLimit = 1 << 20;

// Reads and writes queue behind a large write still being coded.
Future<void>? _queue;

Future<bool> setClipboardText(String text) async {
  if (defaultTargetPlatform == TargetPlatform.android &&
      text.length >= _androidLimit) {
    return false;
  }
  try {
    await _setClipboardText(text);
    return true;
  } on Exception {
    return false;
  }
}

Future<void> _setClipboardText(String text) {
  final queue = _queue;
  if (queue == null && text.length < _inlineLimit) {
    return Clipboard.setData(ClipboardData(text: text));
  }
  final written = Completer<void>();
  _queue = written.future;
  return _write(queue, text).whenComplete(() {
    written.complete();
    if (identical(_queue, written.future)) _queue = null;
  });
}

Future<void> _write(Future<void>? after, String text) async {
  await after;
  if (text.length < _inlineLimit) {
    return Clipboard.setData(ClipboardData(text: text));
  }
  _decodeReply(await _send(_encodeSetData(text)));
}

Future<String?> getClipboardText() async {
  final queue = _queue;
  if (queue != null) await queue;
  final reply = await _send(
    _codec.encodeMethodCall(
      const MethodCall('Clipboard.getData', Clipboard.kTextPlain),
    ),
  );
  if (reply != null && reply.lengthInBytes >= _inlineLimit) {
    return _decodeTextReplyFast(reply);
  }
  final result = _decodeReply(reply);
  return (result as Map?)?['text'] as String?;
}

Future<ByteData?> _send(ByteData message) async {
  const channel = SystemChannels.platform;
  return await channel.binaryMessenger.send(channel.name, message);
}

ByteData _encodeSetData(String text) {
  if (isRustLibInitialized) {
    final encoded = clipboardEncodeSetDataSync(text: text);
    return ByteData.sublistView(encoded);
  }
  return _codec.encodeMethodCall(
    MethodCall('Clipboard.setData', <String, dynamic>{'text': text}),
  );
}

String? _decodeTextReplyFast(ByteData reply) {
  if (!isRustLibInitialized) {
    return (_decodeReply(reply) as Map?)?['text'] as String?;
  }
  final bytes = reply.buffer.asUint8List(
    reply.offsetInBytes,
    reply.lengthInBytes,
  );
  final result = clipboardDecodeTextReplySync(bytes: bytes);
  final kind = result.errorKind;
  if (kind == null) {
    return result.text;
  }
  final payload = result.errorPayload ?? 'Invalid envelope';
  if (kind == 'platform') {
    final raw = json.decode(payload) as Map;
    throw PlatformException(
      code: raw['code']?.toString() ?? '',
      message: raw['message']?.toString(),
      details: raw['details'],
    );
  }
  throw FormatException('Invalid envelope: $payload');
}

Object? _decodeReply(ByteData? reply) {
  if (reply == null) {
    throw MissingPluginException(
      'No implementation found on channel ${SystemChannels.platform.name}',
    );
  }
  return _codec.decodeEnvelope(reply);
}
