# API Engine

A standalone, declarative, configuration-driven HTTP execution engine for Flutter.

The API Engine validates, parses, and executes single HTTP calls or complex, multi-step polling workflows (flows) defined entirely in a dynamic JSON configuration payload. It handles credential injection, retry policies, state polling, parameter resolution, output extraction, and execution budgets without hardcoding target endpoint details in the core application logic.

---

## Directory Structure

The module is completely self-contained within the [api_engine/](file:///g:/Projects/project/declarative_api_engine/lib/api_engine) directory:

```text
lib/api_engine/
├── api_engine.dart               # Public entry point and execution facade
├── errors/
│   └── api_engine_error.dart     # Custom exception framework (ApiEngineException)
├── execution/
│   ├── call_executor.dart        # Manages HTTP requests (Dio), retries, and output extraction
│   ├── flow_executor.dart        # Executes multi-step workflows, step branching, and sub-polling
│   └── execution_controller.dart # Monitors budgets (request count, duration) and cancellation
├── models/
│   ├── api_definition.dart       # Base class for Call and Flow definitions
│   ├── call_definition.dart      # Schema model for single HTTP requests
│   ├── condition_definition.dart # Evaluates step conditions and stop-conditions
│   ├── execution_result.dart     # Holds results, step identifiers, and standard execution errors
│   ├── flow_definition.dart      # Schema model for multi-step workflows
│   ├── input_definition.dart     # Defines and validates required user-supplied arguments
│   ├── limits_definition.dart    # Allowed execution budget limits
│   ├── poll_definition.dart      # Polling rules and backoff properties for steps
│   ├── retry_definition.dart     # Request retry policies and backoff configuration
│   └── step_definition.dart      # Configures individual steps inside workflows
├── registry/
│   └── definition_registry.dart  # In-memory store for registered Call and Flow schemas
├── resolver/
│   ├── execution_context.dart    # Holds state across scopes (userInput, steps, context, etc.)
│   └── value_resolver.dart       # Resolves placeholder expressions recursively
└── validation/
    └── definition_validator.dart # Validates configuration JSON schema and version compatibility
```

---

## Public API & Main Facade

The [ApiEngine](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/api_engine.dart) class serves as the sole entry point for the engine.

### Constructor
```dart
ApiEngine({Dio? dio})
```
* **`dio`**: Optional pre-configured `Dio` HTTP client instance. If omitted, a default `Dio()` client is instantiated.

### Methods

#### `initialize`
Initializes the engine with definitions from a configuration payload.
```dart
void initialize({
  required Map<String, dynamic> jsonPayload,
  required String appVersion,
})
```
* **`jsonPayload`**: The parsed JSON configuration payload.
* **`appVersion`**: The current client application version (e.g. `"1.0.0"`), used to check compatibility with the configuration's `minAppVersion`.
* *Throws*: `ApiEngineException` if validation fails.

#### `executeCall`
Executes a single HTTP call definition by its identifier.
```dart
Future<ExecutionResult> executeCall(
  String apiId, {
  Map<String, dynamic>? userInput,
  Map<String, dynamic>? context,
  Map<String, dynamic>? env,
  Map<String, dynamic>? device,
  CancelToken? cancelToken,
})
```
* **`apiId`**: The registered unique identifier of the target API call.
* **`userInput` / `context` / `env` / `device`**: Optional state maps providing variables for value resolution.
* **`cancelToken`**: A `Dio` cancellation token to abort execution.
* *Returns*: An [ExecutionResult](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/execution_result.dart) describing the status (`completed`, `failed`, or `cancelled`), any extracted outputs, and error details.

#### `executeFlow`
Executes a multi-step workflow by its identifier.
```dart
Future<ExecutionResult> executeFlow(
  String flowId, {
  Map<String, dynamic>? userInput,
  Map<String, dynamic>? context,
  Map<String, dynamic>? env,
  Map<String, dynamic>? device,
  CancelToken? cancelToken,
  void Function(String stepId, double progress)? onStepProgress,
})
```
* **`flowId`**: The registered unique identifier of the target flow.
* **`onStepProgress`**: Progress callback reporting progress updates (value `0.0` to `1.0`) for active steps.
* *Returns*: An [ExecutionResult](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/execution_result.dart) containing the consolidated outputs of all executed steps.

---

## Configuration Validation & Checking

Before registering calls and flows, the [DefinitionValidator](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/validation/definition_validator.dart) enforces structural and version constraints:
1. **Schema Check**: Asserting `schemaVersion == 1`.
2. **Min App Version**: Asserts that `appVersion` meets the `minAppVersion` requirement using standard semantic version parsing rules (rejecting configurations if the application is outdated).
3. **Integrity Validation**: Verifies that all `apiId` and `flowId` definitions are unique.
4. **Cross-References**: Ensures that each step in a flow references a valid, registered `apiId` in the calls list.
5. **Schema Correctness**: Enforces valid HTTP methods (`GET`, `POST`, `PUT`, `PATCH`, `DELETE`) and body formats.

---

## Dynamic Value Resolution

The [ValueResolver](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/resolver/value_resolver.dart) evaluates dynamic placeholder expressions recursively inside request parameters, URLs, headers, and request bodies.

### Expression Formats
- **Standard**: `${source.path}` evaluates to a dynamic value (resolves paths in nested maps or list indexes, e.g. `${steps.upload_step.outputs.data.url}`).
- **Optional**: `${source.path?}` marks a variable as optional. If it is null or missing, it evaluates to an `OmittedValue`. When constructing parent JSON payloads, properties containing `OmittedValue` are entirely omitted.
- **Type Preservation**: Placeholders that represent the exact string content of a key (e.g. `"${userInput.timeout}"`) resolve to their native type (e.g. `int`, `bool`) rather than a string.
- **Interpolation**: Placeholders embedded inside static text (e.g., `"Bearer ${context.token}"`) are interpolated into a single string.

### Variable Sources (Scopes)
Values are resolved against the following scopes in the [ExecutionContext](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/resolver/execution_context.dart):
* **`userInput`**: Parameter inputs provided by the caller at execution time.
* **`context`**: General session state configuration and authentication tokens.
* **`env`**: Dynamic environment constants or service endpoints.
* **`device`**: Native platform variables or application metrics.
* **`steps`**: Consolidated output variables extracted from previously completed steps in the current flow.
* **`poll`**: The latest JSON response body received in an active polling sub-loop.

### File Helper Methods
If a resolved value resolves to a string representing a valid file path, the resolver supports dynamic metadata extraction:
- `path.sha256`: Returns the calculated SHA-256 hash string of the file.
- `path.fileSize`: Returns the file size in bytes as an integer.
- `path.fileName`: Extracts the base name of the file (e.g. `document.pdf`).
- `path.contentType` / `path.mimeType`: Looks up the corresponding file MIME type.

---

## HTTP Request Execution & Extraction (`CallExecutor`)

The [CallExecutor](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/execution/call_executor.dart) executes call targets using `Dio`.

### 1. Authentication Integration & Key Rotation
The `auth` property in [CallDefinition](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/call_definition.dart) automatically appends security headers and supports key rotation:
- **Authentication Types**:
  - `bearer`: Injects `Authorization: Bearer <token>`.
  - `apiKey`: Injects `X-API-Key: <token>`.
  - `custom`: Injects a custom header using the specified `headerName` (e.g. `Session-Id: <token>`, `cookie: <token>`).
- **Sources**: Resolves values from `appInput` (`userInput`), `appCredential` (`context`), or `serverReference` (`env`).
- **Key Rotation**: If the resolved credential value is a `List` of strings instead of a single `String`, key rotation is automatically enabled.
  - The engine will attempt to call the API with the first key. If it fails, it will sequentially try the next key in the list.
  - **Rotation Conditions**: By default, rotation occurs on **any** failure. If `rotateOn` (a list of status codes) is specified inside the `auth` block, rotation only triggers for those specific status codes.
  - **Key Retaining in Flows**: If a key succeeds in a flow step, subsequent steps in the same flow referencing that same credential will directly use the successful key without repeating failed keys.

### 2. Request Payloads (`bodyType`)
- `none`: Sends an empty body.
- `json`: Evaluates values recursively and posts structured JSON data.
- `form`: Serializes properties as URL-encoded key-value parameters.
- `binary`: Reads the resolved local filepath and uploads the raw file as a byte stream.
- `multipart`: Compiles form parameters under `fields`, and streams files listed under `files` directly from disk using `MultipartFile.fromFile` to prevent high-memory usage.

### 3. HTTP Retry Rules
Under [RetryDefinition](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/retry_definition.dart), requests are retried on timeouts or matching status codes (e.g. `408`, `429`, `502`, `503`, `504`):
- Retries sleep using `linear` (`delayMs * attempt`), `exponential` (`delayMs * 2^(attempt-1)`), or `none` backoff strategies.

### 4. Output Extraction
Standard HTTP responses are filtered into normalized variables based on extraction rules:
- **Navigation**: Dot paths navigate lists and maps (e.g., `data.creations[0].url`).
- **Required**: Throws an `extraction` error if a required field is missing.
- **Matching Rules**:
    - `eq`: Checks for equality, mapping the output to a boolean.
    - `inList` (`in`): Checks if the variable exists in a list, mapping the output to a boolean.

---

## Workflow Orchestration (`FlowExecutor`)

The [FlowExecutor](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/execution/flow_executor.dart) processes step arrays sequentially:

### 1. Step Input Validation
Validates that input parameters meet [InputDefinition](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/input_definition.dart) constraints:
- Matches types: `string`, `number`, `boolean`, `file`.
- Enforces boundary restrictions: `min`/`max` values and `minLength`/`maxLength` bounds.
- Fills missing optional variables with configured `default` parameters.

### 2. Step Conditions
Steps can run conditionally by specifying a `condition` ([ConditionDefinition](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/condition_definition.dart)):
- Supported operators: `eq`, `neq`, `gt`, `gte`, `lt`, `lte`, `in`, `notIn`, `exists`, `notExists`, `contains`, and logical nested operations `and`, `or`, and `not`.
- If a condition evaluates to false, the step is skipped and execution proceeds.

### 3. Step Polling loops
If a step contains a `poll` config ([PollDefinition](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/models/poll_definition.dart)), the executor runs in a sub-loop:
- It makes the target HTTP request, stores the response under the `poll` context scope, and tests the `stopCondition`.
- It repeats the cycle, applying linear/exponential backoff, until the stop condition evaluates to true or `maxAttempts` is reached.

### 4. Step Failure Recovery
If a step fails, the executor behaves according to the step's `onFailure` strategy:
- `abort` (Default): Halts execution immediately and throws the exception.
- `continue`: Injects `{}` as the step outputs and proceeds to the next step.
- `jump`: Moves the execution pointer directly to the step specified in `jumpToStep`.

---

## Execution Budgets & Cancellation

The [ExecutionController](file:///g:/Projects/project/declarative_api_engine/lib/api_engine/execution/execution_controller.dart) manages system resources during runtime:
- **Time budget**: Compares execution duration against `maxDurationMs`. Exceeding the duration raises an `executionTimeout` error.
- **Request budget**: Tracks total HTTP calls (including retries, polls, and authentication checks). Exceeding `maxHttpRequests` raises a `requestLimit` error.
- **Cancellation**: Supports a `CancelToken`. Calling `cancel()` interrupts all active requests, file uploads, retry delays, and halts step execution.

---

## Example Standalone Usage

The following example demonstrates how to initialize the `ApiEngine` and run Call or Flow definitions using raw variables, without external dependencies:

```dart
import 'package:dio/dio.dart';
import 'package:api_engine/api_engine.dart';

void main() async {
  // 1. Instantiate the engine
  final apiEngine = ApiEngine();

  // 2. Define a configuration payload
  final Map<String, dynamic> configPayload = {
    "schemaVersion": 1,
    "configVersion": 1,
    "minAppVersion": "1.0.0",
    "definitions": [
      {
        "type": "call",
        "apiId": "upload_file",
        "method": "POST",
        "url": "${env.baseUrl}/upload",
        "bodyType": "multipart",
        "body": {
          "files": {
            "file": {
              "path": "${userInput.filePath}"
            }
          }
        },
        "extract": {
          "fileId": "data.id"
        }
      },
      {
        "type": "call",
        "apiId": "create_job",
        "method": "POST",
        "url": "${env.baseUrl}/jobs",
        "bodyType": "json",
        "body": {
          "fileId": "${steps.upload_step.outputs.fileId}",
          "prompt": "${userInput.prompt}"
        },
        "extract": {
          "jobId": "id"
        }
      },
      {
        "type": "call",
        "apiId": "get_job_status",
        "method": "GET",
        "url": "${env.baseUrl}/jobs/${userInput.jobId}",
        "extract": {
          "status": "status",
          "resultUrl": "result.url"
        }
      },
      {
        "type": "flow",
        "flowId": "process_pipeline",
        "requiredInputs": {
          "filePath": {
            "type": "file",
            "required": true
          },
          "prompt": {
            "type": "string",
            "required": true
          }
        },
        "steps": [
          {
            "stepId": "upload_step",
            "apiId": "upload_file"
          },
          {
            "stepId": "create_step",
            "apiId": "create_job"
          },
          {
            "stepId": "poll_status_step",
            "apiId": "get_job_status",
            "poll": {
              "intervalMs": 3000,
              "backoff": "linear",
              "maxAttempts": 10,
              "stopCondition": {
                "op": "eq",
                "path": "${poll.response.status}",
                "value": "completed"
              }
            }
          }
        ]
      }
    ]
  };

  // 3. Initialize the engine
  apiEngine.initialize(
    jsonPayload: configPayload,
    appVersion: "1.0.0",
  );

  // 4. Set context, environment, and user inputs
  final inputs = {
    "filePath": "/path/to/local/image.png",
    "prompt": "dynamic prompt text",
  };

  final env = {
    "baseUrl": "https://api.example.com",
  };

  final cancelToken = CancelToken();

  // 5. Execute flow
  final result = await apiEngine.executeFlow(
    "process_pipeline",
    userInput: inputs,
    env: env,
    cancelToken: cancelToken,
    onStepProgress: (stepId, progress) {
      print("Step: $stepId - Progress: ${progress * 100}%");
    },
  );

  // 6. Handle execution outcome
  if (result.status == "completed") {
    print("Success! Outputs: ${result.outputs}");
  } else {
    print("Failed: ${result.error?.message} (Type: ${result.error?.type})");
  }
}
```
