class ExecutionError {
  final String type; // validation, resolution, network, timeout, http, parsing, extraction, file, authentication, configuration, security, requestLimit, executionTimeout, cancelled
  final String? code;
  final String message;
  final bool retryable;

  ExecutionError({
    required this.type,
    this.code,
    required this.message,
    this.retryable = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      if (code != null) 'code': code,
      'message': message,
      'retryable': retryable,
    };
  }

  @override
  String toString() => '[$type] $message (code: $code, retryable: $retryable)';
}

class ExecutionResult {
  final String executionId;
  final String status; // 'completed', 'failed', 'cancelled', 'timedOut', 'skipped'
  final String? stepId; // stepId where it failed, if applicable
  final Map<String, dynamic> outputs;
  final ExecutionError? error;

  ExecutionResult({
    required this.executionId,
    required this.status,
    this.stepId,
    required this.outputs,
    this.error,
  });

  Map<String, dynamic> toJson() {
    return {
      'executionId': executionId,
      'status': status,
      if (stepId != null) 'stepId': stepId,
      'outputs': outputs,
      if (error != null) 'error': error!.toJson(),
    };
  }
}
