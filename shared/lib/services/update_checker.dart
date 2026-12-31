import 'dart:convert';
import 'dart:io';

import '../models/mcast_state.dart';

enum McastUpdateStatus { hasUpdate, upToDate, error }

class McastUpdateResult {
  const McastUpdateResult({
    required this.status,
    this.latestTag = '',
    this.releaseUrl = McastMeta.releasesUrl,
    this.releaseNotes = '',
    this.windowsAssetUrl = '',
    this.windowsAssetName = '',
    this.windowsAssetSize = 0,
    this.androidAssetUrl = '',
    this.androidAssetName = '',
    this.androidAssetSize = 0,
  });

  final McastUpdateStatus status;
  final String latestTag;
  final String releaseUrl;
  final String releaseNotes;
  final String windowsAssetUrl;
  final String windowsAssetName;
  final int windowsAssetSize;
  final String androidAssetUrl;
  final String androidAssetName;
  final int androidAssetSize;

  String assetUrlFor({required bool isWindows}) =>
      isWindows ? windowsAssetUrl : androidAssetUrl;

  String assetNameFor({required bool isWindows}) =>
      isWindows ? windowsAssetName : androidAssetName;

  int assetSizeFor({required bool isWindows}) =>
      isWindows ? windowsAssetSize : androidAssetSize;
}

class McastDownloadCanceledException implements Exception {
  const McastDownloadCanceledException();

  @override
  String toString() => 'Download canceled';
}

class McastDownloadProgress {
  const McastDownloadProgress({required this.received, required this.total});

  final int received;
  final int total;

  double? get fraction => total > 0 ? (received / total).clamp(0.0, 1.0) : null;
}

class McastDownloadToken {
  bool _canceled = false;
  HttpClient? _client;

  bool get isCanceled => _canceled;

  void _attach(HttpClient client) {
    _client = client;
    if (_canceled) {
      client.close(force: true);
    }
  }

  void _detach(HttpClient client) {
    if (identical(_client, client)) {
      _client = null;
    }
  }

  void cancel() {
    _canceled = true;
    try {
      _client?.close(force: true);
    } catch (_) {}
  }
}

void _configureProxy(HttpClient client, String? systemProxy) {
  final raw = systemProxy?.trim() ?? '';
  if (raw.isEmpty) {
    client.findProxy = HttpClient.findProxyFromEnvironment;
    return;
  }

  String? candidate;
  if (raw.contains('=')) {
    String? httpsProxy;
    String? httpProxy;
    for (final part in raw.split(';')) {
      final seg = part.trim();
      final eq = seg.indexOf('=');
      if (eq <= 0) continue;
      final k = seg.substring(0, eq).trim().toLowerCase();
      final v = seg.substring(eq + 1).trim();
      if (v.isEmpty) continue;
      if (k == 'https') {
        httpsProxy = v;
      } else if (k == 'http') {
        httpProxy = v;
      }
      // Ignore socks= entries since dart:io HttpClient only speaks HTTP proxies.
    }
    candidate = httpsProxy ?? httpProxy;
  } else {
    candidate = raw;
  }

  if (candidate != null) {
    var hp = candidate.trim();
    if (hp.toLowerCase().startsWith('https://')) {
      hp = hp.substring(8);
    } else if (hp.toLowerCase().startsWith('http://')) {
      hp = hp.substring(7);
    }
    while (hp.endsWith('/')) {
      hp = hp.substring(0, hp.length - 1);
    }
    if (hp.isNotEmpty && !hp.contains(RegExp(r'[\s;]'))) {
      client.findProxy = (_) => 'PROXY $hp; DIRECT';
      return;
    }
  }
  client.findProxy = HttpClient.findProxyFromEnvironment;
}

({String name, String url}) _fallbackAsset(String tag, {required bool isWindows}) {
  final cleanVer =
      (tag.startsWith('v') || tag.startsWith('V')) ? tag.substring(1) : tag;
  final name = isWindows
      ? 'MCAST-$cleanVer-windows-x64-setup.exe'
      : 'MCAST-$cleanVer-android-arm64.apk';
  final encodedTag = Uri.encodeComponent(tag);
  final url = 'https://github.com/wlfxgh/MCAST/releases/download/$encodedTag/$name';
  return (name: name, url: url);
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
    String? systemProxy,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    _configureProxy(client, systemProxy);
    try {
      final apiRes = await _fetchFromApi(client);
      final info = apiRes ?? await _fetchFromRedirect(client);
      if (info == null || info.latestTag.isEmpty) {
        return const McastUpdateResult(status: McastUpdateStatus.error);
      }
      final newer = compareVersions(info.latestTag, currentVersion) > 0;
      return McastUpdateResult(
        status: newer ? McastUpdateStatus.hasUpdate : McastUpdateStatus.upToDate,
        latestTag: info.latestTag,
        releaseUrl: info.releaseUrl,
        releaseNotes: info.releaseNotes,
        windowsAssetUrl: info.windowsAssetUrl,
        windowsAssetName: info.windowsAssetName,
        windowsAssetSize: info.windowsAssetSize,
        androidAssetUrl: info.androidAssetUrl,
        androidAssetName: info.androidAssetName,
        androidAssetSize: info.androidAssetSize,
      );
    } catch (_) {
      return const McastUpdateResult(status: McastUpdateStatus.error);
    } finally {
      client.close(force: true);
    }
  }

  static Future<McastUpdateResult?> _fetchFromApi(HttpClient client) async {
    try {
      final req =
          await client.getUrl(Uri.parse(_apiUrl)).timeout(const Duration(seconds: 8));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'MCAST/${McastMeta.version}');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body =
          await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      if (resp.statusCode != HttpStatus.ok) return null;
      final map = jsonDecode(body) as Map<String, dynamic>;
      final tag = (map['tag_name'] as String?)?.trim() ?? '';
      final url = (map['html_url'] as String?)?.trim() ?? McastMeta.releasesUrl;
      final notes = (map['body'] as String?)?.trim() ?? '';
      if (tag.isEmpty) return null;

      String winName = '';
      String winUrl = '';
      int winSize = 0;
      int winScore = 0;

      String apkName = '';
      String apkUrl = '';
      int apkSize = 0;
      int apkScore = 0;

      final assets = map['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is! Map) continue;
          final name = (item['name'] as String?)?.trim() ?? '';
          final dl = (item['browser_download_url'] as String?)?.trim() ?? '';
          final size = (item['size'] as num?)?.toInt() ?? 0;
          if (name.isEmpty || !dl.startsWith('https://')) continue;
          final lower = name.toLowerCase();

          final ws = lower.endsWith('-windows-x64-setup.exe')
              ? 3
              : (lower.endsWith('.exe')
                  ? 2
                  : (lower.endsWith('-windows-x64.zip') ? 1 : 0));
          if (ws > winScore) {
            winScore = ws;
            winName = name;
            winUrl = dl;
            winSize = size;
          }

          final asScore = lower.endsWith('-android-arm64.apk')
              ? 2
              : (lower.endsWith('.apk') ? 1 : 0);
          if (asScore > apkScore) {
            apkScore = asScore;
            apkName = name;
            apkUrl = dl;
            apkSize = size;
          }
        }
      }

      if (winUrl.isEmpty) {
        final fb = _fallbackAsset(tag, isWindows: true);
        winName = fb.name;
        winUrl = fb.url;
      }
      if (apkUrl.isEmpty) {
        final fb = _fallbackAsset(tag, isWindows: false);
        apkName = fb.name;
        apkUrl = fb.url;
      }

      return McastUpdateResult(
        status: McastUpdateStatus.hasUpdate,
        latestTag: tag,
        releaseUrl: url.startsWith('https://') ? url : McastMeta.releasesUrl,
        releaseNotes: notes,
        windowsAssetUrl: winUrl,
        windowsAssetName: winName,
        windowsAssetSize: winSize,
        androidAssetUrl: apkUrl,
        androidAssetName: apkName,
        androidAssetSize: apkSize,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<McastUpdateResult?> _fetchFromRedirect(HttpClient client) async {
    try {
      final req = await client
          .getUrl(Uri.parse(_webLatestUrl))
          .timeout(const Duration(seconds: 8));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'MCAST/${McastMeta.version}');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      await resp.drain<void>();
      final loc = resp.headers.value(HttpHeaders.locationHeader);
      if (loc == null || loc.isEmpty) return null;
      final m = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (m == null) return null;
      final tag = Uri.decodeComponent(m.group(1)!).trim();
      if (tag.isEmpty) return null;
      final url = loc.startsWith('https://') ? loc : McastMeta.releasesUrl;
      final winFb = _fallbackAsset(tag, isWindows: true);
      final apkFb = _fallbackAsset(tag, isWindows: false);
      return McastUpdateResult(
        status: McastUpdateStatus.hasUpdate,
        latestTag: tag,
        releaseUrl: url,
        windowsAssetUrl: winFb.url,
        windowsAssetName: winFb.name,
        androidAssetUrl: apkFb.url,
        androidAssetName: apkFb.name,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Zero-dependency HTTPS streaming release asset downloader with redirect, cancel, and `.part` safety.
class McastUpdateDownloader {
  McastUpdateDownloader._();

  static String _sanitizeFileName(String raw) {
    var name = raw.trim();
    final slash = name.lastIndexOf('/');
    if (slash >= 0) name = name.substring(slash + 1);
    final bslash = name.lastIndexOf('\\');
    if (bslash >= 0) name = name.substring(bslash + 1);
    name = name.replaceAll('..', '_');
    name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    name = name.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    if (name.isEmpty) {
      throw const FormatException('Invalid download filename');
    }
    return name;
  }

  static Future<String> downloadToFile({
    required String url,
    required String destDir,
    required String fileName,
    int expectedSize = 0,
    String? systemProxy,
    McastDownloadToken? token,
    void Function(McastDownloadProgress progress)? onProgress,
  }) async {
    if (!url.startsWith('https://')) {
      throw const FormatException('Only HTTPS downloads are allowed');
    }
    final safeName = _sanitizeFileName(fileName);
    final dir = Directory(destDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final sep = Platform.pathSeparator;
    final destPath = '${dir.path}${dir.path.endsWith(sep) ? '' : sep}$safeName';
    final partFile = File('$destPath.part');
    final destFile = File(destPath);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _configureProxy(client, systemProxy);
    token?._attach(client);

    IOSink? sink;
    var succeeded = false;
    try {
      var current = Uri.parse(url);
      HttpClientResponse? resp;
      for (var redirects = 0; redirects <= 8; redirects++) {
        if (token?.isCanceled ?? false) {
          throw const McastDownloadCanceledException();
        }
        if (current.scheme != 'https') {
          throw const FormatException('Redirected to non-HTTPS URL');
        }
        final req = await client.getUrl(current).timeout(const Duration(seconds: 15));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'MCAST/${McastMeta.version}');
        final r = await req.close().timeout(const Duration(seconds: 20));
        final code = r.statusCode;
        if (code == HttpStatus.movedPermanently ||
            code == HttpStatus.found ||
            code == HttpStatus.seeOther ||
            code == HttpStatus.temporaryRedirect ||
            code == HttpStatus.permanentRedirect) {
          final loc = r.headers.value(HttpHeaders.locationHeader);
          await r.drain<void>();
          if (loc == null || loc.isEmpty) {
            throw HttpException('Redirect without Location header ($code)', uri: current);
          }
          current = current.resolve(loc);
          continue;
        }
        resp = r;
        break;
      }
      if (resp == null) {
        throw const HttpException('Too many redirects');
      }
      if (resp.statusCode != HttpStatus.ok) {
        await resp.drain<void>();
        throw HttpException('HTTP ${resp.statusCode}', uri: current);
      }

      final contentLen = resp.contentLength;
      final total = contentLen > 0 ? contentLen : expectedSize;
      sink = partFile.openWrite(mode: FileMode.writeOnly);

      var received = 0;
      var lastEmitBytes = 0;
      var lastEmitMs = DateTime.now().millisecondsSinceEpoch;
      onProgress?.call(McastDownloadProgress(received: 0, total: total));

      await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
        if (token?.isCanceled ?? false) {
          throw const McastDownloadCanceledException();
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastEmitMs >= 80 || received - lastEmitBytes >= 65536) {
          lastEmitMs = now;
          lastEmitBytes = received;
          onProgress?.call(McastDownloadProgress(received: received, total: total));
        }
      }

      if (token?.isCanceled ?? false) {
        throw const McastDownloadCanceledException();
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received <= 0) {
        throw const HttpException('Empty response body');
      }
      if (contentLen > 0 && received != contentLen) {
        throw HttpException('Incomplete download ($received / $contentLen)');
      }

      onProgress?.call(McastDownloadProgress(received: received, total: total > 0 ? total : received));

      if (await destFile.exists()) {
        await destFile.delete();
      }
      await partFile.rename(destPath);
      succeeded = true;
      return destPath;
    } on McastDownloadCanceledException {
      rethrow;
    } catch (e) {
      if (token?.isCanceled ?? false) {
        throw const McastDownloadCanceledException();
      }
      rethrow;
    } finally {
      token?._detach(client);
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (!succeeded) {
        try {
          if (await partFile.exists()) {
            await partFile.delete();
          }
        } catch (_) {}
      }
      client.close(force: true);
    }
  }
}
