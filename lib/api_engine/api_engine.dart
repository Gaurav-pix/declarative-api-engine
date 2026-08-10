import 'dart:math';
import 'package:dio/dio.dart';
import 'errors/api_engine_error.dart';
import 'execution/call_executor.dart';
import 'execution/execution_controller.dart';
import 'execution/flow_executor.dart';
import 'models/api_definition.dart';
import 'models/call_definition.dart';
import 'models/execution_result.dart';
import 'models/flow_definition.dart';
import 'models/limits_definition.dart';
import 'registry/definition_registry.dart';
import 'resolver/execution_context.dart';
import 'validation/definition_validator.dart';

class ApiEngine {
  final DefinitionRegistry _registry = DefinitionRegistry();
  late final CallExecutor _callExecutor;
  late final FlowExecutor _flowExecutor;

  ApiEngine({Dio? dio}) {
    final sharedDio = dio ?? Dio();
    _callExecutor = CallExecutor(dio: sharedDio);
    _flowExecutor = FlowExecutor(registry: _registry, callExecutor: _callExecutor);
  }

  DefinitionRegistry get registry => _registry;

  /// Initializes the API engine with the remote JSON config after validation.
  void initialize({required Map<String, dynamic> jsonPayload, required String appVersion}) {
    // 1. Validate JSON payload
    DefinitionValidator.validatePayload(json: jsonPayload, currentAppVersion: appVersion);

    // 2. Parse payload definitions
    final configVersion = jsonPayload['configVersion'] as int;
    final defsList = jsonPayload['definitions'] as List;
    final List<ApiDefinition> parsedDefinitions = [];

    for (final def in defsList) {
      parsedDefinitions.add(ApiDefinition.fromJson(def as Map<String, dynamic>, configVersion));
    }

    // 3. Register definitions
    _registry.registerAll(parsedDefinitions, configVersion);
  }

  /// Executes a single call capability.
  Future<ExecutionResult> executeCall(
    String apiId, {
    Map<String, dynamic>? userInput,
    Map<String, dynamic>? context,
    Map<String, dynamic>? env,
    Map<String, dynamic>? device,
    CancelToken? cancelToken,
  }) async {
    final executionId = _generateId();
    final callDef = _registry.getCall(apiId);

    if (callDef == null) {
      return ExecutionResult(
        executionId: executionId,
        status: 'failed',
        outputs: const {},
        error: ExecutionError(type: 'validation', message: 'API ID "$apiId" is not registered in the API engine.'),
      );
    }

    // Single calls use a conservative default limit
    final defaultLimits = LimitsDefinition(maxHttpRequests: 5, maxDurationMs: 60000);
    final controller = ExecutionController(
      executionId: executionId,
      configVersion: callDef.configVersion,
      limits: defaultLimits,
      cancelToken: cancelToken,
    );

    final execContext = ExecutionContext(userInput: userInput, context: context, env: env, device: device);

    try {
      final outputs = await _callExecutor.execute(callDef: callDef, context: execContext, controller: controller);
      return ExecutionResult(executionId: executionId, status: 'completed', outputs: outputs);
    } on ApiEngineException catch (e) {
      return ExecutionResult(
        executionId: executionId,
        status: controller.isCancelled ? 'cancelled' : 'failed',
        outputs: const {},
        error: e.toExecutionError(),
      );
    } catch (e, stack) {
      return ExecutionResult(
        executionId: executionId,
        status: 'failed',
        outputs: const {},
        error: ExecutionError(
          type: 'network',
          message: 'An unexpected execution error occurred: $e\n$stack',
        ),
      );
    }
  }

  /// Executes a multi-step flow capability.
  Future<ExecutionResult> executeFlow(
    String flowId, {
    Map<String, dynamic>? userInput,
    Map<String, dynamic>? context,
    Map<String, dynamic>? env,
    Map<String, dynamic>? device,
    CancelToken? cancelToken,
    void Function(String stepId, double progress)? onStepProgress,
  }) async {
    final executionId = _generateId();
    final flowDef = _registry.getFlow(flowId);

    if (flowDef == null) {
      return ExecutionResult(
        executionId: executionId,
        status: 'failed',
        outputs: const {},
        error: ExecutionError(type: 'validation', message: 'Flow ID "$flowId" is not registered in the API engine.'),
      );
    }

    // Set flow-level limits or default conservative budget
    final limits = flowDef.limits ?? LimitsDefinition(maxHttpRequests: 30, maxDurationMs: 180000);
    final controller = ExecutionController(
      executionId: executionId,
      configVersion: flowDef.configVersion,
      limits: limits,
      cancelToken: cancelToken,
    );

    final execContext = ExecutionContext(userInput: userInput, context: context, env: env, device: device);

    try {
      final outputs = await _flowExecutor.execute(
        flowDef: flowDef,
        context: execContext,
        controller: controller,
        onStepProgress: onStepProgress,
      );
      return ExecutionResult(executionId: executionId, status: 'completed', outputs: outputs);
    } on ApiEngineException catch (e) {
      return ExecutionResult(
        executionId: executionId,
        status: controller.isCancelled ? 'cancelled' : 'failed',
        outputs: const {},
        error: e.toExecutionError(),
      );
    } catch (e, stack) {
      return ExecutionResult(
        executionId: executionId,
        status: 'failed',
        outputs: const {},
        error: ExecutionError(
          type: 'network',
          message: 'An unexpected execution error occurred: $e\n$stack',
        ),
      );
    }
  }

  String _generateId() {
    final rand = Random();
    final codeUnits = List.generate(8, (index) => rand.nextInt(26) + 97);
    return String.fromCharCodes(codeUnits) + DateTime.now().millisecondsSinceEpoch.toString();
  }
}
