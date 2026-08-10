class ConditionDefinition {
  final String op; // eq, neq, gt, gte, lt, lte, in, notIn, exists, notExists, contains, and, or, not
  final String? path;
  final dynamic value;
  final List<ConditionDefinition>? conditions;

  ConditionDefinition({
    required this.op,
    this.path,
    this.value,
    this.conditions,
  });

  factory ConditionDefinition.fromJson(Map<String, dynamic> json) {
    return ConditionDefinition(
      op: json['op'] as String? ?? 'eq',
      path: json['path'] as String?,
      value: json['value'],
      conditions: (json['conditions'] as List?)
          ?.map((e) => ConditionDefinition.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
