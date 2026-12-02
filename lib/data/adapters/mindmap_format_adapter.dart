/// Diagnostic report recording any downgraded or ignored fields during conversion.
class ConversionReport {
  const ConversionReport({this.warnings = const <String>[]});

  final List<String> warnings;

  bool get hasWarnings => warnings.isNotEmpty;
}

/// Result wrapper returned by [MindMapFormatAdapter] conversions.
class MindMapConversionResult<T> {
  const MindMapConversionResult({
    required this.data,
    this.report = const ConversionReport(),
  });

  final T data;
  final ConversionReport report;
}

/// Abstract adapter interface for migrating external mind map JSON formats
/// to and from Slate's native `mind_map_flutter` representation.
abstract interface class MindMapFormatAdapter {
  /// Stable identifier for this external format (e.g., `simple-mind-map`).
  String get formatId;

  /// Supported file extensions (lowercase, including leading dot).
  List<String> get supportedExtensions;

  /// Returns true if [rawJson] matches this external format's structure.
  bool canParse(Map<String, dynamic> rawJson);

  /// Converts external format JSON into a `mind_map_flutter`-compatible map.
  MindMapConversionResult<Map<String, dynamic>> importToNative(
    Map<String, dynamic> externalJson,
  );

  /// Converts a `mind_map_flutter` JSON map into the external format JSON.
  MindMapConversionResult<Map<String, dynamic>> exportFromNative(
    Map<String, dynamic> nativeJson,
  );
}
