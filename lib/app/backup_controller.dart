import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/display/native_fonts.dart';
import 'package:church_service_timer/display/pixels.dart';
import 'package:church_service_timer/domain/domain.dart';

/// Restoring a backup, and the sealed passwords a backup may carry.
class BackupController {
  final AppController app;
  BackupController(this.app);

  Future<bool> restore(AppState restored) async {
    try {
      await NativeDisplayFonts.prepareState(restored);
    } catch (e) {
      app.error = 'Backup not restored: $e';
      app.notifyChanged();
      return false;
    }
    // The pictures the backup carried are kept first, so the slides that
    // show them do as soon as the library is back.
    if (restored.restoredPictures.isNotEmpty &&
        !app.state.session.active &&
        app.state.session.phase != 'ready') {
      await app.lyrics.pictures.adopt(restored.restoredPictures);
      // A turned or cropped picture travels as it was added: the copy of
      // the part that shows is made here, once, before the screens need
      // it.
      await app.lyrics.pictures.makeShownAll(
        restored.lyrics.croppedPictures,
      );
    }
    final saved = await app.commit((draft, at) {
      require(
        !draft.session.active && draft.session.phase != 'ready',
        'End or cancel the loaded service before restoring a backup.',
      );
      for (final t in restored.templates) {
        validateTimelinePixels(t, signFit: false);
      }
      for (final cue in restored.stageCues) {
        validateLayout(cue, signFit: false);
      }
      if (restored.defaults.end != null)
        validateLayout(restored.defaults.end!, signFit: false);
      for (final cue in restored.defaults.cues) {
        validateLayout(cue, signFit: false);
      }
      for (final warning in restored.defaults.warnings) {
        validateLayout(warning.cue, signFit: false);
      }
      if (restored.defaults.zero != null)
        validateLayout(restored.defaults.zero!, signFit: false);
      draft.templates = restored.templates;
      draft.defaults = restored.defaults;
      draft.reports = restored.reports;
      draft.stageCues = restored.stageCues;
      draft.quickMessages = restored.quickMessages;
      draft.clockFormat = restored.clockFormat;
      draft.clockBlink = restored.clockBlink;
      draft.pixelShape = restored.pixelShape;
      draft.groupTemplates = restored.groupTemplates;
      draft.churchName = restored.churchName;
      draft.churchBanner = restored.churchBanner;
      draft.churchLogo = restored.churchLogo;
      // The CCLI licence number and the copyright switch come back with a
      // backup that has them; one from before them leaves this device's as
      // they are.
      if (restored.ccliLicence.isNotEmpty || restored.showCopyright) {
        draft.ccliLicence = restored.ccliLicence;
        draft.showCopyright = restored.showCopyright;
      }
      draft.themeId = restored.themeId;
      draft.savedLooks = restored.savedLooks;
      // Stored songs come back with the backup; a backup from before
      // lyrics leaves the songs on this device as they are.
      if (!restored.lyrics.isEmpty) draft.lyrics = restored.lyrics;
      // Groups and scenes come back with a backup that has them; which
      // screen of this device is in which group stays as it is, and a
      // screen whose group is gone is in the default group.
      if (restored.screens case final screens?) {
        draft.screens = withStartingGroups(
          ScreenSetup(
            groups: screens.groups,
            defaultGroup: screens.defaultGroup,
            scenes: screens.scenes,
            members: draft.screens?.members ?? const {},
          ),
        );
      }
      draft.keepScreenAwake = restored.keepScreenAwake;
      draft.notificationClearSeconds = restored.notificationClearSeconds;
      draft.printPreferences = restored.printPreferences;
      draft.editDrafts.clear();
      draft.session = Session(
        id: 'restored-${at.wall}',
        anchor: at,
        revision: draft.session.revision + 1,
      );
    });
    if (saved) {
      app.simulator.clear();
      app.notifyChanged();
    }
    return saved;
  }

  /// Saved passwords on this phone that a backup may carry, sealed:
  /// the LED sign's device password and its Wi-Fi reconnect details.
  /// Paired-device approvals are never exported.
  Future<Map<String, dynamic>> secrets() async {
    final id = app.hardware.rememberedId;
    if (id.isEmpty) return {};
    final device = await app.port.savedDisplayPassword(id);
    final wifi = await app.port.signWifiProfile(id);
    final wifiPassword = await app.port.savedDisplayPassword('wifi:$id');
    return {
      'display': {
        'id': id,
        'name': app.hardware.rememberedName,
        'devicePassword': ?device,
        if ((wifi['ssid'] as String? ?? '').isNotEmpty)
          'wifi': {
            'ssid': wifi['ssid'],
            'security': wifi['security'] ?? 'wpa2',
            'bssid': wifi['bssid'] ?? '',
            'password': ?wifiPassword,
          },
      },
    };
  }

  bool hasSecrets(Map<String, dynamic> secrets) {
    final d = secrets['display'];
    return d is Map && (d['devicePassword'] != null || d['wifi'] != null);
  }

  /// Writes restored passwords back to this phone's encrypted storage.
  /// Returns how many were restored.
  Future<int> restoreSecrets(Map<String, dynamic> secrets) async {
    final d = secrets['display'];
    if (d is! Map || d['id'] is! String || (d['id'] as String).isEmpty)
      return 0;
    final id = d['id'] as String;
    var count = 0;
    if (d['devicePassword'] is String) {
      await app.port.saveDisplayPassword(id, d['devicePassword'] as String);
      count++;
    }
    final wifi = d['wifi'];
    if (wifi is Map && wifi['ssid'] is String) {
      await app.port.saveSignWifiProfile({
        'id': id,
        'ssid': wifi['ssid'],
        'security': wifi['security'] ?? 'wpa2',
        'bssid': wifi['bssid'] ?? '',
        'password': wifi['password'],
      });
      count++;
    }
    return count;
  }
}
