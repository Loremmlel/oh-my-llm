import 'package:oh_my_llm/bootstrap.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

Future<void> main() async {
  VideoPlayerMediaKit.ensureInitialized(windows: true);
  await bootstrap();
}
