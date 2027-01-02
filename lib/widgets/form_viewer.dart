import 'package:flutter/material.dart';

import '../models/match_title.dart';
import '../models/pit_scouting_entry.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/user_model.dart';
import '../screens/scouter_home_screen.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import 'entry_detail_dialog.dart';
import 'filled_form_page.dart';
import 'pit_scouting_form.dart';
import 'super_scouting_page.dart';

/// Opens a submitted form. A Leader sees it in the form's own layout, exactly
/// as it was filled in, and can edit it; everyone else gets the list of
/// answers. [canEdit]: false for a form of another team, which a Leader can
/// only read. Forms of V2.3 open for everyone with the questions they were
/// filled in with. [numbers]: the team's numbers on the page it is opened from,
/// for the averages beside the answers.
Future<void> openSubmittedForm(
  BuildContext context, {
  ScoutingEntry? match,
  SuperScoutingEntry? superEntry,
  PitScoutingEntry? pit,
  bool canEdit = true,
  TeamStandingSummary? numbers,
}) {
  final leader = AuthService.instance.currentUser?.role == UserRole.leader;
  final edit = leader && canEdit;
  if (match != null && match.form.isNotEmpty) {
    return FilledFormPage.openMatch(context, match,
        canEdit: edit, numbers: numbers);
  }
  if (superEntry != null && superEntry.form.isNotEmpty) {
    return FilledFormPage.openSuper(context, superEntry, canEdit: edit);
  }
  if (pit != null && pit.form.isNotEmpty) {
    return FilledFormPage.openPit(context, pit, canEdit: edit);
  }
  if (leader) {
    if (match != null) {
      return ScouterHomeScreen.openForm(context, match, canEdit: canEdit);
    }
    if (superEntry != null) {
      return SuperScoutingPage.openForm(context, superEntry, canEdit: canEdit);
    }
    return PitScoutingForm.openForm(context, pit!, canEdit: canEdit);
  }
  if (match != null) {
    return showEntryDetails(
      context,
      title:
          '${fullMatchTitle(match.matchLevel, match.matchSet, match.matchNum)}'
          ' • Team ${match.teamNum}',
      filledBy: match.scouterName,
      createdAt: match.createdAt,
      rows: match.detailRows(),
    );
  }
  if (superEntry != null) {
    return showEntryDetails(
      context,
      title: 'Super Scouting • Team ${superEntry.teamNum}',
      filledBy: superEntry.scouterName,
      createdAt: superEntry.createdAt,
      rows: superEntry.detailRows(),
    );
  }
  return showEntryDetails(
    context,
    title: 'Pit Scouting • Team ${pit!.teamNum}',
    filledBy: pit.scouterName,
    createdAt: pit.createdAt,
    rows: pit.detailRows(),
  );
}
