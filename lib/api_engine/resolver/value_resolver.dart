import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as path_helper;
import '../errors/api_engine_error.dart';
import 'execution_context.dart';

class OmittedValue {
  const OmittedValue();
}

class ValueResolver {
  static final RegExp _exactPlaceholderRegExp = RegExp(r'^\$\{([^}]+)\}$');
  static final RegExp _embeddedPlaceholderRegExp = RegExp(r'\$\{([^}]+)\}');

  /// Resolves placeholders in a dynamic structure recursively.
  static dynamic resolve(dynamic value, ExecutionContext context) {
    if (value is Map) {
      final Map<String, dynamic> resolvedMap = {};
      value.forEach((key, val) {
        final resolvedVal = resolve(val, context);
        if (resolvedVal is! OmittedValue) {
          resolvedMap[key.toString()] = resolvedVal;
        }
      });
      return resolvedMap;
    } else if (value is List) {
      final List<dynamic> resolvedList = [];
      for (final item in value) {
        final resolvedVal = resolve(item, context);
        if (resolvedVal is! OmittedValue) {
          resolvedList.add(resolvedVal);
        }
      }
      return resolvedList;
    } else if (value is String) {
      // 1. Exact Match (Type-Preserving)
      final exactMatch = _exactPlaceholderRegExp.firstMatch(value);
      if (exactMatch != null) {
        final fullPath = exactMatch.group(1)!;
        return _resolvePlaceholder(fullPath, context);
      }

      // 2. Embedded Placeholders (String Interpolation)
      if (_embeddedPlaceholderRegExp.hasMatch(value)) {
        return value.replaceAllMapped(_embeddedPlaceholderRegExp, (match) {
          final fullPath = match.group(1)!;
          final resolved = _resolvePlaceholder(fullPath, context, isEmbedded: true);
          if (resolved is OmittedValue) {
            return '';
          }
          return resolved?.toString() ?? '';
        });
      }
    }
    return value;
  }

  static dynamic _resolvePlaceholder(String fullPath, ExecutionContext context, {bool isEmbedded = false}) {
    bool isOptional = false;
    String path = fullPath;
    if (fullPath.endsWith('?')) {
      isOptional = true;
      path = fullPath.substring(0, fullPath.length - 1);
    }

    final resolvedValue = _resolveSourcePath(context, path);

    if (resolvedValue == null) {
      if (isOptional) {
        return const OmittedValue();
      } else {
        throw ApiEngineException(
          type: 'resolution',
          message: 'Failed to resolve required placeholder: "\${$path}"',
        );
      }
    }
    return resolvedValue;
  }

  static dynamic _resolveSourcePath(ExecutionContext context, String path) {
    final dotIdx = path.indexOf('.');
    if (dotIdx == -1) return null;
    final source = path.substring(0, dotIdx);
    final remainingPath = path.substring(dotIdx + 1);

    dynamic root;
    switch (source) {
      case 'userInput':
        root = context.userInput;
        break;
      case 'context':
        root = context.context;
        break;
      case 'env':
        root = context.env;
        break;
      case 'device':
        root = context.device;
        break;
      case 'steps':
        root = context.steps;
        break;
      case 'poll':
        root = context.poll;
        break;
      default:
        return null;
    }
    return _getValueByPath(root, remainingPath);
  }

  static dynamic _getValueByPath(dynamic root, String path) {
    final parts = path.split('.');
    dynamic current = root;
    for (final part in parts) {
      if (current is Map) {
        current = current[part];
      } else if (current is String) {
        if (part == 'sha256') {
          final file = File(current);
          if (file.existsSync()) {
            final bytes = file.readAsBytesSync();
            current = sha256.convert(bytes).toString();
          } else {
            return null;
          }
        } else if (part == 'fileSize') {
          final file = File(current);
          if (file.existsSync()) {
            current = file.lengthSync();
          } else {
            return null;
          }
        } else if (part == 'fileName') {
          current = path_helper.basename(current);
        } else if (part == 'contentType' || part == 'mimeType') {
          current = lookupMimeType(current) ?? 'application/octet-stream';
        } else {
          return null;
        }
      } else {
        return null;
      }
    }
    return current;
  }
}
