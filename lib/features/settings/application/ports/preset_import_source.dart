import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oh_my_llm/features/settings/data/prompts/file_preset_import_source.dart';

typedef SelectedPresetFile = ({String name, String text});

final presetImportSourceProvider =
    Provider<Future<SelectedPresetFile?> Function()>((ref) {
      return pickPresetImportFile;
    });
