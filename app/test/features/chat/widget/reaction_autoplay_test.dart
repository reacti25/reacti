// WhatsApp's round videos: a reaction loops by itself, muted, only when it
// is an ordinary open reaction and nothing else is playing.

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';

void main() {
  bool auto({
    String? type = 'reaction',
    bool oneTime = false,
    bool sealed = false,
    bool playing = false,
  }) => shouldAutoplayReaction(
    messageType: type,
    oneTime: oneTime,
    sealed: sealed,
    somethingPlaying: playing,
  );

  test('an open reaction loops by itself', () => expect(auto(), isTrue));

  test('never a one-time reaction: it plays once, by a tap', () {
    expect(auto(oneTime: true), isFalse);
  });

  test('never sealed media, never a plain video', () {
    expect(auto(sealed: true), isFalse);
    expect(auto(type: 'normal'), isFalse);
  });

  test('one at a time: waits while something else plays', () {
    expect(auto(playing: true), isFalse);
  });
}
