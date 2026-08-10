import 'call_definition.dart';
import 'flow_definition.dart';

abstract class ApiDefinition {
  final int configVersion;
  final String id; // apiId or flowId
  final String type; // 'call' or 'flow'

  ApiDefinition({
    required this.configVersion,
    required this.id,
    required this.type,
  });

  factory ApiDefinition.fromJson(Map<String, dynamic> json, int configVersion) {
    final type = json['type'] as String?;
    if (type == 'call') {
      return CallDefinition.fromJson(json, configVersion);
    } else if (type == 'flow') {
      return FlowDefinition.fromJson(json, configVersion);
    } else {
      throw FormatException('Unsupported definition type: $type');
    }
  }
}

