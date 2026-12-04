import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:church_service_timer/app/update_checker.dart';
import 'package:church_service_timer/app/update_installer.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/windows/mini_window.dart';
import 'package:church_service_timer/windows/stage_output.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:nsd/nsd.dart' as nsd;

/// A file handed to the Android share sheet (Bluetooth, messaging, email…).
class SharedFile {
  final String name, mimeType;
  final Uint8List bytes;
  const SharedFile(this.name, this.bytes, this.mimeType);
  SharedFile.text(this.name, String content, this.mimeType)
    : bytes = Uint8List.fromList(utf8.encode(content));
}

/// A file chosen by the person: its name and what is in it.
class PickedFile {
  final String name;
  final Uint8List bytes;
  const PickedFile(this.name, this.bytes);
}

abstract class DevicePort {
  /// A computer with a window, keyboard and mouse rather than a phone or
  /// tablet. Screens use it to hide what only a phone has (the camera
  /// scanner, battery settings) and to word things for a PC.
  bool get isDesktop => false;

  /// A full-screen stage window on a second monitor or projector, where
  /// the device can open one (a PC); null elsewhere.
  StageOutputHost? get stageOutput => null;

  /// The app window made small and kept above other programs, for the
  /// mini timer, where the device can do that (a PC); null elsewhere.
  MiniWindow? get miniWindow => null;

  /// The app window made truly full screen, for the stage on the
  /// operator's own screen, where the device has a window to change (a
  /// PC); null elsewhere.
  FullScreenWindow? get fullScreenWindow => null;

  Future<Json> signWifiProfile(String id) async => {
    'ssid': '',
    'supported': false,
    'wifiEnabled': true,
  };
  Future<void> saveSignWifiProfile(Json profile) async {}
  Future<bool> joinSignWifi(String id) async => false;
  Future<void> cancelSignWifi() async {}
  Future<Json> pairWifiProfile(String host) async => {};
  Future<void> savePairWifi(Json profile) async {}
  Future<void> forgetPairWifi(String host) async {}
  Future<bool> joinPairWifi(String host) async => false;
  Future<void> cancelPairWifi() async {}

  Future<void> printServicePdf(
    String name,
    Future<Uint8List> Function(double, double) layout,
  ) async => throw RuleError('Printing requires Android.');

  /// Opens the system share sheet with [files]. Returns false when the
  /// person closed the sheet without sending.
  Future<bool> shareFiles(List<SharedFile> files, {String? subject}) async =>
      throw RuleError('Sharing requires Android.');
  Future<String?> loadPairing() async => null;
  Future<void> savePairing(String value) async {}
  Future<List<Json>> discoverPairHosts() async => [];
  Future<void> setDisplayAutoReconnect(bool enabled) async {}
  Future<Json> displayNetworkInfo({bool requestName = false}) async => {};
  Future<void> advertisePairHost(int port, {String? hostId}) async {}
  Future<void> stopPairAdvertisement() async {}
  Future<Json> administerDisplay(
    String kind,
    String value,
    int generation,
  ) async => throw RuleError('Device administration requires Android.');
  Future<void> printServiceSheet(String name, String html) async =>
      throw RuleError('Printing requires Android.');
  Future<String> localNetworkAddress() async => '127.0.0.1';
  Future<void> saveDisplayPassword(String id, String password) async {}
  Future<String?> savedDisplayPassword(String id) async => null;
  Future<void> forgetDisplayPassword(String id) async {}
  Future<void> forgetDisplay() async {}

  void setBackgroundHandler(Future<void> Function()? handler) {}

  /// Called when a file is opened with, or shared to, the app.
  void setIncomingFileHandler(Future<void> Function()? handler) {}

  /// The file most recently opened with, or shared to, the app, read once.
  Future<Map<String, dynamic>?> takeIncomingFile() async => null;

  /// Called with the paths of files dropped on the app's window (a PC).
  void setFileDropHandler(void Function(List<String> paths)? handler) {}

  /// Called with the paths of files dragged over the app's window when
  /// they come over it, and with null when they leave it or are dropped
  /// (a PC), so a page can show where they will go.
  void setFileDragHandler(void Function(List<String>? paths)? handler) {}

  /// Hands the app a program file by its path, as if it had been opened
  /// with the app (a PC).
  void offerIncomingFile(String path) {}

  /// Receives Pause/Next taps from the active-service notification.
  void setNotificationActionHandler(
    Future<void> Function(String action)? handler,
  ) {}

  /// Updates the active-service notification card.
  Future<void> updateServiceNotification(Json card) async {}
  Future<bool> setActiveService(bool enabled) async => false;
  Future<bool> activeServiceRunning() async => false;
  Future<Json> displayPreferences() async => {'hardware': false};
  Future<List<Json>> discoverDisplays() async =>
      throw RuleError('Android Wi-Fi is required.');
  Future<Json> connectDisplay(String id, String password) async =>
      throw RuleError('Android Wi-Fi is required.');
  Future<void> disconnectDisplay() async {}
  Future<void> useSimulator() async {}
  Future<void> openWifiSettings() async {}

  /// Whether Android exempts this app from battery optimisation; null when
  /// unknown or not applicable.
  Future<bool?> batteryUnrestricted() async => null;
  Future<void> openBatterySettings() async {}

  /// Battery level (%), temperature (°C) and whether charging, for
  /// Diagnostics; empty when unavailable.
  Future<Json> batteryStatus() async => {};

  /// Phone make, model and Android version for a metrics report.
  Future<String> deviceDescription() async => '';

  /// Lets multicast through while web screens are served (Android).
  Future<void> setMulticastLock(bool on) async {}
  Future<Json> checkDisplay() async => {'connected': false};
  Future<Json> sendDisplay(
    Uint8List bytes,
    int generation,
    int? deadline,
  ) async => throw RuleError('Android Wi-Fi is required.');
  Future<bool> composeFeedback(String subject, String body) async => false;
  Future<String?> pickChurchBanner() async => null;

  /// Picks a photo for the church logo: upright, metadata-free, at most
  /// 1600 px on its longer side, as base64 JPEG or PNG. Cropping to a
  /// square happens in the app.
  Future<String?> pickChurchPhoto() async => null;

  /// Your picture for lyric slides: one picture, kept with the app's data
  /// on this device (not in backups). Here, in memory only, as tests and
  /// devices without storage need.
  Uint8List? _lyricPicture;
  Future<Uint8List?> loadLyricPicture() async => _lyricPicture;
  Future<void> saveLyricPicture(Uint8List bytes) async => _lyricPicture = bytes;

  /// Where Your picture is kept, for the second screen to read; null when
  /// it is not a file.
  Future<String?> lyricPicturePath() async => null;

  /// Picks a plain-text file of song words: `{name, content}`, or null.
  Future<Map<String, dynamic>?> pickTextFile() async => null;

  /// Picks several files at once for Import songs and files: each as its
  /// name and its bytes (at most [songLibraryFileLimit] and one more, so a
  /// file that is too big is known to be), whatever kind it is; the app
  /// looks inside to tell. Null when nothing was chosen.
  Future<List<PickedFile>?> pickSongFiles() async => null;

  /// Picks a picture for a slide or the Standby screen: decoded at screen
  /// size (never in full), upright, metadata-free and at most
  /// [slidePictureLongest] px on its longer side, as base64 JPEG (PNG when
  /// it has see-through parts). `{data, name, sourceWidth, sourceHeight,
  /// sourceBytes}`, or null when nothing was picked. Files up to
  /// [slidePictureSourceBytes] are taken.
  Future<Json?> pickSlidePicture() async => null;

  /// The picture files of slides and the Standby screen, kept with the
  /// app's data on this device by name ([slidePictureFile] and the like).
  /// Here, in memory only, as tests and devices without storage need.
  final Map<String, Uint8List> _pictureFiles = {};
  Future<void> savePictureFile(String name, Uint8List bytes) async =>
      _pictureFiles[name] = bytes;
  Future<Uint8List?> loadPictureFile(String name) async => _pictureFiles[name];
  Future<void> deletePictureFile(String name) async =>
      _pictureFiles.remove(name);
  Future<List<String>> pictureFiles() async => _pictureFiles.keys.toList();

  /// The folder the picture files are in, for the screens of this device
  /// (the second screen is another copy of the app) to read them by path;
  /// null when they are not files.
  Future<String?> pictureFolder() async => null;

  /// Picks a picture or a video for a picture of the Library or the
  /// Standby screen (the Windows file window or Android's document picker,
  /// offering both). A picture comes as [pickSlidePicture] hands it. A
  /// video comes as `{video, name, sourceBytes, temporary}`: the path of
  /// the file to check and keep, and whether it is a copy the app made to
  /// read it (Android's picker gives no path), which is moved into place
  /// rather than copied. Null when nothing was picked.
  Future<Json?> pickSlideMedia() async => pickSlidePicture();

  /// A picture or a video dropped on the window, read as [pickSlideMedia]
  /// hands one back (a PC; elsewhere nothing is dropped).
  Future<Json?> slideMediaAt(String path) async => null;

  /// The video files of slides and the Standby screen, kept with the app's
  /// data on this device by name ([slideVideoFile]). Here, names only, as
  /// tests and devices without storage need.
  final Set<String> _videoFiles = {};

  /// Keeps the video at [from] as [name]: copied (the original stays where
  /// it is), or moved when it is a copy the app made.
  Future<void> keepVideoFile(
    String from,
    String name, {
    bool move = false,
  }) async => _videoFiles.add(name);
  Future<void> deleteVideoFile(String name) async => _videoFiles.remove(name);
  Future<List<String>> videoFiles() async => _videoFiles.toList();

  /// The folder the video files are in, for the screens that play them to
  /// open them by path; null when they are not files.
  Future<String?> videoFolder() async => null;

  /// Reads the video at [path] for the MP4 check and its id, or null when
  /// it cannot be opened. Only the boxes the check needs are read.
  Future<Mp4Source?> openVideo(String path) async {
    try {
      final file = await File(path).open();
      return FileMp4Source(file, await file.length());
    } catch (_) {
      return null;
    }
  }

  /// The first frame of the video at [path], turned upright by [rotation]
  /// degrees where the decoder does not turn it itself, at most
  /// [slidePictureLongest] px on its longer side, as JPEG or PNG; null
  /// when this device cannot decode it (it then cannot play it either).
  /// [width] × [height] is the size the screens show (the MP4 check's).
  Future<Uint8List?> videoFirstFrame(
    String path, {
    int rotation = 0,
    int width = 0,
    int height = 0,
  }) async => null;

  /// Opens an https web page in the phone's browser; false if none could.
  Future<bool> openWebPage(String url) async => false;

  /// Looks for a newer version when the person asks in Settings › About.
  /// A device without the internet, and every test, gets one that never
  /// uses the network.
  UpdateChecker get updateChecker => const UpdateChecker.offline();

  /// Downloads a newer version's installer and starts it, when the
  /// operator asks and confirms, where the device can (a PC). Null
  /// elsewhere: a phone opens the download page instead.
  UpdateInstaller? get updateInstaller => null;
  Future<String> installedVersion() async => appVersion;
  Future<void> setKeepScreenAwake(bool enabled) async {}
  Future<Map<String, dynamic>?> pickBackup() => pickFile();
  Future<bool> hasTinosFont() async => false;
  Future<Json> rasterizeTinos(TextLayout layout) async =>
      throw RuleError('Native font rendering requires Android.');
  Future<Json> notificationStatus() async => {
    'enabled': false,
    'exact': false,
    'sound': false,
  };
  Future<void> enableNotifications() async {}
  Future<void> openNotificationSettings() async {}
  Future<void> requestExactWarnings() async {}
  Future<void> syncWarnings(Json plan) async {}
  Future<void> testNotification() async {}

  /// On a PC: whether a warning's notification plays the Windows
  /// notification sound. A phone manages sound in its own settings.
  Future<void> setWarningSound(bool on) async {}

  /// On a PC: the countdown as the tooltip of an icon in the notification
  /// area, beside the Windows clock, for when another program is in front
  /// of the app. [text] is null when nothing is running. A phone has its
  /// ongoing notification instead.
  Future<void> showTrayCountdown(String? text) async {}

  /// On a PC: whether that icon is shown at all.
  Future<void> setTrayCountdown(bool on) async {}

  /// On a PC: the window is about to close and the app with it.
  Future<void> windowClosing() async {}

  /// On a PC: the operator's choices for the second screen (which monitor
  /// was used last, whether it opens with a service, what it shows). Kept
  /// on that computer only, never in the app's state or its backups.
  Future<Json> secondScreenSettings() async => {};
  Future<void> saveSecondScreenSettings(Json settings) async {}
  Future<Stamp> clock();
  Future<String?> load();
  Future<void> save(String state);
  Future<Map<String, dynamic>?> pickFile();
  Future<void> exportFile(String filename, String content);
}

/// Finding and announcing a host on the local network, and printing a PDF:
/// both go through plugins that behave the same on Android and Windows.
mixin LocalNetworkPairing on DevicePort {
  @override
  Future<void> printServicePdf(
    String name,
    Future<Uint8List> Function(double, double) layout,
  ) async {
    await Printing.layoutPdf(
      name: name,
      onLayout: (format) => layout(format.width, format.height),
    );
  }

  @override
  Future<List<Json>> discoverPairHosts() async {
    final discovery = await nsd.startDiscovery(
      '_cstimer._tcp',
      ipLookupType: nsd.IpLookupType.v4,
    );
    try {
      await Future<void>.delayed(const Duration(seconds: 2));
      return [
        for (final service in discovery.services)
          if (service.port != null && service.txt?['id'] != null)
            for (final address in service.addresses ?? [])
              {
                'id': utf8.decode(service.txt!['id']!),
                'address': address.address,
                'port': service.port,
              },
      ];
    } finally {
      await nsd.stopDiscovery(discovery);
    }
  }

  nsd.Registration? _pairRegistration;
  int _pairAdvertisementGeneration = 0;
  @override
  Future<void> advertisePairHost(int port, {String? hostId}) async {
    await stopPairAdvertisement();
    final generation = _pairAdvertisementGeneration;
    final registration = await nsd.register(
      nsd.Service(
        name: 'Church Service Timer',
        type: '_cstimer._tcp',
        port: port,
        txt: hostId == null
            ? null
            : {'id': Uint8List.fromList(utf8.encode(hostId))},
      ),
    );
    if (generation != _pairAdvertisementGeneration) {
      await nsd.unregister(registration);
    } else {
      _pairRegistration = registration;
    }
  }

  @override
  Future<void> stopPairAdvertisement() async {
    _pairAdvertisementGeneration++;
    final registration = _pairRegistration;
    _pairRegistration = null;
    if (registration != null) await nsd.unregister(registration);
  }
}

class AndroidPort extends DevicePort with LocalNetworkPairing {
  @override
  Future<Json> signWifiProfile(String id) async => Map<String, dynamic>.from(
    await channel.invokeMethod<Map>('signWifiProfile', id) ?? {},
  );
  @override
  Future<void> saveSignWifiProfile(Json profile) =>
      channel.invokeMethod<void>('saveSignWifiProfile', profile);
  @override
  Future<bool> joinSignWifi(String id) async =>
      await channel.invokeMethod<bool>('joinSignWifi', id) ?? false;
  @override
  Future<void> cancelSignWifi() => channel.invokeMethod<void>('cancelSignWifi');
  @override
  Future<Json> pairWifiProfile(String host) async => Map<String, dynamic>.from(
    await channel.invokeMethod<Map>('pairWifiProfile', host) ?? {},
  );
  @override
  Future<void> savePairWifi(Json profile) =>
      channel.invokeMethod<void>('savePairWifi', profile);
  @override
  Future<void> forgetPairWifi(String host) =>
      channel.invokeMethod<void>('forgetPairWifi', host);
  @override
  Future<bool> joinPairWifi(String host) async =>
      await channel.invokeMethod<bool>('joinPairWifi', host) ?? false;
  @override
  Future<void> cancelPairWifi() => channel.invokeMethod<void>('cancelPairWifi');

  @override
  Future<bool> shareFiles(List<SharedFile> files, {String? subject}) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        subject: subject,
        title: subject,
        files: [
          for (final f in files)
            XFile.fromData(f.bytes, mimeType: f.mimeType, name: f.name),
        ],
        fileNameOverrides: [for (final f in files) f.name],
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  @override
  Future<String?> loadPairing() => channel.invokeMethod<String>('loadPairing');
  @override
  Future<void> savePairing(String value) =>
      channel.invokeMethod<void>('savePairing', value);
  @override
  Future<void> setDisplayAutoReconnect(bool enabled) =>
      channel.invokeMethod<void>('w2AutoReconnect', enabled);
  @override
  Future<Json> displayNetworkInfo({bool requestName = false}) async =>
      Map<String, dynamic>.from(
        (await channel.invokeMethod<Map>('w2NetworkInfo', requestName)) ?? {},
      );
  static const channel = MethodChannel('church.timer/device');
  @override
  Future<Json> administerDisplay(
    String kind,
    String value,
    int generation,
  ) async => Map<String, dynamic>.from(
    (await channel.invokeMethod<Map>('w2Admin', {
      'kind': kind,
      'value': value,
      'generation': generation,
    }))!,
  );
  @override
  Future<void> printServiceSheet(String name, String html) =>
      channel.invokeMethod<void>('printSheet', {'name': name, 'html': html});
  @override
  Future<String> localNetworkAddress() async =>
      (await channel.invokeMethod<String>('localAddress'))!;
  @override
  Future<void> saveDisplayPassword(String id, String password) =>
      channel.invokeMethod<void>('saveDisplayPassword', {
        'id': id,
        'password': password,
      });
  @override
  Future<String?> savedDisplayPassword(String id) =>
      channel.invokeMethod<String>('savedDisplayPassword', id);
  @override
  Future<void> forgetDisplayPassword(String id) =>
      channel.invokeMethod<void>('forgetDisplayPassword', id);
  @override
  Future<void> forgetDisplay() => channel.invokeMethod<void>('forgetDisplay');

  Future<void> Function()? _backgroundHandler;
  Future<void> Function(String action)? _notificationHandler;
  Future<void> Function()? _incomingHandler;
  void _dispatch() => channel.setMethodCallHandler(
    _backgroundHandler == null &&
            _notificationHandler == null &&
            _incomingHandler == null
        ? null
        : (call) async {
            if (call.method == 'backgroundTick')
              await _backgroundHandler?.call();
            if (call.method == 'notificationAction' && call.arguments is String)
              await _notificationHandler?.call(call.arguments as String);
            if (call.method == 'incomingFile') await _incomingHandler?.call();
          },
  );

  @override
  void setIncomingFileHandler(Future<void> Function()? handler) {
    _incomingHandler = handler;
    _dispatch();
  }

  @override
  Future<Map<String, dynamic>?> takeIncomingFile() async {
    final result = await channel.invokeMethod<Map>('takeIncomingFile');
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  @override
  void setBackgroundHandler(Future<void> Function()? handler) {
    _backgroundHandler = handler;
    _dispatch();
  }

  @override
  void setNotificationActionHandler(
    Future<void> Function(String action)? handler,
  ) {
    _notificationHandler = handler;
    _dispatch();
  }

  @override
  Future<void> updateServiceNotification(Json card) =>
      channel.invokeMethod<void>('serviceNotification', card);

  @override
  Future<bool> setActiveService(bool enabled) async =>
      await channel.invokeMethod<bool>('activeService', enabled) ?? false;
  @override
  Future<bool> activeServiceRunning() async =>
      await channel.invokeMethod<bool>('activeServiceRunning') ?? false;
  @override
  Future<Json> displayPreferences() async => Map<String, dynamic>.from(
    (await channel.invokeMethod<Map>('w2Preferences'))!,
  );
  @override
  Future<List<Json>> discoverDisplays() async =>
      (await channel.invokeMethod<List>(
        'w2Discover',
      ))!.map((v) => Map<String, dynamic>.from(v)).toList();
  @override
  Future<Json> connectDisplay(String id, String password) async =>
      Map<String, dynamic>.from(
        (await channel.invokeMethod<Map>('w2Connect', {
          'id': id,
          'password': password,
        }))!,
      );
  @override
  Future<void> disconnectDisplay() =>
      channel.invokeMethod<void>('w2Disconnect');
  @override
  Future<void> useSimulator() => channel.invokeMethod<void>('w2Simulator');
  @override
  Future<void> openWifiSettings() => channel.invokeMethod<void>('wifiSettings');
  @override
  Future<bool?> batteryUnrestricted() =>
      channel.invokeMethod<bool>('batteryUnrestricted');
  @override
  Future<void> openBatterySettings() =>
      channel.invokeMethod<void>('batterySettings');
  @override
  Future<Json> checkDisplay() async =>
      Map<String, dynamic>.from((await channel.invokeMethod<Map>('w2Status'))!);
  @override
  Future<Json> sendDisplay(
    Uint8List bytes,
    int generation,
    int? deadline,
  ) async => Map<String, dynamic>.from(
    (await channel.invokeMethod<Map>('w2Send', {
      'bytes': bytes,
      'generation': generation,
      'deadline': deadline,
    }))!,
  );
  @override
  Future<bool> composeFeedback(String subject, String body) async =>
      await channel.invokeMethod<bool>('composeFeedback', {
        'subject': subject,
        'body': body,
      }) ??
      false;
  @override
  Future<String?> pickChurchBanner() =>
      channel.invokeMethod<String>('pickChurchBanner');
  @override
  Future<String?> pickChurchPhoto() =>
      channel.invokeMethod<String>('pickChurchPhoto');
  Future<File> _lyricPictureFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/lyric-picture.jpg',
  );
  @override
  Future<Uint8List?> loadLyricPicture() async {
    final f = await _lyricPictureFile();
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> saveLyricPicture(Uint8List bytes) async {
    final f = await _lyricPictureFile();
    await f.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<String?> lyricPicturePath() async => (await _lyricPictureFile()).path;

  @override
  Future<Json?> pickSlidePicture() async {
    final result = await channel.invokeMethod<Map>('pickSlidePicture');
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  Future<Directory> _pictureDir() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/slide-pictures',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<void> savePictureFile(String name, Uint8List bytes) async {
    final dir = await _pictureDir();
    final next = File('${dir.path}/$name.part');
    await next.writeAsBytes(bytes, flush: true);
    await next.rename('${dir.path}/$name');
  }

  @override
  Future<Uint8List?> loadPictureFile(String name) async {
    final f = File('${(await _pictureDir()).path}/$name');
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> deletePictureFile(String name) async {
    final f = File('${(await _pictureDir()).path}/$name');
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> pictureFiles() async => [
    for (final e in (await _pictureDir()).listSync())
      if (e is File && !e.path.endsWith('.part')) e.uri.pathSegments.last,
  ];

  @override
  Future<String?> pictureFolder() async => (await _pictureDir()).path;

  @override
  Future<Json?> pickSlideMedia() async {
    final result = await channel.invokeMethod<Map>('pickSlideMedia');
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  Future<Directory> _videoDir() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/slide-videos',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  @override
  Future<void> keepVideoFile(
    String from,
    String name, {
    bool move = false,
  }) async {
    final dir = await _videoDir();
    final to = '${dir.path}/$name';
    if (move) {
      // The picker's copy is in this folder already: put in place.
      await File(from).rename(to);
      return;
    }
    final part = File('$to.part');
    await File(from).copy(part.path);
    await part.rename(to);
  }

  @override
  Future<void> deleteVideoFile(String name) async {
    final f = File('${(await _videoDir()).path}/$name');
    if (await f.exists()) await f.delete();
  }

  @override
  Future<List<String>> videoFiles() async => [
    for (final e in (await _videoDir()).listSync())
      if (e is File && !e.path.endsWith('.part')) e.uri.pathSegments.last,
  ];

  @override
  Future<String?> videoFolder() async => (await _videoDir()).path;

  @override
  Future<Uint8List?> videoFirstFrame(
    String path, {
    int rotation = 0,
    int width = 0,
    int height = 0,
  }) => channel.invokeMethod<Uint8List>('videoFirstFrame', {'path': path});
  @override
  Future<Map<String, dynamic>?> pickTextFile() async {
    final result = await channel.invokeMethod<Map>('pickText');
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  @override
  Future<List<PickedFile>?> pickSongFiles() async {
    final result = await channel.invokeMethod<List>('pickSongFiles');
    if (result == null) return null;
    return [
      for (final e in result)
        PickedFile(
          '${(e as Map)['name']}',
          Uint8List.fromList((e['bytes'] as List).cast<int>()),
        ),
    ];
  }

  @override
  Future<bool> openWebPage(String url) async =>
      await channel.invokeMethod<bool>('openWebPage', {'url': url}) ?? false;
  @override
  UpdateChecker get updateChecker => const UpdateChecker();
  @override
  Future<String> installedVersion() async =>
      await channel.invokeMethod<String>('appVersion') ?? appVersion;
  @override
  Future<void> setKeepScreenAwake(bool enabled) =>
      channel.invokeMethod<void>('keepScreenAwake', enabled);
  @override
  Future<Map<String, dynamic>?> pickBackup() async {
    final result = await channel.invokeMethod<Map>('pick', {
      'maxBytes': backupLimitBytes,
    });
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  @override
  Future<bool> hasTinosFont() async =>
      await channel.invokeMethod<bool>('hasTinosFont') ?? false;
  @override
  Future<Json> rasterizeTinos(TextLayout layout) async =>
      Map<String, dynamic>.from(
        (await channel.invokeMethod<Map>('rasterizeTinos', layout.toJson()))!,
      );
  @override
  Future<Json> notificationStatus() async => Map<String, dynamic>.from(
    (await channel.invokeMethod<Map>('notificationStatus'))!,
  );
  @override
  Future<void> enableNotifications() =>
      channel.invokeMethod<void>('enableNotifications');
  @override
  Future<void> openNotificationSettings() =>
      channel.invokeMethod<void>('notificationSettings');
  @override
  Future<void> requestExactWarnings() =>
      channel.invokeMethod<void>('exactWarnings');
  @override
  Future<void> syncWarnings(Json plan) =>
      channel.invokeMethod<void>('syncWarnings', plan);
  @override
  Future<void> testNotification() =>
      channel.invokeMethod<void>('testNotification');
  @override
  Future<Stamp> clock() async => Stamp.fromJson(
    Map<String, dynamic>.from((await channel.invokeMethod('clock')) as Map),
  );
  @override
  Future<String?> load() => channel.invokeMethod<String>('load');
  @override
  Future<void> save(String state) => channel.invokeMethod<void>('save', state);
  @override
  Future<Map<String, dynamic>?> pickFile() async {
    final result = await channel.invokeMethod<Map>('pick', {
      'maxBytes': backupLimitBytes, // Allows reviewed multi-program bundles.
    });
    return result == null ? null : Map<String, dynamic>.from(result);
  }

  @override
  Future<void> setMulticastLock(bool on) =>
      channel.invokeMethod<void>('multicastLock', on);

  @override
  Future<String> deviceDescription() async =>
      await channel.invokeMethod<String>('deviceDescription') ?? '';

  @override
  Future<Json> batteryStatus() async => Map<String, dynamic>.from(
    await channel.invokeMethod<Map>('batteryStatus') ?? {},
  );

  @override
  Future<void> exportFile(String filename, String content) => channel
      .invokeMethod<void>('export', {'name': filename, 'content': content});
}

/// An MP4 on disk, read a few boxes at a time for the check: a video of a
/// gigabyte is never read whole. Closed with [close].
class FileMp4Source extends Mp4Source {
  final RandomAccessFile file;
  @override
  final int length;
  FileMp4Source(this.file, this.length);

  @override
  Future<Uint8List> read(int offset, int count) async {
    if (offset >= length || count <= 0) return Uint8List(0);
    await file.setPosition(offset);
    return file.read(count);
  }

  @override
  Future<void> close() => file.close();
}
