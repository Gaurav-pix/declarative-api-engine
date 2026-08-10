import 'condition_definition.dart';
import 'poll_definition.dart';

class StepDefinition {
  final String stepId;
  final String apiId;
  final String onFailure; // 'abort', 'continue', 'jump'
  final String? jumpToStep;
  final ConditionDefinition? condition;
  final PollDefinition? poll;

  StepDefinition({
    required this.stepId,
    required this.apiId,
    required this.onFailure,
    this.jumpToStep,
    this.condition,
    this.poll,
  });

  factory StepDefinition.fromJson(Map<String, dynamic> json) {
    return StepDefinition(
      stepId: json['stepId'] as String? ?? '',
      apiId: json['apiId'] as String? ?? '',
      onFailure: json['onFailure'] as String? ?? 'abort',
      jumpToStep: json['jumpToStep'] as String?,
      condition: json['condition'] != null
          ? ConditionDefinition.fromJson(json['condition'] as Map<String, dynamic>)
          : null,
      poll: json['poll'] != null
          ? PollDefinition.fromJson(json['poll'] as Map<String, dynamic>)
          : null,
    );
  }
}
