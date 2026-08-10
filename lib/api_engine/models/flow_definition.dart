import 'api_definition.dart';
import 'input_definition.dart';
import 'limits_definition.dart';
import 'step_definition.dart';

class FlowDefinition extends ApiDefinition {
  final Map<String, InputDefinition>? requiredInputs;
  final LimitsDefinition? limits;
  final List<StepDefinition> steps;

  FlowDefinition({
    required super.configVersion,
    required super.id,
    this.requiredInputs,
    this.limits,
    required this.steps,
  }) : super(type: 'flow');

  factory FlowDefinition.fromJson(Map<String, dynamic> json, int configVersion) {
    Map<String, InputDefinition>? inputs;
    if (json['requiredInputs'] is Map<String, dynamic>) {
      final inputsMap = json['requiredInputs'] as Map<String, dynamic>;
      inputs = inputsMap.map(
        (key, val) => MapEntry(key, InputDefinition.fromJson(key, val as Map<String, dynamic>)),
      );
    }

    return FlowDefinition(
      configVersion: configVersion,
      id: json['flowId'] as String? ?? '',
      requiredInputs: inputs,
      limits: json['limits'] != null ? LimitsDefinition.fromJson(json['limits'] as Map<String, dynamic>) : null,
      steps: (json['steps'] as List?)
              ?.map((e) => StepDefinition.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}
