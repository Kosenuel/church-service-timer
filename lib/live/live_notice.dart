import 'package:church_service_timer/live/desktop_live.dart';
import 'package:church_service_timer/main.dart';
import 'package:church_service_timer/screens/notice_bar.dart';
import 'package:flutter/material.dart';

/// The Notice bar under the stage picture on Live: the same bar as in the
/// "On the screens now" pane on the Slides page, one row until opened.
extension LiveNotice on HomeState {
  List<Widget> liveNoticeBar() => c.ready
      ? [
          // A desktop layout that fills the window has no room to spare.
          SizedBox(height: liveFillsWindow ? 6 : 10),
          NoticeBar(
            controller: c,
            enabled: !controlsLocked && c.pairing.localControl && !c.corrupt,
          ),
        ]
      : const [];
}
