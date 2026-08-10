import '../models/execution_result.dart';

class ApiEngineException implements Exception {
  final String type; // validation, resolution, network, timeout, http, parsing, extraction, file, authentication, configuration, security, requestLimit, executionTimeout, cancelled
  final String message;
  final String? code;
  final bool retryable;

  ApiEngineException({
    required this.type,
    required this.message,
    this.code,
    this.retryable = false,
  });

  ExecutionError toExecutionError() {
    return ExecutionError(
      type: type,
      code: code,
      message: message,
      retryable: retryable,
    );
  }

  @override
  String toString() => 'ApiEngineException($type): $message (code: $code, retryable: $retryable)';
}
