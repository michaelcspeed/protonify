import 'dart:convert';
import 'dart:io';

/// A newer release found on GitHub.
class AppUpdate {
  final String version; // e.g. "1.3.0"
  final String pageUrl;
  final Uri downloadUrl;
  const AppUpdate({required this.version, required this.pageUrl, required this.downloadUrl});
}

/// Checks GitHub Releases for a newer build, and downloads and installs it.
///
/// This is the only code in the app that makes network requests of its own.
/// It talks to GitHub over HTTPS and nothing else, sends no data beyond the
/// request itself, and never touches vault data.
class UpdateService {
  static const _repo = 'michaelcspeed/protonify';
  static const _assetName = 'Protonify-macOS.zip';
  static const _bundleId = 'com.protonify.protonify';
  static const releasesPage = 'https://github.com/$_repo/releases/latest';

  /// The running app bundle, or null when not running from a .app.
  static Directory? get _bundle {
    // <bundle>.app/Contents/MacOS/<executable>
    final dir = File(Platform.resolvedExecutable).parent.parent.parent;
    return dir.path.endsWith('.app') ? dir : null;
  }

  /// Whether the running bundle can be replaced in place. False for copies
  /// macOS is running from a read-only "translocated" location, or installs
  /// the user can't write to; those are sent to the release page instead.
  static bool get canInstallInPlace {
    final b = _bundle;
    if (b == null || b.path.contains('/AppTranslocation/')) return false;
    final probe = File('${b.parent.path}/.protonify-write-test-$pid');
    try {
      probe.writeAsStringSync('');
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Returns the latest release if it is newer than [currentVersion].
  Future<AppUpdate?> check(String currentVersion) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client
          .getUrl(Uri.https('api.github.com', '/repos/$_repo/releases/latest'));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'Protonify');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw Exception('GitHub returned ${res.statusCode}');
      }
      final data = jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
      final version = (data['tag_name'] as String? ?? '').replaceFirst(RegExp(r'^v'), '');
      if (!isNewer(version, currentVersion)) return null;
      for (final a in (data['assets'] as List<dynamic>? ?? [])) {
        final asset = a as Map<String, dynamic>;
        if (asset['name'] != _assetName) continue;
        final url = Uri.tryParse(asset['browser_download_url'] as String? ?? '');
        if (url == null || url.scheme != 'https' || url.host != 'github.com') continue;
        return AppUpdate(
          version: version,
          pageUrl: data['html_url'] as String? ?? releasesPage,
          downloadUrl: url,
        );
      }
      return null; // A release without a macOS build: nothing to install.
    } finally {
      client.close(force: true);
    }
  }

  /// True if dotted version [a] is greater than [b] ("1.10.0" > "1.9.2").
  static bool isNewer(String a, String b) {
    List<int>? parse(String v) {
      final parts = v.split('+').first.split('-').first.split('.');
      final out = <int>[];
      for (final p in parts) {
        final n = int.tryParse(p);
        if (n == null) return null;
        out.add(n);
      }
      return out.isEmpty ? null : out;
    }

    final x = parse(a), y = parse(b);
    if (x == null || y == null) return false;
    for (var i = 0; i < x.length || i < y.length; i++) {
      final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }

  /// Downloads [update], checks it, then replaces the running app and
  /// relaunches. Only returns if something fails (it throws); on success the
  /// app exits.
  Future<void> downloadAndInstall(AppUpdate update,
      {void Function(double? progress)? onProgress}) async {
    final bundle = _bundle;
    if (bundle == null || !canInstallInPlace) {
      throw Exception('This copy of Protonify can’t be updated in place.');
    }
    final tmp = await Directory.systemTemp.createTemp('protonify-update-');
    try {
      final zip = File('${tmp.path}/$_assetName');
      await _download(update.downloadUrl, zip, onProgress);
      onProgress?.call(null);

      final unpacked = Directory('${tmp.path}/unpacked')..createSync();
      await _run('/usr/bin/ditto', ['-x', '-k', zip.path, unpacked.path]);
      final apps = unpacked
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.endsWith('.app'))
          .toList();
      if (apps.length != 1) throw Exception('The download didn’t contain the app.');
      final newApp = apps.single;

      // Sanity checks: it is this app, the advertised version, and intact.
      // (The build isn't Developer ID signed, so this guards against a
      // corrupt or wrong download, not against a compromised release.)
      final plist = '${newApp.path}/Contents/Info';
      final id = await _run('/usr/bin/defaults', ['read', plist, 'CFBundleIdentifier']);
      final ver = await _run('/usr/bin/defaults', ['read', plist, 'CFBundleShortVersionString']);
      if (id.trim() != _bundleId || ver.trim() != update.version) {
        throw Exception('The download isn’t Protonify ${update.version}.');
      }
      await _run('/usr/bin/codesign', ['--verify', '--deep', '--strict', newApp.path]);

      // Swap the bundle once this process has exited, then relaunch. The old
      // copy is kept until the new one is in place and restored on failure.
      const script = r'''
pid="$1"; new="$2"; dest="$3"; tmp="$4"
while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
old="$dest.previous"
rm -rf "$old"
if mv "$dest" "$old"; then
  if /usr/bin/ditto "$new" "$dest"; then rm -rf "$old"; else rm -rf "$dest"; mv "$old" "$dest"; fi
fi
/usr/bin/open "$dest"
rm -rf "$tmp"
''';
      await Process.start(
        '/bin/sh',
        ['-c', script, 'sh', '$pid', newApp.path, bundle.path, tmp.path],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    } catch (_) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  Future<void> _download(Uri url, File dest, void Function(double?)? onProgress) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      // GitHub redirects release downloads to its asset storage; follow
      // redirects by hand so every hop is checked.
      var current = url;
      HttpClientResponse? res;
      for (var hop = 0; hop < 5; hop++) {
        if (current.scheme != 'https' || !_isGitHubHost(current.host)) {
          throw Exception('Unexpected download location.');
        }
        final req = await client.getUrl(current);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, 'Protonify');
        final r = await req.close().timeout(const Duration(seconds: 30));
        if (r.isRedirect) {
          final loc = r.headers.value(HttpHeaders.locationHeader);
          await r.drain<void>();
          if (loc == null) throw Exception('Bad redirect from GitHub.');
          current = current.resolve(loc);
          continue;
        }
        res = r;
        break;
      }
      if (res == null) throw Exception('Too many redirects.');
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw Exception('Download failed (${res.statusCode}).');
      }
      final total = res.contentLength;
      var received = 0;
      final sink = dest.openWrite();
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }
  }

  static bool _isGitHubHost(String host) =>
      host == 'github.com' || host.endsWith('.githubusercontent.com');

  Future<String> _run(String exe, List<String> args) async {
    final r = await Process.run(exe, args);
    if (r.exitCode != 0) {
      throw Exception('Update check failed: ${(r.stderr as String).trim()}');
    }
    return r.stdout as String;
  }
}
