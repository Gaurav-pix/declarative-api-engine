class LimitsDefinition {
  final int maxHttpRequests;
  final int maxDurationMs;

  LimitsDefinition({
    required this.maxHttpRequests,
    required this.maxDurationMs,
  });

  factory LimitsDefinition.fromJson(Map<String, dynamic> json) {
    return LimitsDefinition(
      maxHttpRequests: json['maxHttpRequests'] as int? ?? 30,
      maxDurationMs: json['maxDurationMs'] as int? ?? 180000,
    );
  }
}
