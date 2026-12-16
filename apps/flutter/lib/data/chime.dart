// FO-4: the focus timer's phase-end chime, the one sound the app makes. Fire-and-forget: no audio
// device, a browser that has not had a tap yet or a decode failure never reaches the timer.

import 'package:audioplayers/audioplayers.dart';

AudioPlayer? _player;

/// Plays the chime once.
Future<void> playChime() async {
  try {
    final p = _player ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
    await p.stop();
    await p.play(AssetSource('sounds/chime.wav'));
  } on Object {
    // A sound that cannot play is only a silent phase end.
  }
}
