import 'dart:convert';
import 'dart:io';

import '../models/mcast_state.dart';

enum McastUpdateStatus { hasUpdate, upToDate, error }

class McastUpdateResult {
  const McastUpdateResult({
    required this.status,
    this.latestTag = '',
    this.releaseUrl = McastMeta.releasesUrl,
  });

  final McastUpdateStatus status;
  final String latestTag;
  final String releaseUrl;
}

/// Checks GitHub Releases for a newer version using zero third-party packages.
class McastUpdateChecker {
  McastUpdateChecker._();

  static const String _apiUrl =
      'https://api.github.com/repos/wlfxgh/MCAST/releases/latest';
  static const String _webLatestUrl =
      'https://github.com/wlfxgh/MCAST/releases/latest';

  static List<int> _parseParts(String version) {
    var s = version.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final cut = s.indexOf(RegExp(r'[-+]'));
    if (cut >= 0) {
      s = s.substring(0, cut);
    }
    final parts = <int>[];
    for (final seg in s.split('.')) {
      final n = int.tryParse(seg.trim());
      if (n == null) break;
      parts.add(n);
    }
    return parts;
  }

  /// Returns `> 0` if `latest` is newer than `current`, `0` if equal, `< 0` if older.
  static int compareVersions(String latest, String current) {
    final a = _parseParts(latest);
    final b = _parseParts(current);
    final maxLen = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < maxLen; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }
    return 0;
  }

  static Future<McastUpdateResult> checkLatest({
    String currentVersion = McastMeta.version,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..findProxy = HttpClient.findProxyFromEnvironment;
    try {
      final apiRes = await _fetchFromApi(client);
      final info = apiRes ?? await _fetchFromRedirect(client);
      if (info == null || info.tag.isEmpty) {
        return const McastUpdateResult(status: McastUpdateStatus.error);
      }
      final newer = compareVersions(info.tag, currentVersion) > 0;
      return McastUpdateResult(
        status: newer ? McastUpdateStatus.hasUpdate : McastUpdateStatus.upToDate,
        latestTag: info.tag,
        releaseUrl: info.url,
      );
    } catch (_) {
      return const McastUpdateResult(status: McastUpdateStatus.error);
    } finally {
      client.close(force: true);
    }
  }

  static Future<({String tag, String url})?> _fetchFromApi(HttpClient client) async {
    try {
      final req = await client.getUrl(Uri.parse(_apiUrl)).timeout(const Duration(seconds: 8));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'MCAST/${McastMeta.version}');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      if (resp.statusCode != HttpStatus.ok) return null;
      final map = jsonDecode(body) as Map<String, dynamic>;
      final tag = (map['tag_name'] as String?)?.trim() ?? '';
      final url = (map['html_url'] as String?)?.trim() ?? McastMeta.releasesUrl;
      if (tag.isEmpty) return null;
      return (tag: tag, url: url.startsWith('https://') ? url : McastMeta.releasesUrl);
    } catch (_) {
      return null;
    }
  }

  static Future<({String tag, String url})?> _fetchFromRedirect(HttpClient client) async {
    try {
      final req = await client.getUrl(Uri.parse(_webLatestUrl)).timeout(const Duration(seconds: 8));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'MCAST/${McastMeta.version}');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      await resp.drain<void>();
      final loc = resp.headers.value(HttpHeaders.locationHeader);
      if (loc == null || loc.isEmpty) return null;
      final m = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (m == null) return null;
      final tag = Uri.decodeComponent(m.group(1)!).trim();
      final url = loc.startsWith('https://') ? loc : McastMeta.releasesUrl;
      return tag.isEmpty ? null : (tag: tag, url: url);
    } catch (_) {
      return null;
    }
  }
}
