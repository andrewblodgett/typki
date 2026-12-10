/// Writing files so that a crash never leaves half of one behind.
library;

import 'dart:io';
import 'dart:math';

final _random = Random();

/// Writes [text] to a temporary file beside [file], then renames it over
/// [file], so readers see the old contents or the new, never a mix.
void writeTextAtomically(File file, String text) {
  file.parent.createSync(recursive: true);
  final name = file.uri.pathSegments.last;
  final temporary = File(
    '${file.parent.path}/.$name-${_random.nextInt(1 << 32).toRadixString(36)}',
  );
  try {
    temporary.writeAsStringSync(text, flush: true);
    temporary.renameSync(file.path);
  } catch (_) {
    if (temporary.existsSync()) temporary.deleteSync();
    rethrow;
  }
}
