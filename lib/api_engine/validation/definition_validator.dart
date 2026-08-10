import '../errors/api_engine_error.dart';

class DefinitionValidator {
  /// Validates the top-level configuration payload and throws ApiEngineException if invalid.
  static void validatePayload({
    required Map<String, dynamic> json,
    required String currentAppVersion,
  }) {
    // 1. Schema Version Check
    final schemaVersion = json['schemaVersion'];
    if (schemaVersion != 1) {
      throw ApiEngineException(
        type: 'configuration',
        message: 'Unsupported schemaVersion: $schemaVersion. Only version 1 is supported.',
      );
    }

    // 2. Config Version Check
    if (json['configVersion'] == null || json['configVersion'] is! int) {
      throw ApiEngineException(
        type: 'configuration',
        message: 'Invalid or missing configVersion.',
      );
    }

    // 3. Min App Version Check
    final minAppVersion = json['minAppVersion'] as String?;
    if (minAppVersion != null) {
      if (_isAppVersionOutdated(current: currentAppVersion, minRequired: minAppVersion)) {
        throw ApiEngineException(
          type: 'configuration',
          message: 'Application version $currentAppVersion is below minimum required version $minAppVersion.',
        );
      }
    }

    // 4. Parse & Validate Definitions
    final definitions = json['definitions'];
    if (definitions is! List) {
      throw ApiEngineException(
        type: 'configuration',
        message: 'Definitions must be a list.',
      );
    }

    final Set<String> apiIds = {};
    final Set<String> flowIds = {};
    final List<Map<String, dynamic>> flowDefs = [];

    for (var i = 0; i < definitions.length; i++) {
      final def = definitions[i];
      if (def is! Map<String, dynamic>) {
        throw ApiEngineException(
          type: 'configuration',
          message: 'Definition at index $i must be a JSON object.',
        );
      }

      final type = def['type'] as String?;
      if (type != 'call' && type != 'flow') {
        throw ApiEngineException(
          type: 'configuration',
          message: 'Definition at index $i has invalid type: $type. Expected "call" or "flow".',
        );
      }

      if (type == 'call') {
        final apiId = def['apiId'] as String?;
        if (apiId == null || apiId.isEmpty) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Call definition at index $i is missing apiId.',
          );
        }
        if (apiIds.contains(apiId)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Duplicate apiId found: $apiId',
          );
        }
        apiIds.add(apiId);

        // Validate HTTP Method
        final method = (def['method'] as String? ?? '').toUpperCase();
        const validMethods = {'GET', 'POST', 'PUT', 'PATCH', 'DELETE'};
        if (!validMethods.contains(method)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Invalid HTTP method "$method" for call definition "$apiId".',
          );
        }

        // Validate Body Type
        final bodyType = def['bodyType'] as String? ?? 'none';
        const validBodyTypes = {'none', 'json', 'form', 'multipart', 'binary'};
        if (!validBodyTypes.contains(bodyType)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Invalid bodyType "$bodyType" for call definition "$apiId".',
          );
        }
      } else if (type == 'flow') {
        final flowId = def['flowId'] as String?;
        if (flowId == null || flowId.isEmpty) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow definition at index $i is missing flowId.',
          );
        }
        if (flowIds.contains(flowId)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Duplicate flowId found: $flowId',
          );
        }
        flowIds.add(flowId);
        flowDefs.add(def);
      }
    }

    // 5. Cross-reference Flow Steps against Api IDs
    for (final flow in flowDefs) {
      final flowId = flow['flowId'] as String;
      final steps = flow['steps'];
      if (steps is! List) {
        throw ApiEngineException(
          type: 'configuration',
          message: 'Flow "$flowId" has missing or invalid steps list.',
        );
      }

      final Set<String> stepIds = {};
      for (var j = 0; j < steps.length; j++) {
        final step = steps[j];
        if (step is! Map<String, dynamic>) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow "$flowId" step at index $j is not a JSON object.',
          );
        }

        final stepId = step['stepId'] as String?;
        if (stepId == null || stepId.isEmpty) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow "$flowId" step at index $j is missing stepId.',
          );
        }
        if (stepIds.contains(stepId)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow "$flowId" has duplicate stepId: $stepId',
          );
        }
        stepIds.add(stepId);

        final apiId = step['apiId'] as String?;
        if (apiId == null || apiId.isEmpty) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow "$flowId" step "$stepId" is missing apiId.',
          );
        }

        if (!apiIds.contains(apiId)) {
          throw ApiEngineException(
            type: 'configuration',
            message: 'Flow "$flowId" step "$stepId" references missing apiId: "$apiId".',
          );
        }
      }
    }
  }

  /// Helper to compare two semantic version strings (e.g., "2.5.0" and "2.6.1").
  static bool _isAppVersionOutdated({required String current, required String minRequired}) {
    final currentParts = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final minParts = minRequired.split('.').map((e) => int.tryParse(e) ?? 0).toList();

    final maxLength = currentParts.length > minParts.length ? currentParts.length : minParts.length;
    for (var i = 0; i < maxLength; i++) {
      final currentVal = i < currentParts.length ? currentParts[i] : 0;
      final minVal = i < minParts.length ? minParts[i] : 0;

      if (currentVal < minVal) return true;
      if (currentVal > minVal) return false;
    }
    return false;
  }
}
