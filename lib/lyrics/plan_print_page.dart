import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/app/platform.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/plan_panel.dart';
import 'package:church_service_timer/lyrics/plan_pdf.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:church_service_timer/shared/app_theme.dart';
import 'package:church_service_timer/shared/finish_widgets.dart';
import 'package:church_service_timer/shared/home_widgets.dart';
import 'package:church_service_timer/shared/ui_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Opens Print or share the plan.
Future<void> openPlanPrint(BuildContext context, AppController app) =>
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => PlanPrintPage(app: app)));

/// Print or share Today's plan: the choices (paper, order of service or the
/// full words, what to include, who leads each item) beside a picture of the
/// page; Print, Save as PDF, and Share as text for WhatsApp. Stage notes are
/// private, so they are left off unless ticked. Side by side on a computer,
/// one under the other on a phone. See docs/LYRICS-DESIGN.md, "Print or
/// share the plan".
class PlanPrintPage extends StatefulWidget {
  final AppController app;
  const PlanPrintPage({super.key, required this.app});

  /// The choices made last time the page was open, while the app runs.
  static PlanPrintOptions remembered = const PlanPrintOptions();

  @override
  State<PlanPrintPage> createState() => _PlanPrintPageState();
}

class _PlanPrintPageState extends State<PlanPrintPage> {
  AppController get app => widget.app;
  late final TodaysPlan plan = TodaysPlan.of(app);
  late PlanPrintOptions _o = PlanPrintPage.remembered;
  final Map<int, TextEditingController> _leads = {};
  bool _sharing = false;
  String _copied = '';

  /// How many pages the PDF takes for the choices made, once worked out.
  int? _pages;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    plan.addListener(_planChanged);
    _count();
  }

  @override
  void dispose() {
    plan.removeListener(_planChanged);
    for (final c in _leads.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _planChanged() {
    if (!mounted) return;
    setState(() {});
    _count();
  }

  void _set(PlanPrintOptions next) {
    setState(() {
      _o = next;
      PlanPrintPage.remembered = next;
      _copied = '';
    });
    _count();
  }

  Map<String, String> get _times =>
      segmentStartTimes(app.state.session, app.state.clockFormat);

  /// Whether planned times can be printed: the program loaded has times and
  /// a row is under one of its segments.
  bool get _canTime {
    final times = _times;
    return times.isNotEmpty &&
        plan.items.any((e) => times.containsKey(e.segment));
  }

  PlanPrintOptions get _options => _canTime ? _o : _o.copyWith(times: false);

  String get _day => plan.day.isEmpty ? planDay(app.now.wall) : plan.day;

  PlanSheet _sheet() {
    final day = DateTime.tryParse(_day);
    return planSheet(
      rows: plan.items,
      itemOf: plan.itemOf,
      slidesOf: app.lyrics.slidesOf,
      options: _options,
      church: app.state.churchName,
      date: serviceDateLabel(
        (day ?? DateTime.fromMillisecondsSinceEpoch(app.now.wall))
            .millisecondsSinceEpoch,
      ),
      times: _times,
    );
  }

  Uint8List? get _banner {
    final b = app.state.churchBanner;
    if (b.isEmpty) return null;
    try {
      return base64Decode(b);
    } catch (_) {
      return null;
    }
  }

  Future<({Uint8List bytes, int pages})> _pdf({
    double? width,
    double? height,
  }) async => createPlanPdf(
    _sheet(),
    _options,
    regularFont: await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    boldFont: await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    bannerPng: _banner,
    width: width,
    height: height,
  );

  /// Works out the page count for the note under the picture.
  void _count() {
    final asked = ++_asked;
    unawaited(
      _pdf().then((pdf) {
        if (mounted && asked == _asked) setState(() => _pages = pdf.pages);
      }, onError: (_) {}),
    );
  }

  Future<void> _print() async {
    try {
      await app.port.printServicePdf(
        'Order of service',
        (w, h) async => (await _pdf(width: w, height: h)).bytes,
      );
    } catch (e) {
      if (mounted) planSay(context, 'Printing failed: ${_why(e)}');
    }
  }

  Future<void> _savePdf() async {
    try {
      final pdf = await _pdf();
      await app.port.shareFiles([
        SharedFile(planPdfName(_day), pdf.bytes, 'application/pdf'),
      ], subject: 'Order of service');
    } catch (e) {
      if (mounted) planSay(context, 'The PDF could not be saved: ${_why(e)}');
    }
  }

  static String _why(Object e) => e is RuleError ? e.message : '$e';

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      setState(() => _copied = 'Copied. Paste it into WhatsApp.');
    } catch (_) {
      setState(() => _copied = 'Select the text and copy it with Ctrl+C.');
    }
  }

  TextEditingController _lead(PlanEntry e) =>
      _leads.putIfAbsent(e.number, () => TextEditingController(text: e.lead));

  // ---- The choices ------------------------------------------------------------

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(text.toUpperCase(), style: sectionLabelStyle(context)),
  );

  Widget _switch(
    String key,
    String title,
    String? note,
    bool value,
    ValueChanged<bool>? onChanged,
  ) => CheckboxListTile(
    key: ValueKey('print-$key'),
    contentPadding: EdgeInsets.zero,
    dense: true,
    value: value,
    onChanged: onChanged == null ? null : (v) => onChanged(v ?? false),
    title: Text(title),
    subtitle: note == null ? null : Text(note),
  );

  Widget _choices(AppPalette colors) {
    final o = _options;
    final rows = plan.items;
    final canTime = _canTime;
    return AppPanel(
      key: const ValueKey('print-options'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('PRINT ORDER OF SERVICE', style: sectionLabelStyle(context)),
          _heading('Paper'),
          SegmentedButton<String>(
            key: const ValueKey('print-paper'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'a4', label: Text('A4')),
              ButtonSegment(value: 'letter', label: Text('Letter')),
            ],
            selected: {o.paper},
            onSelectionChanged: (v) => _set(_o.copyWith(paper: v.first)),
          ),
          _heading('Page'),
          SegmentedButton<String>(
            key: const ValueKey('print-layout'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: 'order',
                label: Text('Order of service', key: ValueKey('print-order')),
              ),
              ButtonSegment(
                value: 'words',
                label: Text('With full words', key: ValueKey('print-words')),
              ),
            ],
            selected: {o.layout},
            onSelectionChanged: (v) => _set(_o.copyWith(layout: v.first)),
          ),
          _heading('Include'),
          _switch(
            'notes',
            'Stage notes',
            'Private. Off unless you tick it.',
            o.notes,
            (v) => _set(_o.copyWith(notes: v)),
          ),
          _switch(
            'lead',
            'Who leads',
            'The names typed below',
            o.lead,
            (v) => _set(_o.copyWith(lead: v)),
          ),
          _switch(
            'times',
            'Planned times',
            canTime
                ? 'From the program “${app.state.session.timeline?.name ?? ''}”'
                : 'Needs a program with a start time, and rows put under its segments',
            o.times,
            canTime ? (v) => _set(_o.copyWith(times: v)) : null,
          ),
          _switch(
            'banner',
            'Church banner',
            _banner == null
                ? (app.state.churchName.isEmpty
                      ? 'Add the church’s name or banner in Settings › Church profile'
                      : 'The church’s name')
                : null,
            o.banner,
            (v) => _set(_o.copyWith(banner: v)),
          ),
          _switch(
            'large',
            'Large print',
            'Bigger letters, may use a second page',
            o.large,
            (v) => _set(_o.copyWith(large: v)),
          ),
          _heading('Who leads (optional)'),
          if (rows.isEmpty)
            Text(
              'The plan is empty.',
              style: TextStyle(color: colors.muted, fontSize: 13),
            ),
          for (final (i, e) in rows.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      '${i + 1}. ${plan.titleOf(e)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.muted, fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 6,
                    child: TextField(
                      key: ValueKey('print-lead-${e.number}'),
                      controller: _lead(e),
                      maxLength: planLeadLimit,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        hintText: 'Name',
                        isDense: true,
                        counterText: '',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                      ),
                      onChanged: (v) => plan.setLead(e.number, v),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('print-print'),
                  onPressed: rows.isEmpty ? null : _print,
                  icon: const Icon(Icons.print_outlined, size: 20),
                  label: const Text('Print'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('print-pdf'),
                  onPressed: rows.isEmpty ? null : _savePdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                  label: const Text('Save as PDF'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('print-share-text'),
            onPressed: rows.isEmpty
                ? null
                : () => setState(() {
                    _sharing = !_sharing;
                    _copied = '';
                  }),
            icon: Icon(_sharing ? Icons.expand_less : Icons.short_text),
            label: const Text('Share as text'),
          ),
        ],
      ),
    );
  }

  Widget _shareBox(AppPalette colors, String text) => AppPanel(
    key: const ValueKey('print-share-box'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('PLAIN TEXT, FOR WHATSAPP', style: sectionLabelStyle(context)),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(maxHeight: 260),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.input,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.border),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              key: const ValueKey('print-share-text-box'),
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            FilledButton(
              key: const ValueKey('print-copy'),
              onPressed: () => _copy(text),
              child: const Text('Copy'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _copied,
                key: const ValueKey('print-copied'),
                style: TextStyle(color: colors.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _preview(AppPalette colors, PlanSheet sheet) {
    final o = _options;
    final paper = planPaper(o.paper);
    final pages = _pages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: PlanPaper(
            sheet: sheet,
            options: o,
            banner: _banner,
            pageWidth: paper.width,
            pageHeight: paper.height,
            pages: pages ?? 1,
          ),
        ),
        const SizedBox(height: 8),
        FinishCard(
          flat: (child) => child,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              [
                o.paper == 'letter' ? 'Letter' : 'A4',
                if (pages != null) pages == 1 ? '1 page' : '$pages pages',
                if (o.words) 'full words for the band',
              ].join(' · '),
              key: const ValueKey('print-pages'),
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColors(context);
    final sheet = _sheet();
    final text = planShareText(sheet, _options);
    return Scaffold(
      key: const ValueKey('plan-print-page'),
      appBar: AppBar(
        flexibleSpace: finishBar(context),
        title: const Text('Print or share the plan'),
      ),
      body: LayoutBuilder(
        builder: (context, space) {
          if (space.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 380,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                    children: [_choices(colors)],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(8, 16, 16, 16),
                    children: [
                      if (_sharing) ...[
                        _shareBox(colors, text),
                        const SizedBox(height: 12),
                      ],
                      _preview(colors, sheet),
                    ],
                  ),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _choices(colors),
              const SizedBox(height: 12),
              if (_sharing) ...[
                _shareBox(colors, text),
                const SizedBox(height: 12),
              ],
              _preview(colors, sheet),
            ],
          );
        },
      ),
    );
  }
}

/// A picture of the printed page: white paper drawn as the PDF lays it
/// out (the same sheet, sizes in points), scaled to the width it has, with
/// a dashed line where each page ends.
class PlanPaper extends StatelessWidget {
  final PlanSheet sheet;
  final PlanPrintOptions options;
  final Uint8List? banner;
  final double pageWidth, pageHeight;
  final int pages;
  const PlanPaper({
    super.key,
    required this.sheet,
    required this.options,
    required this.pageWidth,
    required this.pageHeight,
    this.banner,
    this.pages = 1,
  });

  static const ink = Color(0xff15171c),
      muted = Color(0xff5b6270),
      rule = Color(0xffc9ced8);

  @override
  Widget build(BuildContext context) {
    final k = options.large ? 1.5 : 1.0, base = 10.5 * k;
    TextStyle style({
      double size = 1,
      bool strong = false,
      Color color = ink,
      bool italic = false,
      double spacing = 0,
    }) => TextStyle(
      fontFamily: 'Roboto',
      fontSize: base * size,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      color: color,
      letterSpacing: spacing,
      height: 1.3,
    );

    Widget notes(PlanSheetRow r) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final n in r.notes)
          Container(
            margin: EdgeInsets.only(top: 3 * k),
            padding: EdgeInsets.only(left: 6 * k),
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: ink, width: 2.5)),
            ),
            child: Text('Note: $n', style: style(size: .92)),
          ),
      ],
    );

    Widget order(PlanSheetRow r) => Container(
      padding: EdgeInsets.symmetric(vertical: 6 * k),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: rule, width: .6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 20 * k,
            child: Text(
              '${r.number}',
              textAlign: TextAlign.right,
              style: style(strong: true, color: muted),
            ),
          ),
          SizedBox(width: 10 * k),
          SizedBox(
            width: 88 * k,
            child: Padding(
              padding: EdgeInsets.only(top: 1.5 * k),
              child: Text(
                r.kind.toUpperCase(),
                style: style(size: .72, color: muted, spacing: .8),
              ),
            ),
          ),
          SizedBox(width: 8 * k),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.title,
                  style: r.empty
                      ? style(italic: true, color: muted)
                      : style(strong: true),
                ),
                if (r.line.isNotEmpty)
                  Text(r.line, style: style(italic: true, color: muted)),
                notes(r),
              ],
            ),
          ),
          if (r.time.isNotEmpty || r.lead.isNotEmpty) ...[
            SizedBox(width: 8 * k),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (r.time.isNotEmpty)
                  Text(r.time, style: style(size: .92, strong: true)),
                if (r.lead.isNotEmpty)
                  Text(r.lead, style: style(size: .92, color: muted)),
              ],
            ),
          ],
        ],
      ),
    );

    List<Widget> words(PlanSheetRow r) => [
      Padding(
        padding: EdgeInsets.only(top: 10 * k, bottom: 2 * k),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${r.number}. ${r.title}',
                style: style(size: 1.12, strong: true, italic: r.empty),
              ),
              TextSpan(
                text:
                    '   ${[r.kind.toUpperCase(), if (r.time.isNotEmpty) r.time, if (r.lead.isNotEmpty) r.lead].join(' · ')}',
                style: style(size: .75, color: muted, spacing: .6),
              ),
            ],
          ),
        ),
      ),
      for (final (label, text) in r.slides)
        Padding(
          padding: EdgeInsets.only(top: 3 * k, left: 4 * k),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: style(size: .72, color: muted, spacing: .8),
              ),
              if (text.isNotEmpty) Text(text, style: style()),
            ],
          ),
        ),
      if (r.notes.isNotEmpty) notes(r),
      Padding(
        padding: EdgeInsets.only(top: 6 * k),
        child: const Divider(color: rule, thickness: .6, height: 1),
      ),
    ];

    final body = Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.only(bottom: 14 * k),
            margin: EdgeInsets.only(bottom: 8 * k),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: ink, width: 1.2)),
            ),
            child: Column(
              children: [
                if (sheet.banner && banner != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Image.memory(banner!, height: 54 * k),
                  )
                else if (sheet.banner && sheet.church.isNotEmpty)
                  Text(
                    sheet.church.toUpperCase(),
                    key: const ValueKey('print-paper-banner'),
                    style: style(
                      size: .8,
                      strong: true,
                      color: muted,
                      spacing: 2.4,
                    ),
                  ),
                SizedBox(height: 4 * k),
                Text(sheet.heading, style: style(size: 2.1, strong: true)),
                SizedBox(height: 2 * k),
                Text(sheet.date, style: style(color: muted)),
              ],
            ),
          ),
          if (sheet.rows.isEmpty)
            Text('The plan is empty.', style: style(italic: true)),
          for (final r in sheet.rows)
            if (options.words) ...words(r) else order(r),
        ],
      ),
    );
    return Semantics(
      label: 'Preview of the printed page',
      child: Material(
        key: const ValueKey('print-paper'),
        color: Colors.white,
        elevation: 3,
        borderRadius: BorderRadius.circular(2),
        child: LayoutBuilder(
          builder: (context, space) {
            final scale = space.maxWidth / pageWidth;
            return ClipRect(
              child: SizedBox(
                width: space.maxWidth,
                height: pageHeight * pages * scale,
                child: FittedBox(
                  fit: BoxFit.fitWidth,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: pageWidth,
                    height: pageHeight * pages,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: MediaQuery(
                            data: MediaQuery.of(
                              context,
                            ).copyWith(textScaler: TextScaler.noScaling),
                            // Clipped, never an overflow: the PDF decides
                            // where pages end.
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: body,
                            ),
                          ),
                        ),
                        for (var p = 1; p < pages; p++)
                          Positioned(
                            left: 0,
                            right: 0,
                            top: pageHeight * p,
                            child: const _PageBreak(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A dashed red line where one printed page ends and the next begins.
class _PageBreak extends StatelessWidget {
  const _PageBreak();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < 60; i++)
        Expanded(
          child: Container(
            height: 1.2,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            color: const Color(0xffe5484d),
          ),
        ),
    ],
  );
}
