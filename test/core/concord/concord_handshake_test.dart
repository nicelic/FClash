import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/core/concord/concord_handshake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const token = '0123456789abcdef0123456789abcdef';

  test('generateConcordToken produces 32 lowercase hex digits', () {
    final generated = generateConcordToken(Random(42));
    expect(generated.length, concordTokenLen);
    expect(isValidConcordToken(generated), isTrue);
    expect(isValidConcordToken('ABCDEF0123456789abcdef0123456789'), isFalse);
    expect(isValidConcordToken('short'), isFalse);
  });

  test('responder completes a valid initiator handshake', () {
    final initiatorNonce = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final responderNonce = Uint8List.fromList(List.generate(16, (i) => i + 33));
    final responder = ConcordHandshakeResponder(
      token: token,
      responderNonce: responderNonce,
    );

    final reply = responder.handleFrame(initiatorNonce);
    expect(reply, isNotNull);
    expect(reply!.length, concordNonceLen + concordProofLen);
    expect(reply.sublist(0, concordNonceLen), responderNonce);

    final expectedResponderProof = computeConcordProof(
      token: token,
      role: 2,
      initiatorNonce: initiatorNonce,
      responderNonce: responderNonce,
    );
    expect(reply.sublist(concordNonceLen), expectedResponderProof);
    expect(responder.isComplete, isFalse);

    final initiatorProof = computeConcordProof(
      token: token,
      role: 1,
      initiatorNonce: initiatorNonce,
      responderNonce: responderNonce,
    );
    expect(responder.handleFrame(initiatorProof), isNull);
    expect(responder.isComplete, isTrue);
  });

  test('responder rejects malformed frames and wrong token proofs', () {
    final responder = ConcordHandshakeResponder(
      token: token,
      responderNonce: Uint8List(concordNonceLen),
    );
    expect(
      () => responder.handleFrame(Uint8List(8)),
      throwsA(isA<FormatException>()),
    );

    final initiatorNonce = Uint8List(concordNonceLen);
    responder.handleFrame(initiatorNonce);
    final wrongProof = computeConcordProof(
      token: 'fedcba9876543210fedcba9876543210',
      role: 1,
      initiatorNonce: initiatorNonce,
      responderNonce: Uint8List(concordNonceLen),
    );
    expect(
      () => responder.handleFrame(wrongProof),
      throwsA(isA<FormatException>()),
    );
    expect(responder.isComplete, isFalse);
  });

  test('constantTimeEquals compares equal and differing buffers', () {
    expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
    expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), isFalse);
    expect(constantTimeEquals([1, 2], [1, 2, 3]), isFalse);
  });
}
