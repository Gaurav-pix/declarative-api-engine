import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:declarative_api_engine/api_engine/api_engine.dart';
import 'package:declarative_api_engine/api_engine/errors/api_engine_error.dart';
import 'package:declarative_api_engine/api_engine/resolver/execution_context.dart';
import 'package:declarative_api_engine/api_engine/resolver/value_resolver.dart';
import 'package:declarative_api_engine/api_engine/validation/definition_validator.dart';

void main() {
  group('ValueResolver Tests', () {
    test('Type Preservation (Raw Placeholder)', () {
      final context = ExecutionContext(userInput: {'count': 10, 'flag': true, 'price': 45.50});

      final countResolved = ValueResolver.resolve('\${userInput.count}', context);
      expect(countResolved, equals(10));
      expect(countResolved, isA<int>());

      final flagResolved = ValueResolver.resolve('\${userInput.flag}', context);
      expect(flagResolved, equals(true));
      expect(flagResolved, isA<bool>());

      final priceResolved = ValueResolver.resolve('\${userInput.price}', context);
      expect(priceResolved, equals(45.50));
      expect(priceResolved, isA<double>());
    });

    test('Type Coercion (Embedded Placeholder)', () {
      final context = ExecutionContext(userInput: {'id': 123, 'token': 'abc'});

      final stringResolved = ValueResolver.resolve('job-\${userInput.id}', context);
      expect(stringResolved, equals('job-123'));
      expect(stringResolved, isA<String>());

      final authResolved = ValueResolver.resolve('Bearer \${userInput.token}', context);
      expect(authResolved, equals('Bearer abc'));
      expect(authResolved, isA<String>());
    });

    test('Optional Placeholder Omission Behavior (\${\'... ?\'})', () {
      final context = ExecutionContext(
        userInput: {
          // caption is missing
          'title': 'A great video',
        },
      );

      // 1. Raw optional missing placeholder
      final missingRaw = ValueResolver.resolve('\${userInput.caption?}', context);
      expect(missingRaw, isA<OmittedValue>());

      // 2. Map Key Omission
      final Map<String, dynamic> rawMap = {'title': '\${userInput.title}', 'caption': '\${userInput.caption?}'};
      final resolvedMap = ValueResolver.resolve(rawMap, context);
      expect(resolvedMap, equals({'title': 'A great video'}));
      expect(resolvedMap.containsKey('caption'), isFalse);

      // 3. List Element Omission
      final List<dynamic> rawList = ['\${userInput.title}', '\${userInput.caption?}'];
      final resolvedList = ValueResolver.resolve(rawList, context);
      expect(resolvedList, equals(['A great video']));

      // 4. Embedded String interpolation (should replace with empty string)
      final embeddedString = ValueResolver.resolve('Caption: \${userInput.caption?}', context);
      expect(embeddedString, equals('Caption: '));
    });

    test('Required Missing Placeholder Throws Resolution Error', () {
      final context = ExecutionContext(userInput: {});
      expect(
        () => ValueResolver.resolve('\${userInput.id}', context),
        throwsA(isA<ApiEngineException>().having((e) => e.type, 'type', 'resolution')),
      );
    });
  });

  group('DefinitionValidator Tests', () {
    final validConfig = {
      'schemaVersion': 1,
      'configVersion': 12,
      'minAppVersion': '1.0.0',
      'definitions': [
        {
          'type': 'call',
          'apiId': 'upload_video',
          'method': 'POST',
          'url': 'https://api.test.com/upload',
          'bodyType': 'multipart',
        },
        {
          'type': 'flow',
          'flowId': 'process_video',
          'requiredInputs': {
            'video': {'type': 'file', 'required': true},
          },
          'steps': [
            {'stepId': 'upload', 'apiId': 'upload_video'},
          ],
        },
      ],
    };

    test('Valid Config Passes', () {
      expect(() => DefinitionValidator.validatePayload(json: validConfig, currentAppVersion: '1.2.0'), returnsNormally);
    });

    test('App Outdated Fails', () {
      expect(
        () => DefinitionValidator.validatePayload(json: validConfig, currentAppVersion: '0.9.0'),
        throwsA(isA<ApiEngineException>().having((e) => e.type, 'type', 'configuration')),
      );
    });

    test('Duplicate API ID Fails', () {
      final dupConfig = {
        'schemaVersion': 1,
        'configVersion': 1,
        'definitions': [
          {'type': 'call', 'apiId': 'call_1', 'method': 'GET', 'url': 'http://test'},
          {'type': 'call', 'apiId': 'call_1', 'method': 'POST', 'url': 'http://test2'},
        ],
      };
      expect(
        () => DefinitionValidator.validatePayload(json: dupConfig, currentAppVersion: '1.0.0'),
        throwsA(isA<ApiEngineException>().having((e) => e.type, 'type', 'configuration')),
      );
    });

    test('Flow Referencing Missing API ID Fails', () {
      final missingRefConfig = {
        'schemaVersion': 1,
        'configVersion': 1,
        'definitions': [
          {'type': 'call', 'apiId': 'call_1', 'method': 'GET', 'url': 'http://test'},
          {
            'type': 'flow',
            'flowId': 'flow_1',
            'steps': [
              {'stepId': 'step_1', 'apiId': 'missing_call'},
            ],
          },
        ],
      };
      expect(
        () => DefinitionValidator.validatePayload(json: missingRefConfig, currentAppVersion: '1.0.0'),
        throwsA(isA<ApiEngineException>().having((e) => e.type, 'type', 'configuration')),
      );
    });
  });

  group('Main ApiEngine Execution Flow Tests', () {
    late ApiEngine engine;
    int pollCount = 0;

    final fullTestConfig = {
      'schemaVersion': 1,
      'configVersion': 42,
      'minAppVersion': '1.0.0',
      'definitions': [
        {
          'type': 'call',
          'apiId': 'upload_video',
          'method': 'POST',
          'url': 'https://api.vidu.com/upload',
          'bodyType': 'multipart',
          'body': {'caption': '\${userInput.caption?}'},
          'multipartFiles': {
            'video': {'path': '\${userInput.video}'},
          },
          'extract': {'mediaId': 'data.id'},
        },
        {
          'type': 'call',
          'apiId': 'create_ai_job',
          'method': 'POST',
          'url': 'https://api.vidu.com/ent/v2/img2video',
          'bodyType': 'json',
          'body': {
            'images': ['\${steps.upload.outputs.mediaId}'],
            'prompt': '\${userInput.prompt}',
          },
          'extract': {'taskId': 'task_id', 'state': 'state'},
        },
        {
          'type': 'call',
          'apiId': 'get_ai_job_status',
          'method': 'GET',
          'url': 'https://api.vidu.com/ent/v2/tasks/\${steps.create.outputs.taskId}/creations',
          'responseType': 'json',
          'extract': {'outputUrl': 'creations.0.url'},
        },
        {
          'type': 'flow',
          'flowId': 'process_video',
          'requiredInputs': {
            'video': {'type': 'file', 'required': true},
            'prompt': {'type': 'string', 'required': true},
          },
          'steps': [
            {'stepId': 'upload', 'apiId': 'upload_video'},
            {'stepId': 'create', 'apiId': 'create_ai_job'},
            {
              'stepId': 'status',
              'apiId': 'get_ai_job_status',
              'poll': {
                'intervalMs': 10,
                'backoff': 'none',
                'maxAttempts': 5,
                'stopCondition': {'op': 'eq', 'path': '\${poll.response.state}', 'value': 'success'},
              },
            },
          ],
        },
      ],
    };

    setUp(() {
      pollCount = 0;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('/upload')) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {
                    'data': {'id': 'media_123_abc'},
                  },
                  statusCode: 200,
                ),
              );
            } else if (options.path.contains('/img2video')) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  data: {'task_id': 'task_789_xyz', 'state': 'created'},
                  statusCode: 200,
                ),
              );
            } else if (options.path.contains('/tasks/task_789_xyz/creations')) {
              pollCount++;
              if (pollCount == 1) {
                handler.resolve(Response(requestOptions: options, data: {'state': 'processing'}, statusCode: 200));
              } else {
                handler.resolve(
                  Response(
                    requestOptions: options,
                    data: {
                      'state': 'success',
                      'creations': [
                        {'url': 'https://vidu.com/result.mp4'},
                      ],
                    },
                    statusCode: 200,
                  ),
                );
              }
            } else {
              handler.reject(DioException(requestOptions: options, message: 'Unhandled mock path'));
            }
          },
        ),
      );

      engine = ApiEngine(dio: dio);
      engine.initialize(jsonPayload: fullTestConfig, appVersion: '1.0.0');
    });

    test('Sequential Flow Execution and Polling works successfully', () async {
      // Create a mock local file to pass validation of file existence
      final file = await DioMediaTypeHelper.createMockFile();

      final result = await engine.executeFlow(
        'process_video',
        userInput: {'video': file.path, 'prompt': 'A beautiful sunset'},
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['outputUrl'], equals('https://vidu.com/result.mp4'));
      expect(pollCount, equals(2)); // Verified polling run twice

      // Clean up mock file
      if (await file.exists()) {
        await file.delete();
      }
    });
  });

  group('Key Rotation Tests', () {
    late ApiEngine engine;
    final List<String> apiKeysUsedInStep2 = [];

    final keyRotationTestConfig = {
      'schemaVersion': 1,
      'configVersion': 1,
      'minAppVersion': '1.0.0',
      'definitions': [
        {
          'type': 'call',
          'apiId': 'rotate_default',
          'method': 'GET',
          'url': 'https://api.test.com/rotate',
          'auth': {
            'type': 'apiKey',
            'source': 'appInput',
            'key': 'apiKeys',
          },
          'extract': {'success': 'success'},
        },
        {
          'type': 'call',
          'apiId': 'rotate_custom',
          'method': 'GET',
          'url': 'https://api.test.com/rotate-custom',
          'auth': {
            'type': 'apiKey',
            'source': 'appInput',
            'key': 'apiKeys',
            'rotateOn': [401],
          },
          'extract': {'success': 'success'},
        },
        {
          'type': 'call',
          'apiId': 'rotate_custom_header',
          'method': 'GET',
          'url': 'https://api.test.com/rotate-custom-header',
          'auth': {
            'type': 'custom',
            'headerName': 'Session-Id',
            'source': 'appInput',
            'key': 'sessionTokens',
          },
          'extract': {'success': 'success'},
        },
        {
          'type': 'call',
          'apiId': 'step_one',
          'method': 'GET',
          'url': 'https://api.test.com/step1',
          'auth': {
            'type': 'apiKey',
            'source': 'appInput',
            'key': 'apiKeys',
          },
          'extract': {'step1Val': 'val'},
        },
        {
          'type': 'call',
          'apiId': 'step_two',
          'method': 'GET',
          'url': 'https://api.test.com/step2',
          'auth': {
            'type': 'apiKey',
            'source': 'appInput',
            'key': 'apiKeys',
          },
          'extract': {'step2Val': 'val'},
        },
        {
          'type': 'flow',
          'flowId': 'rotation_flow',
          'steps': [
            {'stepId': 's1', 'apiId': 'step_one'},
            {'stepId': 's2', 'apiId': 'step_two'},
          ],
        },
      ],
    };

    setUp(() {
      apiKeysUsedInStep2.clear();
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final apiKey = options.headers['X-API-Key'] as String?;
            final sessionId = options.headers['Session-Id'] as String?;

            void rejectWithStatus(int status, String message) {
              handler.reject(DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: options,
                  data: message,
                  statusCode: status,
                ),
              ));
            }

            if (options.path.contains('/rotate-custom-header')) {
              if (sessionId == 'sess_invalid') {
                rejectWithStatus(401, 'Unauthorized');
              } else if (sessionId == 'sess_valid') {
                handler.resolve(Response(
                  requestOptions: options,
                  data: {'success': true},
                  statusCode: 200,
                ));
              } else {
                rejectWithStatus(403, 'Forbidden');
              }
            } else if (options.path.contains('/rotate-custom')) {
              if (apiKey == 'key_invalid_401') {
                rejectWithStatus(401, 'Unauthorized');
              } else if (apiKey == 'key_invalid_500') {
                rejectWithStatus(500, 'Server Error');
              } else if (apiKey == 'key_valid') {
                handler.resolve(Response(
                  requestOptions: options,
                  data: {'success': true},
                  statusCode: 200,
                ));
              } else {
                rejectWithStatus(403, 'Forbidden');
              }
            } else if (options.path.contains('/rotate')) {
              if (apiKey == 'key_invalid') {
                rejectWithStatus(500, 'Server Error');
              } else if (apiKey == 'key_valid') {
                handler.resolve(Response(
                  requestOptions: options,
                  data: {'success': true},
                  statusCode: 200,
                ));
              } else {
                rejectWithStatus(403, 'Forbidden');
              }
            } else if (options.path.contains('/step1')) {
              if (apiKey == 'key_invalid') {
                rejectWithStatus(401, 'Unauthorized');
              } else if (apiKey == 'key_valid') {
                handler.resolve(Response(
                  requestOptions: options,
                  data: {'val': 'success1'},
                  statusCode: 200,
                ));
              }
            } else if (options.path.contains('/step2')) {
              if (apiKey != null) {
                apiKeysUsedInStep2.add(apiKey);
              }
              if (apiKey == 'key_invalid') {
                rejectWithStatus(401, 'Unauthorized');
              } else if (apiKey == 'key_valid') {
                handler.resolve(Response(
                  requestOptions: options,
                  data: {'val': 'success2'},
                  statusCode: 200,
                ));
              }
            } else {
              handler.reject(DioException(requestOptions: options, message: 'Unhandled mock path'));
            }
          },
        ),
      );

      engine = ApiEngine(dio: dio);
      engine.initialize(jsonPayload: keyRotationTestConfig, appVersion: '1.0.0');
    });

    test('Single Call Rotation - Defaults to rotating on any error (e.g. 500)', () async {
      final result = await engine.executeCall(
        'rotate_default',
        userInput: {
          'apiKeys': ['key_invalid', 'key_valid'],
        },
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['success'], equals(true));
    });

    test('Single Call Rotation - Custom rotateOn rotates on 401', () async {
      final result = await engine.executeCall(
        'rotate_custom',
        userInput: {
          'apiKeys': ['key_invalid_401', 'key_valid'],
        },
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['success'], equals(true));
    });

    test('Single Call Rotation - Custom header rotation works', () async {
      final result = await engine.executeCall(
        'rotate_custom_header',
        userInput: {
          'sessionTokens': ['sess_invalid', 'sess_valid'],
        },
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['success'], equals(true));
    });

    test('Single Call Rotation - Custom rotateOn fails immediately on non-listed code (500)', () async {
      final result = await engine.executeCall(
        'rotate_custom',
        userInput: {
          'apiKeys': ['key_invalid_500', 'key_valid'],
        },
      );

      expect(result.status, equals('failed'));
      expect(result.error?.type, equals('http'));
      expect(result.error?.message, contains('500'));
    });

    test('Flow Rotation & Key Retaining - Step 2 uses Step 1 successful key immediately', () async {
      final result = await engine.executeFlow(
        'rotation_flow',
        userInput: {
          'apiKeys': ['key_invalid', 'key_valid'],
        },
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['step1Val'], equals('success1'));
      expect(result.outputs['step2Val'], equals('success2'));

      // Check that Step 2 ONLY attempted with 'key_valid' and never tried 'key_invalid'
      expect(apiKeysUsedInStep2, equals(['key_valid']));
    });

    test('Exhaustion - Fails with final error if all keys in list fail', () async {
      final result = await engine.executeCall(
        'rotate_default',
        userInput: {
          'apiKeys': ['key_invalid', 'key_invalid_other'],
        },
      );

      expect(result.status, equals('failed'));
      expect(result.error?.type, equals('authentication'));
    });

    test('Backward Compatibility - Works with single string key', () async {
      final result = await engine.executeCall(
        'rotate_default',
        userInput: {
          'apiKeys': 'key_valid',
        },
      );

      expect(result.status, equals('completed'));
      expect(result.outputs['success'], equals(true));
    });
  });
}

class DioMediaTypeHelper {
  static Future<File> createMockFile() async {
    final tempDir = Directory.systemTemp;
    final file = File('${tempDir.path}/mock_video.mp4');
    await file.writeAsString('mock content');
    return file;
  }
}
