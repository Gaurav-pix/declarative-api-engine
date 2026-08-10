class RetryDefinition {
  final int maxAttempts;
  final String backoff; // 'exponential', 'linear', 'none'
  final int delayMs;
  final List<int> retryOn;

  RetryDefinition({
    required this.maxAttempts,
    required this.backoff,
    required this.delayMs,
    required this.retryOn,
  });

  factory RetryDefinition.fromJson(Map<String, dynamic> json) {
    return RetryDefinition(
      maxAttempts: json['maxAttempts'] as int? ?? 3,
      backoff: json['backoff'] as String? ?? 'none',
      delayMs: json['delayMs'] as int? ?? 1000,
      retryOn: (json['retryOn'] as List?)?.map((e) => e as int).toList() ??
          const [408, 429, 502, 503, 504],
    );
  }
}
