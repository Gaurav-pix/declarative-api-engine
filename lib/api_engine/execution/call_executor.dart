import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart';
import '../errors/api_engine_error.dart';
import '../models/call_definition.dart';
import '../resolver/execution_context.dart';
import '../resolver/value_resolver.dart';
import 'execution_controller.dart';

/// Logs only in debug builds; release builds print nothing.
void _log(String message) {
  if (kDebugMode) debugPrint('[ApiEngine] $message');
}

class CallExecutor {
  final Dio _dio;

  CallExecutor({Dio? dio}) : _dio = dio ?? Dio();

  Future<dynamic> executeRaw({
    required CallDefinition callDef,
    required ExecutionContext context,
    required ExecutionController controller,
    void Function(double progress)? onProgress,
  }) async {
    final auth = callDef.auth;
    dynamic rawTokenVal;
    if (auth != null) {
      if (auth.source == 'appInput') {
        rawTokenVal = context.userInput[auth.key];
      } else if (auth.source == 'appCredential') {
        rawTokenVal = context.context[auth.key];
      } else if (auth.source == 'serverReference') {
        rawTokenVal = context.env[auth.key];
      }
    }

    if (auth != null && rawTokenVal is List && rawTokenVal.isNotEmpty) {
      final keyList = rawTokenVal;
      final String lookupKey = '${auth.source}.${auth.key}';
      int activeIdx = context.activeKeyIndices[lookupKey] ?? 0;
      if (activeIdx < 0 || activeIdx >= keyList.length) {
        activeIdx = 0;
      }

      final int originalStartIdx = activeIdx;
      ApiEngineException? lastError;

      for (int i = 0; i < keyList.length; i++) {
        final int currentIdx = (originalStartIdx + i) % keyList.length;
        final String currentToken = keyList[currentIdx].toString();

        try {
          final result = await _executeRawWithToken(
            callDef: callDef,
            context: context,
            controller: controller,
            onProgress: onProgress,
            token: currentToken,
          );
          // Store successful index
          context.activeKeyIndices[lookupKey] = currentIdx;
          return result;
        } on ApiEngineException catch (e) {
          lastError = e;
          final statusCode = int.tryParse(e.code ?? '');
          final bool shouldRotate = _shouldRotateOnError(auth.rotateOn, statusCode, e);
          if (shouldRotate && i < keyList.length - 1) {
            _log('Key rotation triggered for ${callDef.id} on index $currentIdx. Trying next key.');
            // Update active index to next candidate
            context.activeKeyIndices[lookupKey] = (currentIdx + 1) % keyList.length;
            continue;
          } else {
            rethrow;
          }
        }
      }
      if (lastError != null) {
        throw lastError;
      }
    }

    // Default / Single key case
    String? token;
    if (auth != null) {
      token = rawTokenVal?.toString();
    }
    return _executeRawWithToken(
      callDef: callDef,
      context: context,
      controller: controller,
      onProgress: onProgress,
      token: token,
    );
  }

  bool _shouldRotateOnError(List<int>? rotateOn, int? statusCode, ApiEngineException e) {
    if (rotateOn != null) {
      if (statusCode != null && rotateOn.contains(statusCode)) {
        return true;
      }
      return false;
    }
    // Default: rotate on any failure
    return true;
  }

  Future<dynamic> _executeRawWithToken({
    required CallDefinition callDef,
    required ExecutionContext context,
    required ExecutionController controller,
    void Function(double progress)? onProgress,
    String? token,
  }) async {
    // 1. Resolve URL, headers, and query parameters
    final resolvedUrl = ValueResolver.resolve(callDef.url, context) as String;
    
    final Map<String, dynamic> resolvedHeaders = {};
    if (callDef.headers != null) {
      resolvedHeaders.addAll(
        ValueResolver.resolve(callDef.headers, context) as Map<String, dynamic>,
      );
    }

    final Map<String, dynamic> resolvedQueryParams = {};
    if (callDef.queryParams != null) {
      resolvedQueryParams.addAll(
        ValueResolver.resolve(callDef.queryParams, context) as Map<String, dynamic>,
      );
    }

    // 2. Resolve Auth if defined and token is available
    if (callDef.auth != null && token != null && token.isNotEmpty) {
      final auth = callDef.auth!;
      if (auth.type == 'bearer') {
        resolvedHeaders['Authorization'] = 'Bearer $token';
      } else if (auth.type == 'apiKey') {
        resolvedHeaders['X-API-Key'] = token;
      } else if (auth.type == 'custom' && auth.headerName != null && auth.headerName!.isNotEmpty) {
        resolvedHeaders[auth.headerName!] = token;
      }
    }

    // 3. Resolve Request Body
    dynamic requestData;
    if (callDef.bodyType == 'json') {
      if (callDef.body != null) {
        requestData = ValueResolver.resolve(callDef.body, context);
      }
    } else if (callDef.bodyType == 'form') {
      if (callDef.body != null) {
        requestData = ValueResolver.resolve(callDef.body, context);
      }
    } else if (callDef.bodyType == 'binary') {
      if (callDef.body != null) {
        final resolvedPath = ValueResolver.resolve(callDef.body, context) as String?;
        if (resolvedPath == null || resolvedPath.isEmpty) {
          throw ApiEngineException(
            type: 'file',
            message: 'Failed to resolve filepath for binary upload body.',
          );
        }
        final file = File(resolvedPath);
        if (!await file.exists()) {
          throw ApiEngineException(
            type: 'file',
            message: 'File not found at path: "$resolvedPath" for binary upload body.',
          );
        }
        requestData = await file.readAsBytes();
      }
    } else if (callDef.bodyType == 'multipart') {
      final Map<String, dynamic> resolvedFields = {};
      if (callDef.body != null) {
        resolvedFields.addAll(
          ValueResolver.resolve(callDef.body, context) as Map<String, dynamic>,
        );
      }

      if (callDef.multipartFiles != null) {
        for (final entry in callDef.multipartFiles!.entries) {
          final fileKey = entry.key;
          final fileDef = entry.value;
          
          final resolvedPath = ValueResolver.resolve(fileDef.path, context) as String?;
          if (resolvedPath == null || resolvedPath.isEmpty) {
            throw ApiEngineException(
              type: 'file',
              message: 'Failed to resolve filepath for multipart key: "$fileKey"',
            );
          }

          final file = File(resolvedPath);
          if (!await file.exists()) {
            throw ApiEngineException(
              type: 'file',
              message: 'File not found at path: "$resolvedPath" for key: "$fileKey"',
            );
          }

          final resolvedFilename = fileDef.filename != null
              ? ValueResolver.resolve(fileDef.filename, context) as String?
              : null;
          final resolvedMime = fileDef.mimeType != null
              ? ValueResolver.resolve(fileDef.mimeType, context) as String?
              : null;

          resolvedFields[fileKey] = await MultipartFile.fromFile(
            resolvedPath,
            filename: resolvedFilename,
            contentType: resolvedMime != null ? MediaType.parse(resolvedMime) : null,
          );
        }
      }
      requestData = FormData.fromMap(resolvedFields);
    }

    // 4. Perform Request with Retry Loop
    final retry = callDef.retry;
    final int maxAttempts = retry?.maxAttempts ?? 1;
    final int delayMs = retry?.delayMs ?? 1000;
    final String backoff = retry?.backoff ?? 'none';
    final List<int> retryOn = retry?.retryOn ?? const [408, 429, 502, 503, 504];

    int attempt = 0;
    Response? response;

    while (attempt < maxAttempts) {
      controller.checkBudget();
      controller.incrementRequestCount();
      attempt++;

      try {
        final options = Options(
          method: callDef.method,
          headers: resolvedHeaders,
          sendTimeout: Duration(milliseconds: callDef.timeoutMs),
          receiveTimeout: Duration(milliseconds: callDef.timeoutMs),
          responseType: ResponseType.json,
        );

        response = await _dio.request(
          resolvedUrl,
          data: requestData,
          queryParameters: resolvedQueryParams,
          options: options,
          cancelToken: controller.cancelToken,
          onSendProgress: (sent, total) {
            if (onProgress != null && total > 0) {
              onProgress(sent / total);
            }
          },
        );

        _log("Response for ${callDef.id}: ${response.statusCode} - ${response.data}");

        break; // Success, break out of loop
      } on DioException catch (e) {
        _log("Request failed for ${callDef.id}: ${e.response?.statusCode} - ${e.response?.data}");
        if (e.type == DioExceptionType.cancel) {
          throw ApiEngineException(
            type: 'cancelled',
            message: 'Request was cancelled.',
          );
        }

        final statusCode = e.response?.statusCode;
        final bool isRetryableStatus = statusCode != null && retryOn.contains(statusCode);
        final bool isTimeout = e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.receiveTimeout;

        final bool shouldRetry = (isRetryableStatus || isTimeout) && attempt < maxAttempts;

        if (!shouldRetry) {
          throw _mapDioException(e);
        }

        // Apply backoff delay
        int sleepMs = delayMs;
        if (backoff == 'exponential') {
          sleepMs = delayMs * (1 << (attempt - 1));
        } else if (backoff == 'linear') {
          sleepMs = delayMs * attempt;
        }

        await Future.delayed(Duration(milliseconds: sleepMs));
      }
    }

    if (response == null) {
      throw ApiEngineException(
        type: 'network',
        message: 'No response was returned for call definition ${callDef.id}',
      );
    }

    return response.data;
  }

  static Map<String, dynamic> extractOutputs(dynamic responseBody, Map<String, ExtractDefinition>? extractConfig) {
    final Map<String, dynamic> extractedOutputs = {};
    if (extractConfig == null) return extractedOutputs;

    extractConfig.forEach((key, extractDef) {
      final val = _getValueByPath(responseBody, extractDef.path);
      if (val == null) {
        if (extractDef.required) {
          throw ApiEngineException(
            type: 'extraction',
            message: 'Missing required extraction field: "$key" at path "${extractDef.path}"',
          );
        }
        if (extractDef.eq != null || extractDef.inList != null) {
          extractedOutputs[key] = false;
        }
      } else {
        if (extractDef.eq != null) {
          extractedOutputs[key] = val.toString() == extractDef.eq.toString();
        } else if (extractDef.inList != null) {
          extractedOutputs[key] = extractDef.inList!
              .map((e) => e.toString().toLowerCase())
              .contains(val.toString().toLowerCase());
        } else {
          extractedOutputs[key] = val;
        }
      }
    });

    return extractedOutputs;
  }

  Future<Map<String, dynamic>> execute({
    required CallDefinition callDef,
    required ExecutionContext context,
    required ExecutionController controller,
    void Function(double progress)? onProgress,
  }) async {
    final responseBody = await executeRaw(
      callDef: callDef,
      context: context,
      controller: controller,
      onProgress: onProgress,
    );
    return extractOutputs(responseBody, callDef.extract);
  }

  static dynamic _getValueByPath(dynamic root, String path) {
    final cleanPath = path.replaceAll('[', '.').replaceAll(']', '');
    final parts = cleanPath.split('.').where((p) => p.isNotEmpty);
    
    dynamic current = root;
    for (final part in parts) {
      if (current is Map) {
        current = current[part];
      } else if (current is List) {
        final index = int.tryParse(part);
        if (index != null && index >= 0 && index < current.length) {
          current = current[index];
        } else {
          return null;
        }
      } else {
        return null;
      }
    }
    return current;
  }

  ApiEngineException _mapDioException(DioException e) {
    final statusCode = e.response?.statusCode;
    final responseBody = e.response?.data;

    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return ApiEngineException(
        type: 'timeout',
        message: 'Network request timed out: ${e.message}',
        retryable: true,
      );
    }

    if (statusCode == 401 || statusCode == 403) {
      return ApiEngineException(
        type: 'authentication',
        message: 'Authentication failed with status $statusCode: $responseBody',
        code: statusCode.toString(),
      );
    }

    return ApiEngineException(
      type: 'http',
      message: 'HTTP request failed with status $statusCode: $responseBody',
      code: statusCode?.toString(),
    );
  }
}
