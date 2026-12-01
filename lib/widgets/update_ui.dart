import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';
import '../update_service.dart';
import 'ui.dart';

const kAutoUpdateCheckPref = 'update.autoCheck';
const _kSkippedVersionPref = 'update.skippedVersion';

/// Whether the app asks GitHub for a newer release at launch (default on).
Future<bool> autoUpdateCheckEnabled() async =>
    (await SharedPreferences.getInstance()).getBool(kAutoUpdateCheckPref) ?? true;

/// Launch-time check. Silent unless a newer release exists that the user
/// hasn't already dismissed; failures (offline, rate limit) are ignored.
Future<void> checkForUpdatesOnLaunch(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(kAutoUpdateCheckPref) ?? true)) return;
    final current = await windowApi.getAppVersion();
    final update = await UpdateService().check(current);
    if (update == null || prefs.getString(_kSkippedVersionPref) == update.version) return;
    if (context.mounted) await promptUpdate(context, update, current: current);
  } catch (_) {}
}

/// Offers [update]; installs it if the user agrees.
Future<void> promptUpdate(BuildContext context, AppUpdate update,
    {required String current}) async {
  final inPlace = UpdateService.canInstallInPlace;
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AppDialog(
      title: 'Protonify ${update.version} is available',
      width: 460,
      message: inPlace
          ? 'You have $current. Protonify will download the new version from '
              'GitHub, replace this copy and relaunch.'
          : 'You have $current. This copy can’t be updated in place, so the '
              'download page will open instead.',
      actions: [
        AppButton(label: 'Later', onPressed: () => Navigator.pop(ctx, 'later')),
        AppButton(label: 'Release notes', onPressed: () => Navigator.pop(ctx, 'notes')),
        AppButton.primary(
          label: inPlace ? 'Install and relaunch' : 'Open download page',
          onPressed: () => Navigator.pop(ctx, 'install'),
        ),
      ],
    ),
  );
  if (choice == 'later') {
    // Don't nag at every launch; Settings can still install it.
    (await SharedPreferences.getInstance()).setString(_kSkippedVersionPref, update.version);
    return;
  }
  if (choice == 'notes' || (choice == 'install' && !inPlace)) {
    await launchUrl(Uri.parse(update.pageUrl)).catchError((_) => false);
    return;
  }
  if (choice != 'install' || !context.mounted) return;

  final progress = ValueNotifier<double?>(null);
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AppDialog(
        title: 'Updating to ${update.version}',
        width: 320,
        child: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (ctx, p, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(value: p, color: ctx.c.accent, backgroundColor: ctx.c.border),
              const SizedBox(height: 10),
              Text(
                p == null ? 'Installing…' : 'Downloading… ${(p * 100).round()}%',
                style: TextStyle(fontSize: 12, color: ctx.c.subtle),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    // On success the app exits and relaunches from inside this call.
    await UpdateService().downloadAndInstall(update, onProgress: (p) => progress.value = p);
  } catch (e) {
    nav.pop();
    if (context.mounted) showToast(context, friendlyError(e), error: true);
  }
}
