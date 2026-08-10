import 'condition_definition.dart';

class PollDefinition {
  final int intervalMs;
  final String backoff; // 'exponential', 'linear', 'none'
  final int maxAttempts;
  final int? timeoutMs;
  final ConditionDefinition stopCondition;

  PollDefinition({
    required this.intervalMs,
    required this.backoff,
    required this.maxAttempts,
    this.timeoutMs,
    required this.stopCondition,
  });

  factory PollDefinition.fromJson(Map<String, dynamic> json) {
    return PollDefinition(
      intervalMs: json['intervalMs'] as int? ?? 2000,
      backoff: json['backoff'] as String? ?? 'none',
      maxAttempts: json['maxAttempts'] as int? ?? 10,
      timeoutMs: json['timeoutMs'] as int?,
      stopCondition: ConditionDefinition.fromJson(
        json['stopCondition'] as Map<String, dynamic>,
      ),
    );
  }
}
