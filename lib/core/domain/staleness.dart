/// Whether a stored card needs re-rendering: it does when its header or the
/// renderer has changed since it was rendered.
bool isStale({
  required String storedPreambleHash,
  required String storedRendererVersion,
  required String currentPreambleHash,
  required String currentRendererVersion,
}) => storedPreambleHash != currentPreambleHash || storedRendererVersion != currentRendererVersion;
