import '../errors/api_engine_error.dart';
import '../models/call_definition.dart';
import '../models/condition_definition.dart';
import '../models/flow_definition.dart';
import '../models/step_definition.dart';
import '../registry/definition_registry.dart';
import '../resolver/execution_context.dart';
import '../resolver/value_resolver.dart';
import 'call_executor.dart';
import 'execution_controller.dart';

class FlowExecutor {
  final DefinitionRegistry _registry;
  final CallExecutor _callExecutor;

  FlowExecutor({
    required DefinitionRegistry registry,
    CallExecutor? callExecutor,
  })  : _registry = registry, _callExecutor = callExecutor ?? CallExecutor();

  Future<Map<String, dynamic>> execute({
    required FlowDefinition flowDef,
    required ExecutionContext context,
    required ExecutionController controller,
    void Function(String stepId, double progress)? onStepProgress,
  }) async {
    // 1. Validate Flow Inputs
    _validateInputs(flowDef, context);

    // 2. Sequential Step Execution Pointer Loop
    int pointer = 0;
    final steps = flowDef.steps;

    while (pointer < steps.length) {
      controller.checkBudget();

      final step = steps[pointer];
      final callDef = _registry.getCall(step.apiId);

      if (callDef == null) {
        throw ApiEngineException(
          type: 'validation',
          message: 'Step "${step.stepId}" references unknown call API ID: "${step.apiId}"',
        );
      }

      // Check Step Condition if present
      if (step.condition != null) {
        final conditionMatches = _evaluateCondition(step.condition!, context);
        if (!conditionMatches) {
          // Skip this step
          pointer++;
          continue;
        }
      }

      try {
        if (step.poll != null) {
          // Perform Polling Loop
          final poll = step.poll!;
          int pollAttempt = 0;
          final int interval = poll.intervalMs;
          dynamic finalResponseBody;

          while (pollAttempt < poll.maxAttempts) {
            controller.checkBudget();

            // Run the HTTP call raw
            final responseBody = await _callExecutor.executeRaw(
              callDef: callDef,
              context: context,
              controller: controller,
              onProgress: (prog) {
                if (onStepProgress != null) {
                  onStepProgress(step.stepId, prog);
                }
              },
            );

            // Update poll context variables
            context.setPollResponse(responseBody);

            // Check if stopCondition met
            if (_evaluateCondition(poll.stopCondition, context)) {
              finalResponseBody = responseBody;
              context.clearPollResponse();
              break;
            }

            pollAttempt++;
            if (pollAttempt >= poll.maxAttempts) {
              throw ApiEngineException(
                type: 'timeout',
                message: 'Polling step "${step.stepId}" reached max attempts ${poll.maxAttempts} without matching stopCondition.',
              );
            }

            // Sleep with backoff
            int sleepMs = interval;
            if (poll.backoff == 'exponential') {
              sleepMs = interval * (1 << (pollAttempt - 1));
            } else if (poll.backoff == 'linear') {
              sleepMs = interval * pollAttempt;
            }

            // Check budget before delay
            controller.checkBudget();
            await Future.delayed(Duration(milliseconds: sleepMs));
          }

          // Extract outputs from the final resolved response
          final extracted = CallExecutor.extractOutputs(finalResponseBody, callDef.extract);
          context.addStepOutputs(step.stepId, extracted);
        } else {
          // Regular single call execution
          final extracted = await _callExecutor.execute(
            callDef: callDef,
            context: context,
            controller: controller,
            onProgress: (prog) {
              if (onStepProgress != null) {
                onStepProgress(step.stepId, prog);
              }
            },
          );
          context.addStepOutputs(step.stepId, extracted);
        }

        pointer++;
      } catch (e) {
        if (step.onFailure == 'continue') {
          // Add empty outputs to step block so later resolutions don't crash
          context.addStepOutputs(step.stepId, {});
          pointer++;
        } else if (step.onFailure == 'jump' && step.jumpToStep != null) {
          final targetIdx = steps.indexWhere((s) => s.stepId == step.jumpToStep);
          if (targetIdx != -1) {
            pointer = targetIdx;
          } else {
            // Jump step not found, abort
            rethrow;
          }
        } else {
          // Default is 'abort'
          rethrow;
        }
      }
    }

    // 3. Accumulate and return outputs of all executed steps
    final Map<String, dynamic> finalFlowOutputs = {};
    for (final step in steps) {
      if (context.steps.containsKey(step.stepId)) {
        final stepOutputs = context.steps[step.stepId]!['outputs'];
        if (stepOutputs is Map<String, dynamic>) {
          finalFlowOutputs.addAll(stepOutputs);
        }
      }
    }
    return finalFlowOutputs;
  }

  void _validateInputs(FlowDefinition flow, ExecutionContext context) {
    if (flow.requiredInputs == null) return;

    flow.requiredInputs!.forEach((name, inputDef) {
      final val = context.userInput[name] ?? inputDef.defaultValue;

      if (val == null) {
        if (inputDef.required) {
          throw ApiEngineException(
            type: 'validation',
            message: 'Missing required user input: "$name"',
          );
        }
        return;
      }

      // Populate default if missing
      if (!context.userInput.containsKey(name)) {
        context.userInput[name] = val;
      }

      // Validate Type
      if (inputDef.type == 'string') {
        if (val is! String) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" must be a string.',
          );
        }
        if (inputDef.minLength != null && val.length < inputDef.minLength!) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" length of ${val.length} is less than minLength ${inputDef.minLength}.',
          );
        }
        if (inputDef.maxLength != null && val.length > inputDef.maxLength!) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" length of ${val.length} exceeds maxLength ${inputDef.maxLength}.',
          );
        }
      } else if (inputDef.type == 'number') {
        if (val is! num) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" must be a number.',
          );
        }
        if (inputDef.min != null && val < inputDef.min!) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" value of $val is less than min limit ${inputDef.min}.',
          );
        }
        if (inputDef.max != null && val > inputDef.max!) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" value of $val exceeds max limit ${inputDef.max}.',
          );
        }
      } else if (inputDef.type == 'boolean') {
        if (val is! bool) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" must be a boolean.',
          );
        }
      } else if (inputDef.type == 'file') {
        if (val is! String) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" must be a file path string.',
          );
        }
        if (val.isEmpty) {
          throw ApiEngineException(
            type: 'validation',
            message: 'User input "$name" file path is empty.',
          );
        }
      } else {
        throw ApiEngineException(
          type: 'configuration',
          message: 'Unsupported user input validation type: "${inputDef.type}" for input "$name".',
        );
      }
    });
  }

  bool _evaluateCondition(ConditionDefinition cond, ExecutionContext context) {
    if (cond.op == 'and') {
      if (cond.conditions == null) return true;
      return cond.conditions!.every((c) => _evaluateCondition(c, context));
    } else if (cond.op == 'or') {
      if (cond.conditions == null) return false;
      return cond.conditions!.any((c) => _evaluateCondition(c, context));
    } else if (cond.op == 'not') {
      if (cond.conditions == null || cond.conditions!.isEmpty) return false;
      return !_evaluateCondition(cond.conditions!.first, context);
    }

    dynamic pathVal = cond.path != null ? ValueResolver.resolve(cond.path!, context) : null;
    if (pathVal is OmittedValue) {
      pathVal = null;
    }
    dynamic resolvedValue = cond.value != null ? ValueResolver.resolve(cond.value, context) : null;
    if (resolvedValue is OmittedValue) {
      resolvedValue = null;
    }

    switch (cond.op) {
      case 'exists':
        return pathVal != null;
      case 'notExists':
        return pathVal == null;
      case 'eq':
        return pathVal == resolvedValue;
      case 'neq':
        return pathVal != resolvedValue;
      case 'gt':
        if (pathVal is num && resolvedValue is num) return pathVal > resolvedValue;
        return false;
      case 'gte':
        if (pathVal is num && resolvedValue is num) return pathVal >= resolvedValue;
        return false;
      case 'lt':
        if (pathVal is num && resolvedValue is num) return pathVal < resolvedValue;
        return false;
      case 'lte':
        if (pathVal is num && resolvedValue is num) return pathVal <= resolvedValue;
        return false;
      case 'in':
        if (resolvedValue is List) return resolvedValue.contains(pathVal);
        return false;
      case 'notIn':
        if (resolvedValue is List) return !resolvedValue.contains(pathVal);
        return true;
      case 'contains':
        if (pathVal is String && resolvedValue is String) return pathVal.contains(resolvedValue);
        if (pathVal is List) return pathVal.contains(resolvedValue);
        return false;
      default:
        return false;
    }
  }
}
