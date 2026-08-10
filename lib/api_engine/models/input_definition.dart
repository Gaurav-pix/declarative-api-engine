class InputDefinition {
  final String name;
  final String type; // 'string', 'number', 'boolean', 'file'
  final bool required;
  final dynamic defaultValue;
  final double? min;
  final double? max;
  final int? minLength;
  final int? maxLength;
  final List<String>? accept;

  InputDefinition({
    required this.name,
    required this.type,
    this.required = false,
    this.defaultValue,
    this.min,
    this.max,
    this.minLength,
    this.maxLength,
    this.accept,
  });

  factory InputDefinition.fromJson(String name, Map<String, dynamic> json) {
    return InputDefinition(
      name: name,
      type: json['type'] as String? ?? 'string',
      required: json['required'] as bool? ?? false,
      defaultValue: json['default'],
      min: (json['min'] as num?)?.toDouble(),
      max: (json['max'] as num?)?.toDouble(),
      minLength: json['minLength'] as int?,
      maxLength: json['maxLength'] as int?,
      accept: (json['accept'] as List?)?.map((e) => e.toString()).toList(),
    );
  }
}
