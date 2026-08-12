class ExecutionContext {
  final Map<String, dynamic> userInput;
  final Map<String, dynamic> context;
  final Map<String, dynamic> env;
  final Map<String, dynamic> device;
  final Map<String, Map<String, dynamic>> steps; // Maps stepId -> {'outputs': Map}
  Map<String, dynamic>? poll; // Maps 'response' -> decoded body (e.g. Map or List)
  final Map<String, int> activeKeyIndices = {}; // Maps "source.key" -> active key index

  ExecutionContext({
    Map<String, dynamic>? userInput,
    Map<String, dynamic>? context,
    Map<String, dynamic>? env,
    Map<String, dynamic>? device,
  })  : userInput = userInput != null ? Map<String, dynamic>.from(userInput) : {},
        context = context != null ? Map<String, dynamic>.from(context) : {},
        env = env != null ? Map<String, dynamic>.from(env) : {},
        device = device != null ? Map<String, dynamic>.from(device) : {},
        steps = {};

  void addStepOutputs(String stepId, Map<String, dynamic> outputs) {
    steps[stepId] = {'outputs': outputs};
  }

  void setPollResponse(dynamic response) {
    poll = {'response': response};
  }

  void clearPollResponse() {
    poll = null;
  }
}
