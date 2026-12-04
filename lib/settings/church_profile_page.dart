import 'package:church_service_timer/shared/device_words.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/settings/settings_wide.dart';
import 'package:church_service_timer/shared/wide_layout.dart';
import 'dart:convert';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/live/running_service_bar.dart';
import 'package:church_service_timer/settings/image_crop_page.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/church_banner.dart';
import 'package:church_service_timer/shared/editor_save.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Church profile: the logo shown at the top of every page, the church
/// name, the banner used on printouts and reports, and the CCLI licence
/// number with the switch for the copyright line. Photos are cropped
/// in the app to the shape each one needs: square for the logo, 3:1 for
/// the banner. Nothing is kept until Save, which is in the top bar like
/// the Slides editors', with Ctrl+S and a question when leaving with
/// changes.
class ChurchProfilePage extends StatefulWidget {
  final AppController controller;
  const ChurchProfilePage({super.key, required this.controller});
  @override
  State<ChurchProfilePage> createState() => _ChurchProfilePageState();
}

class _ChurchProfilePageState extends State<ChurchProfilePage> {
  AppController get c => widget.controller;
  late final TextEditingController name = TextEditingController(
    text: c.state.churchName,
  )..addListener(() => setState(() {}));
  late final TextEditingController licence = TextEditingController(
    text: c.state.ccliLicence,
  )..addListener(() => setState(() {}));
  late bool showCopyright = c.state.showCopyright;
  late String logo = c.state.churchLogo;
  late String banner = c.state.churchBanner;

  /// What the profile was when the page opened, to tell what has changed.
  late final String _openedName = c.state.churchName,
      _openedLogo = c.state.churchLogo,
      _openedBanner = c.state.churchBanner,
      _openedLicence = c.state.ccliLicence;
  late final bool _openedShowCopyright = c.state.showCopyright;
  String? logoError, bannerError, error, saveError;
  String? picking;
  bool saving = false;

  bool get busy => saving || picking != null;

  /// Whether the name, logo, banner, CCLI licence number or copyright
  /// switch differs from when the page opened. Typing the name back, or
  /// choosing the old logo back, is no change.
  bool get unsaved =>
      name.text != _openedName ||
      logo != _openedLogo ||
      banner != _openedBanner ||
      ccliLicenceValue(licence.text) != _openedLicence ||
      showCopyright != _openedShowCopyright;

  @override
  void dispose() {
    name.dispose();
    licence.dispose();
    super.dispose();
  }

  /// Picks a photo, then crops it to the shape [kind] needs.
  Future<void> pick(String kind) async {
    setState(() {
      picking = kind;
      if (kind == 'logo') {
        logoError = null;
      } else {
        bannerError = null;
      }
    });
    try {
      final photo = await c.port.pickChurchPhoto();
      if (photo == null || !mounted) return;
      final bytes = base64Decode(photo);
      final cropped = kind == 'logo'
          ? await ImageCropPage.logo(context, bytes)
          : await ImageCropPage.banner(context, bytes);
      if (cropped == null || !mounted) return;
      if (kind == 'logo') {
        churchLogoValue(cropped);
        setState(() => logo = cropped);
      } else {
        await validateBannerPixels(cropped);
        if (mounted) setState(() => banner = cropped);
      }
    } catch (_) {
      if (!mounted) return;
      const problem =
          'Could not use this photo. Choose a JPEG, PNG or WebP up to 5 MB and 40 megapixels.';
      setState(() {
        if (kind == 'logo') {
          logoError = problem;
        } else {
          bannerError = problem;
        }
      });
    } finally {
      if (mounted) setState(() => picking = null);
    }
  }

  Future<void> save() async {
    String value;
    try {
      value = churchNameValue(name.text);
    } catch (e) {
      setState(() => error = '$e');
      return;
    }
    final number = ccliLicenceValue(licence.text);
    setState(() {
      saving = true;
      error = null;
      saveError = null;
    });
    final saved = await c.commit((draft, _) {
      draft.churchName = value;
      draft.ccliLicence = number;
      draft.showCopyright = showCopyright;
      draft.churchLogo = logo;
      draft.churchBanner = banner;
    });
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      final why = c.error ?? 'Could not save. Try again.';
      setState(() {
        saving = false;
        saveError = why;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(why)));
    }
  }

  Widget section(String title, String note, List<Widget> children) {
    final colors = appColors(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FinishCard(
        radius: 20,
        flat: (child) => Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: colors.border),
            borderRadius: BorderRadius.circular(20),
          ),
          child: child,
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(note, style: TextStyle(color: colors.muted, fontSize: 13)),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      ),
    );
  }

  Widget problem(String? text) => text == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            text,
            style: TextStyle(color: appColors(context).warning),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final shownName = name.text.trim().isEmpty
        ? 'Church Service Timer'
        : name.text.trim();
    final wide = isWideWindow(context);
    final appBar = editorAppBar(
      context,
      title: 'Church profile',
      save: EditorSaveButton(
        buttonKey: const ValueKey('save-church-profile'),
        unsaved: unsaved,
        saving: busy,
        onSave: save,
        what: 'church profile',
      ),
      bottom: c.liveSession.active
          ? RunningServiceBar.forContext(context, controller: c)
          : null,
    );
    // What the top of every page will look like.
    final headerPreview = Container(
      key: const ValueKey('profile-header-preview'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          ChurchTimerMark(logo: logo),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              shownName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    final copyrightPreview = Container(
      key: const ValueKey('profile-copyright-preview'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xff1d1d3f),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Opacity(
        opacity: showCopyright ? 1 : .45,
        child: Text(
          copyrightLine(
                LyricItem(
                  id: 'sample',
                  kind: 'song',
                  title: 'Come Thou Fount',
                  by: 'Robert Robinson',
                  copyright: 'Public Domain',
                  ccli: '108389',
                  words: 'x',
                ),
                ccliLicenceValue(licence.text),
              ) ??
              '',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 12.5),
        ),
      ),
    );
    final bannerPreview = Semantics(
      button: true,
      label: 'Choose church banner',
      child: InkWell(
        key: const ValueKey('choose-church-banner'),
        borderRadius: BorderRadius.circular(18),
        onTap: busy ? null : () => pick('banner'),
        child: ChurchProfileBanner(image: banner),
      ),
    );
    final logoSection = section(
      'Logo',
      'Square, shown at the top left of every page. After choosing a photo you crop it to a square.',
      [
        Row(
          children: [
            ChurchTimerMark(size: 72, logo: logo),
            const SizedBox(width: 16),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('choose-church-logo'),
                    onPressed: busy ? null : () => pick('logo'),
                    icon: const Icon(Icons.crop_square),
                    label: Text(
                      picking == 'logo'
                          ? 'Opening photo…'
                          : logo.isEmpty
                          ? 'Choose logo'
                          : 'Change logo',
                    ),
                  ),
                  if (logo.isNotEmpty)
                    TextButton(
                      key: const ValueKey('remove-church-logo'),
                      onPressed: busy ? null : () => setState(() => logo = ''),
                      child: const Text('Use built-in mark'),
                    ),
                ],
              ),
            ),
          ],
        ),
        problem(logoError),
      ],
    );
    final nameSection = section(
      'Church name',
      'Shown at the top of every page, on the opening screen and on new service reports. Services already loaded and older reports keep the name they had.',
      [
        TextField(
          controller: name,
          enabled: !busy,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Church name (optional)',
            hintText: 'e.g. Grace Community Church',
            errorText: error,
          ),
        ),
      ],
    );
    final copyrightSection = section(
      'Songs and copyright',
      'Many licences ask that a song’s writers, copyright and CCLI numbers are shown. The numbers come from the song (the song editor has a box for each), and your licence number is kept here once.',
      [
        TextField(
          key: const ValueKey('ccli-licence-field'),
          controller: licence,
          enabled: !busy,
          maxLength: lyricCcliDigits,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'CCLI licence number (optional)',
            hintText: 'e.g. 1234567',
            counterText: '',
          ),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          key: const ValueKey('show-copyright-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Show the copyright line on the screens'),
          subtitle: const Text(
            'The first slide of a song shows its writers, copyright and CCLI numbers in small print along the bottom. Off at first, so every screen stays as it is.',
          ),
          value: showCopyright,
          onChanged: busy ? null : (v) => setState(() => showCopyright = v),
        ),
      ],
    );
    final bannerSection = section(
      'Banner',
      'Three times as wide as it is tall, used on printed services and reports. After choosing a photo you crop it to that shape.',
      [
        // In a wide window the banner is in the preview pane.
        if (!wide) ...[bannerPreview, const SizedBox(height: 10)],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : () => pick('banner'),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                picking == 'banner'
                    ? 'Opening photo…'
                    : banner.isEmpty
                    ? 'Choose banner'
                    : 'Change banner',
              ),
            ),
            if (banner.isNotEmpty)
              TextButton(
                onPressed: busy ? null : () => setState(() => banner = ''),
                child: const Text('Use built-in banner'),
              ),
          ],
        ),
        problem(bannerError),
      ],
    );
    final failure = saveError == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              saveError!,
              key: const ValueKey('profile-save-error'),
              style: TextStyle(color: colors.warning),
            ),
          );
    Widget page(Widget child) => EditorSavePage(
      unsaved: unsaved,
      saving: busy,
      onSave: save,
      keyPrefix: 'church-profile',
      what: 'church profile',
      discardNote:
          'If you discard them, the church name, logo, banner, licence number and copyright switch stay as they were saved.',
      child: child,
    );
    if (wide) {
      return page(
        Scaffold(
          appBar: appBar,
          body: SafeArea(
            bottom: false,
            child: SplitPage(
              mainMaxWidth: 704,
              main: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(32, 28, 32, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?failure,
                    nameSection,
                    logoSection,
                    copyrightSection,
                    bannerSection,
                  ],
                ),
              ),
              side: SidePane(
                title: 'Preview',
                note:
                    'How your church appears as you change it. Nothing is kept until you save.',
                children: [
                  PaneBlock(
                    heading: 'Top of each page',
                    detail: 'The logo and name, at the top left of the app.',
                    child: headerPreview,
                  ),
                  PaneBlock(
                    heading: 'Under the first slide of a song',
                    detail: showCopyright
                        ? 'In small print along the bottom of the screens.'
                        : 'Nothing is shown while the switch is off.',
                    child: copyrightPreview,
                  ),
                  PaneBlock(
                    heading: 'Printed services and reports',
                    detail: 'The banner across the top of the page.',
                    child: bannerPreview,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return page(
      Scaffold(
        appBar: appBar,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // On a card of its own, so its words are not straight on
                    // the finish.
                    section(
                      'Top of each page',
                      deviceText(
                        'Preview of the top of each page. Tap the logo there to come back here.',
                      ),
                      [headerPreview],
                    ),
                    ?failure,
                    logoSection,
                    nameSection,
                    copyrightSection,
                    bannerSection,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
