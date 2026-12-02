import 'dart:convert';

/// MCP (Model Context Protocol) 规范模型与 JSON-RPC 2.0 序列化/反序列化
/// 遵循标准 MCP 规范 (Protocol Version: 2024-11-05)

class McpRequest {
  final dynamic id;
  final String jsonrpc;
  final String method;
  final Map<String, dynamic> params;

  const McpRequest({
    required this.id,
    this.jsonrpc = '2.0',
    required this.method,
    this.params = const {},
  });

  factory McpRequest.fromJson(Map<String, dynamic> json) {
    return McpRequest(
      id: json['id'],
      jsonrpc: json['jsonrpc']?.toString() ?? '2.0',
      method: json['method']?.toString() ?? '',
      params: (json['params'] is Map)
          ? Map<String, dynamic>.from(json['params'] as Map)
          : const {},
    );
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'jsonrpc': jsonrpc,
        'method': method,
        if (params.isNotEmpty) 'params': params,
      };
}

class McpError {
  final int code;
  final String message;
  final dynamic data;

  const McpError({
    required this.code,
    required this.message,
    this.data,
  });

  static const int parseError = -32700;
  static const int invalidRequest = -32600;
  static const int methodNotFound = -32601;
  static const int invalidParams = -32602;
  static const int internalError = -32603;

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
        if (data != null) 'data': data,
      };
}

class McpResponse {
  final dynamic id;
  final String jsonrpc;
  final dynamic result;
  final McpError? error;

  const McpResponse({
    required this.id,
    this.jsonrpc = '2.0',
    this.result,
    this.error,
  });

  factory McpResponse.success({required dynamic id, required dynamic result}) {
    return McpResponse(id: id, result: result);
  }

  factory McpResponse.error({
    required dynamic id,
    required int code,
    required String message,
    dynamic data,
  }) {
    return McpResponse(
      id: id,
      error: McpError(code: code, message: message, data: data),
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'jsonrpc': jsonrpc,
      'id': id,
    };
    if (error != null) {
      map['error'] = error!.toJson();
    } else {
      map['result'] = result ?? <String, dynamic>{};
    }
    return map;
  }

  String toJsonString() => jsonEncode(toJson());
}

/// MCP 工具定义模型
class McpTool {
  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;

  const McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
      };
}

/// MCP 资源定义模型
class McpResource {
  final String uri;
  final String name;
  final String description;
  final String mimeType;

  const McpResource({
    required this.uri,
    required this.name,
    required this.description,
    this.mimeType = 'application/json',
  });

  Map<String, dynamic> toJson() => {
        'uri': uri,
        'name': name,
        'description': description,
        'mimeType': mimeType,
      };
}

/// MCP Prompt 提示词模版定义
class McpPrompt {
  final String name;
  final String description;
  final List<Map<String, dynamic>> arguments;

  const McpPrompt({
    required this.name,
    required this.description,
    this.arguments = const [],
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        if (arguments.isNotEmpty) 'arguments': arguments,
      };
}

