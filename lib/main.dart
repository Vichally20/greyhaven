import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/grayhaven_app.dart';
import 'app/session.dart';
import 'services/audio_service.dart';
import 'services/save_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Landscape only, full screen: the game is designed for a 1280 x 720 landscape view.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  final saves = await SaveService.open();
  final audio = AudioService();
  await audio.init();

  runApp(GrayhavenApp(session: Session(saves), audio: audio));
}
