import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const concordTokenLen = 32;
const concordNonceLen = 16;
const concordProofLen = 32;
const _handshakeLabel = 'concord-ipc/1';
const _roleInitiator = 1;
const _roleResponder = 2;

final _tokenPattern = RegExp(r'^[0-9a-f]{32}$');

String generateConcordToken([Random? random]) {
  final rng = random ?? Random.secure();
  return List.generate(
    16,
    (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

bool isValidConcordToken(String token) => _tokenPattern.hasMatch(token);

Uint8List computeConcordProof({
  required String token,
  required int role,
  required List<int> initiatorNonce,
  required List<int> responderNonce,
}) {
  if (!isValidConcordToken(token)) {
    throw ArgumentError.value(
      token,
      'token',
      'must be 32 lowercase hex digits',
    );
  }
  final keyBytes = ascii.encode(token);
  final labelBytes = ascii.encode(_handshakeLabel);
  final payload = BytesBuilder(copy: false)
    ..add(labelBytes)
    ..addByte(role)
    ..add(initiatorNonce)
    ..add(responderNonce);
  final hmac = Hmac(sha256, keyBytes);
  return Uint8List.fromList(hmac.convert(payload.toBytes()).bytes);
}

bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

enum ConcordHandshakeState {
  awaitingInitiatorNonce,
  awaitingInitiatorProof,
  done,
}

/// Host-side responder state machine matching `concord_ipc::respond`.
final class ConcordHandshakeResponder {
  final String token;
  final Uint8List _responderNonce;
  Uint8List? _initiatorNonce;
  ConcordHandshakeState _state = ConcordHandshakeState.awaitingInitiatorNonce;

  ConcordHandshakeResponder({required this.token, Uint8List? responderNonce})
    : _responderNonce = responderNonce ?? _randomNonce() {
    if (!isValidConcordToken(token)) {
      throw ArgumentError.value(
        token,
        'token',
        'must be 32 lowercase hex digits',
      );
    }
    if (_responderNonce.length != concordNonceLen) {
      throw ArgumentError.value(
        responderNonce,
        'responderNonce',
        'must be $concordNonceLen bytes',
      );
    }
  }

  static Uint8List _randomNonce() {
    final rng = Random.secure();
    final bytes = Uint8List(concordNonceLen);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = rng.nextInt(256);
    }
    return bytes;
  }

  bool get isComplete => _state == ConcordHandshakeState.done;

  /// Consumes one length-prefixed handshake frame. Returns the frame to send
  /// back, or null when the handshake just completed.
  Uint8List? handleFrame(Uint8List frame) {
    switch (_state) {
      case ConcordHandshakeState.awaitingInitiatorNonce:
        if (frame.length != concordNonceLen) {
          throw const FormatException(
            'Concord handshake malformed initiator nonce',
          );
        }
        final initiatorNonce = Uint8List.fromList(frame);
        _initiatorNonce = initiatorNonce;
        final responderProof = computeConcordProof(
          token: token,
          role: _roleResponder,
          initiatorNonce: initiatorNonce,
          responderNonce: _responderNonce,
        );
        final reply = Uint8List(concordNonceLen + concordProofLen)
          ..setRange(0, concordNonceLen, _responderNonce)
          ..setRange(
            concordNonceLen,
            concordNonceLen + concordProofLen,
            responderProof,
          );
        _state = ConcordHandshakeState.awaitingInitiatorProof;
        return reply;
      case ConcordHandshakeState.awaitingInitiatorProof:
        if (frame.length != concordProofLen) {
          throw const FormatException(
            'Concord handshake malformed initiator proof',
          );
        }
        final initiatorNonce = _initiatorNonce;
        if (initiatorNonce == null) {
          throw StateError('Missing initiator nonce');
        }
        final expected = computeConcordProof(
          token: token,
          role: _roleInitiator,
          initiatorNonce: initiatorNonce,
          responderNonce: _responderNonce,
        );
        if (!constantTimeEquals(frame, expected)) {
          throw const FormatException('Concord handshake token proof rejected');
        }
        _state = ConcordHandshakeState.done;
        return null;
      case ConcordHandshakeState.done:
        throw StateError('Concord handshake already completed');
    }
  }
}
