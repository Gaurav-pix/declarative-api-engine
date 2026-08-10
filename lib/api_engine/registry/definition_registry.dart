import '../models/api_definition.dart';
import '../models/call_definition.dart';
import '../models/flow_definition.dart';

class DefinitionRegistry {
  int _configVersion = 0;
  final Map<String, CallDefinition> _calls = {};
  final Map<String, FlowDefinition> _flows = {};

  int get configVersion => _configVersion;

  void registerAll(List<ApiDefinition> definitions, int configVersion) {
    _configVersion = configVersion;
    _calls.clear();
    _flows.clear();

    for (final def in definitions) {
      if (def is CallDefinition) {
        _calls[def.id] = def;
      } else if (def is FlowDefinition) {
        _flows[def.id] = def;
      }
    }
  }

  void clear() {
    _configVersion = 0;
    _calls.clear();
    _flows.clear();
  }

  CallDefinition? getCall(String apiId) => _calls[apiId];
  FlowDefinition? getFlow(String flowId) => _flows[flowId];

  List<CallDefinition> getAllCalls() => _calls.values.toList();
  List<FlowDefinition> getAllFlows() => _flows.values.toList();
}
