import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Encrypted credential vault backed by Android Keystore / Keychain.
/// API keys and MCP bearer tokens are never written to project folders.
class CredentialVault {
  CredentialVault({FlutterSecureStorage? storage})
    : _storage =
          storage ?? const FlutterSecureStorage(aOptions: AndroidOptions());

  final FlutterSecureStorage _storage;

  static const _providerPrefix = 'cp_provider_key_';
  static const _mcpPrefix = 'cp_mcp_token_';
  static const _bridgePrefix = 'cp_bridge_key_';
  static const _githubKey = 'cp_github_pat';

  Future<void> saveProviderKey(String providerId, String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: '$_providerPrefix$providerId');
      return;
    }
    await _storage.write(key: '$_providerPrefix$providerId', value: trimmed);
  }

  Future<String?> getProviderKey(String providerId) async {
    return _storage.read(key: '$_providerPrefix$providerId');
  }

  Future<bool> hasProviderKey(String providerId) async {
    final v = await _storage.read(key: '$_providerPrefix$providerId');
    return v != null && v.trim().isNotEmpty;
  }

  Future<void> deleteProviderKey(String providerId) async {
    await _storage.delete(key: '$_providerPrefix$providerId');
  }

  Future<void> saveMcpToken(String serverId, String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: '$_mcpPrefix$serverId');
      return;
    }
    await _storage.write(key: '$_mcpPrefix$serverId', value: trimmed);
  }

  Future<String?> getMcpToken(String serverId) async {
    return _storage.read(key: '$_mcpPrefix$serverId');
  }

  Future<bool> hasMcpToken(String serverId) async {
    final v = await _storage.read(key: '$_mcpPrefix$serverId');
    return v != null && v.trim().isNotEmpty;
  }

  Future<void> deleteMcpToken(String serverId) async {
    await _storage.delete(key: '$_mcpPrefix$serverId');
  }

  Future<void> saveBridgeKey(String profileId, String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: '$_bridgePrefix$profileId');
      return;
    }
    await _storage.write(key: '$_bridgePrefix$profileId', value: trimmed);
  }

  Future<String?> getBridgeKey(String profileId) async {
    return _storage.read(key: '$_bridgePrefix$profileId');
  }

  Future<bool> hasBridgeKey(String profileId) async {
    final v = await _storage.read(key: '$_bridgePrefix$profileId');
    return v != null && v.trim().isNotEmpty;
  }

  Future<void> deleteBridgeKey(String profileId) async {
    await _storage.delete(key: '$_bridgePrefix$profileId');
  }

  Future<void> saveGithubToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await _storage.delete(key: _githubKey);
      return;
    }
    await _storage.write(key: _githubKey, value: trimmed);
  }

  Future<String?> getGithubToken() async {
    return _storage.read(key: _githubKey);
  }

  Future<bool> hasGithubToken() async {
    final v = await _storage.read(key: _githubKey);
    return v != null && v.trim().isNotEmpty;
  }

  Future<void> deleteGithubToken() async {
    await _storage.delete(key: _githubKey);
  }
}
