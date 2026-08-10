import 'package:dio/dio.dart';
import '../errors/api_engine_error.dart';
import '../models/limits_definition.dart';

class ExecutionController {
  final String executionId;
  final int configVersion;
  final LimitsDefinition limits;
  final CancelToken cancelToken;
  final DateTime startTime;
  int _httpRequestsCount = 0;

  ExecutionController({
    required this.executionId,
    required this.configVersion,
    required this.limits,
    CancelToken? cancelToken,
  }) : cancelToken = cancelToken ?? CancelToken(),
       startTime = DateTime.now();

  int get httpRequestsCount => _httpRequestsCount;

  /// Throws ApiEngineException if duration or request budgets are exceeded.
  void checkBudget() {
    // 1. Duration check
    final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
    if (elapsedMs > limits.maxDurationMs) {
      throw ApiEngineException(
        type: 'executionTimeout',
        message: 'Flow execution exceeded duration limit of ${limits.maxDurationMs}ms.',
      );
    }

    // 2. Request count check
    if (_httpRequestsCount >= limits.maxHttpRequests) {
      throw ApiEngineException(
        type: 'requestLimit',
        message: 'Flow execution exceeded maximum request budget of ${limits.maxHttpRequests}.',
      );
    }
  }

  /// Increments HTTP request count and checks budgets.
  void incrementRequestCount() {
    _httpRequestsCount++;
    checkBudget();
  }

  /// Cancels the execution.
  void cancel([String? reason]) {
    cancelToken.cancel(reason ?? 'Execution cancelled by user');
  }

  /// Checks if cancelled.
  bool get isCancelled => cancelToken.isCancelled;
}
