import 'api_definition.dart';
import 'retry_definition.dart';

class ExtractDefinition {
  final String path;
  final bool required;
  final dynamic eq;
  final List<dynamic>? inList;

  ExtractDefinition({
    required this.path,
    this.required = false,
    this.eq,
    this.inList,
  });

  factory ExtractDefinition.fromJson(dynamic json) {
    if (json is String) {
      return ExtractDefinition(path: json, required: false);
    } else if (json is Map<String, dynamic>) {
      return ExtractDefinition(
        path: json['path'] as String? ?? '',
        required: json['required'] as bool? ?? false,
        eq: json['eq'],
        inList: json['in'] is List ? json['in'] as List : null,
      );
    }
    throw FormatException('Invalid extraction definition format: $json');
  }
}

class AuthDefinition {
  final String type; // bearer, apiKey, custom
  final String source; // appInput, appCredential, serverReference
  final String key;
  final List<int>? rotateOn;
  final String? headerName;

  AuthDefinition({
    required this.type,
    required this.source,
    required this.key,
    this.rotateOn,
    this.headerName,
  });

  factory AuthDefinition.fromJson(Map<String, dynamic> json) {
    List<int>? parsedRotateOn;
    if (json['rotateOn'] is List) {
      parsedRotateOn = (json['rotateOn'] as List).map((e) => e as int).toList();
    }
    return AuthDefinition(
      type: json['type'] as String? ?? '',
      source: json['source'] as String? ?? '',
      key: json['key'] as String? ?? '',
      rotateOn: parsedRotateOn,
      headerName: json['headerName'] as String?,
    );
  }
}

class MultipartFileDefinition {
  final String path;
  final String? filename;
  final String? mimeType;

  MultipartFileDefinition({required this.path, this.filename, this.mimeType});

  factory MultipartFileDefinition.fromJson(Map<String, dynamic> json) {
    return MultipartFileDefinition(
      path: json['path'] as String? ?? '',
      filename: json['filename'] as String?,
      mimeType: json['mimeType'] as String?,
    );
  }
}

class CallDefinition extends ApiDefinition {
  final String method; // GET, POST, PUT, PATCH, DELETE
  final String url;
  final Map<String, dynamic>? headers;
  final Map<String, dynamic>? queryParams;
  final String bodyType; // none, json, form, multipart
  final dynamic body; // Can be Map, List, or String depending on bodyType
  final Map<String, MultipartFileDefinition>? multipartFiles; // Specific to bodyType == 'multipart'
  final AuthDefinition? auth;
  final int timeoutMs;
  final RetryDefinition? retry;
  final String responseType; // json
  final Map<String, ExtractDefinition>? extract;

  CallDefinition({
    required super.configVersion,
    required super.id,
    required this.method,
    required this.url,
    this.headers,
    this.queryParams,
    required this.bodyType,
    this.body,
    this.multipartFiles,
    this.auth,
    required this.timeoutMs,
    this.retry,
    required this.responseType,
    this.extract,
  }) : super(type: 'call');

  factory CallDefinition.fromJson(Map<String, dynamic> json, int configVersion) {
    final bodyType = json['bodyType'] as String? ?? 'none';
    dynamic bodyData;
    Map<String, MultipartFileDefinition>? parsedFiles;

    if (bodyType == 'multipart' && json['body'] is Map<String, dynamic>) {
      final bodyMap = json['body'] as Map<String, dynamic>;
      bodyData = bodyMap['fields'];
      if (bodyMap['files'] is Map<String, dynamic>) {
        final filesMap = bodyMap['files'] as Map<String, dynamic>;
        parsedFiles = filesMap.map(
          (key, val) => MapEntry(key, MultipartFileDefinition.fromJson(val as Map<String, dynamic>)),
        );
      }
    } else {
      bodyData = json['body'];
    }

    return CallDefinition(
      configVersion: configVersion,
      id: json['apiId'] as String? ?? '',
      method: (json['method'] as String? ?? 'GET').toUpperCase(),
      url: json['url'] as String? ?? '',
      headers: json['headers'] as Map<String, dynamic>?,
      queryParams: json['queryParams'] as Map<String, dynamic>?,
      bodyType: bodyType,
      body: bodyData,
      multipartFiles: parsedFiles,
      auth: json['auth'] != null ? AuthDefinition.fromJson(json['auth'] as Map<String, dynamic>) : null,
      timeoutMs: json['timeoutMs'] as int? ?? 30000,
      retry: json['retry'] != null ? RetryDefinition.fromJson(json['retry'] as Map<String, dynamic>) : null,
      responseType: json['responseType'] as String? ?? 'json',
      extract: json['extract'] != null && json['extract'] is Map<String, dynamic>
          ? (json['extract'] as Map<String, dynamic>).map((key, val) => MapEntry(key, ExtractDefinition.fromJson(val)))
          : null,
    );
  }
}
