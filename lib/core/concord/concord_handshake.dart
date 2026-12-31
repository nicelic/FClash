import 'dart:math';
import 'dart:typed_data';

import 'package:rust_api/rust_api.dart';

const concordTokenLen = 32;
const concordNonceLen = 16;
const concordProofLen = 32;

String generateConcordToken([Random? random]) {
  if (random == null) {
    return generateConcordTokenSync();
  }
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

bool isValidConcordToken(String token) => isValidConcordTokenSync(token: token);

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
  return computeConcordProofSync(
    token: token,
    role: role,
    initiatorNonce: initiatorNonce,
    responderNonce: responderNonce,
  );
}

bool constantTimeEquals(List<int> a, List<int> b) =>
    constantTimeEqualsSync(a: a, b: b);

enum ConcordHandshakeState {
  awaitingInitiatorNonce,
  awaitingInitiatorProof,
  done,
}

/// Host-side responder state machine backed by `fc_net::concord_handshake`.
final class ConcordHandshakeResponder {
  final String token;
  final ConcordResponderBridge _inner;

  ConcordHandshakeResponder._(this.token, this._inner);

  factory ConcordHandshakeResponder({
    required String token,
    Uint8List? responderNonce,
  }) {
    if (!isValidConcordToken(token)) {
      throw ArgumentError.value(
        token,
        'token',
        'must be 32 lowercase hex digits',
      );
    }
    if (responderNonce != null && responderNonce.length != concordNonceLen) {
      throw ArgumentError.value(
        responderNonce,
        'responderNonce',
        'must be $concordNonceLen bytes',
      );
    }
    return ConcordHandshakeResponder._(
      token,
      ConcordResponderBridge.create(
        token: token,
        responderNonce: responderNonce,
      ),
    );
  }

  bool get isComplete => _inner.isComplete();

  /// Consumes one length-prefixed handshake frame. Returns the frame to send
  /// back, or null when the handshake just completed.
  Uint8List? handleFrame(Uint8List frame) {
    if (_inner.isComplete()) {
      throw StateError('Concord handshake already completed');
    }
    try {
      return _inner.handleFrame(frame: frame);
    } catch (error) {
      throw FormatException(error.toString());
    }
  }
}
