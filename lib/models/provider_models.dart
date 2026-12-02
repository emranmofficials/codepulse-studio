enum ApiFormat {
  openAiChat('OpenAI Chat Completions'),
  gemini('Google Gemini API'),
  anthropic('Anthropic Messages');

  const ApiFormat(this.label);
  final String label;

  static ApiFormat fromId(String? value) {
    return ApiFormat.values.firstWhere(
      (f) => f.name == value,
      orElse: () => ApiFormat.openAiChat,
    );
  }
}

enum AuthType {
  bearer('Bearer Token'),
  xApiKey('x-api-key Header'),
  queryKey('Query Parameter (?key=)'),
  none('None (Local / LAN)');

  const AuthType(this.label);
  final String label;

  static AuthType fromId(String? value) {
    return AuthType.values.firstWhere(
      (a) => a.name == value,
      orElse: () => AuthType.bearer,
    );
  }
}

enum ProviderCategory {
  featured('Featured'),
  local('Local / Self-Hosted'),
  cloud('Cloud & Gateways'),
  custom('Custom');

  const ProviderCategory(this.label);
  final String label;
}

class AiProviderConfig {
  const AiProviderConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.apiFormat,
    required this.authType,
    this.category = ProviderCategory.cloud,
    this.defaultModels = const [],
    this.discoveredModels = const [],
    this.selectedModel = '',
    this.supportsStreaming = true,
    this.supportsToolCalling = true,
    this.supportsVision = false,
    this.contextWindow = 32768,
    this.isCustom = false,
    this.hasKey = false,
    this.portalUrl = '',
  });

  final String id;
  final String name;
  final String baseUrl;
  final ApiFormat apiFormat;
  final AuthType authType;
  final ProviderCategory category;
  final List<String> defaultModels;
  final List<String> discoveredModels;
  final String selectedModel;
  final bool supportsStreaming;
  final bool supportsToolCalling;
  final bool supportsVision;
  final int contextWindow;
  final bool isCustom;
  final bool hasKey;
  final String portalUrl;

  List<String> get allModels {
    final seen = <String>{};
    final out = <String>[];
    for (final m in [...discoveredModels, ...defaultModels]) {
      if (m.trim().isNotEmpty && seen.add(m.trim())) {
        out.add(m.trim());
      }
    }
    return out;
  }

  AiProviderConfig copyWith({
    String? name,
    String? baseUrl,
    ApiFormat? apiFormat,
    AuthType? authType,
    ProviderCategory? category,
    List<String>? defaultModels,
    List<String>? discoveredModels,
    String? selectedModel,
    bool? supportsStreaming,
    bool? supportsToolCalling,
    bool? supportsVision,
    int? contextWindow,
    bool? isCustom,
    bool? hasKey,
    String? portalUrl,
  }) {
    return AiProviderConfig(
      id: id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      apiFormat: apiFormat ?? this.apiFormat,
      authType: authType ?? this.authType,
      category: category ?? this.category,
      defaultModels: defaultModels ?? this.defaultModels,
      discoveredModels: discoveredModels ?? this.discoveredModels,
      selectedModel: selectedModel ?? this.selectedModel,
      supportsStreaming: supportsStreaming ?? this.supportsStreaming,
      supportsToolCalling: supportsToolCalling ?? this.supportsToolCalling,
      supportsVision: supportsVision ?? this.supportsVision,
      contextWindow: contextWindow ?? this.contextWindow,
      isCustom: isCustom ?? this.isCustom,
      hasKey: hasKey ?? this.hasKey,
      portalUrl: portalUrl ?? this.portalUrl,
    );
  }
}

enum McpTransport {
  streamableHttp('Streamable HTTP SSE'),
  legacySse('Legacy HTTP + SSE');

  const McpTransport(this.label);
  final String label;

  static McpTransport fromId(String? id) => McpTransport.values.firstWhere(
        (t) => t.name == id,
        orElse: () => McpTransport.streamableHttp,
      );
}

class McpToolDef {
  const McpToolDef({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  final String name;
  final String description;
  final Map<String, Object?> inputSchema;

  Map<String, Object?> toJson() => {
        'name': name,
        'description': description,
        'inputSchema': inputSchema,
      };

  factory McpToolDef.fromJson(Map<String, Object?> json) => McpToolDef(
        name: (json['name'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        inputSchema: json['inputSchema'] is Map
            ? Map<String, Object?>.from(json['inputSchema'] as Map)
            : const {'type': 'object', 'properties': {}},
      );
}

class McpServerConfig {
  const McpServerConfig({
    required this.id,
    required this.name,
    required this.endpointUrl,
    required this.transport,
    this.enabled = true,
    this.tools = const [],
    this.hasToken = false,
  });

  final String id;
  final String name;
  final String endpointUrl;
  final McpTransport transport;
  final bool enabled;
  final List<McpToolDef> tools;
  final bool hasToken;

  McpServerConfig copyWith({
    String? name,
    String? endpointUrl,
    McpTransport? transport,
    bool? enabled,
    List<McpToolDef>? tools,
    bool? hasToken,
  }) {
    return McpServerConfig(
      id: id,
      name: name ?? this.name,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      transport: transport ?? this.transport,
      enabled: enabled ?? this.enabled,
      tools: tools ?? this.tools,
      hasToken: hasToken ?? this.hasToken,
    );
  }
}
