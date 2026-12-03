import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/db/app_database.dart';

/// Where "Focal follow" on project home and "Follow" on the active visit lead
/// (T090): the follow already running ([open]), in whichever project it is,
/// else the set-up screen of [projectId], for the visit [visitId] when there
/// is one.
void openFollow(
  BuildContext context, {
  required FocalFollowSession? open,
  required String projectId,
  required String? visitId,
}) {
  if (open != null) {
    context.push('/projects/${open.projectId}/follows/${open.id}');
    return;
  }
  final query = visitId == null ? '' : '?visit=$visitId';
  context.push('/projects/$projectId/follows/new$query');
}
