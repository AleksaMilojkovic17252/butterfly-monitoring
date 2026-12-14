import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/db/app_database.dart';
import 'package:mobile/core/geo/polygon_math.dart';
import 'package:mobile/core/validation/observation_values.dart';
import 'package:mobile/core/validation/plant_values.dart';
import 'package:mobile/features/focal_follow/domain/follow_stats.dart';
import 'package:mobile/features/map/ui/widgets/map_feature_dialog.dart';
import 'package:mobile/features/map/ui/widgets/station_popup_dialog.dart';
import 'package:mobile/features/observations/domain/behaviour_json.dart';
import 'package:mobile/features/observations/domain/photo_preview.dart';
import 'package:mobile/features/observations/ui/widgets/photo_viewer.dart';
import 'package:mobile/features/resources/domain/captured_geometry.dart';
import 'package:mobile/features/stations/domain/live_station_controller.dart';
import 'package:mobile/features/transects/domain/geo_line.dart';
import 'package:mobile/features/transects/domain/section_with_habitat.dart';
import 'package:mobile/features/visits/domain/local_time.dart';
import 'package:mobile/features/visits/domain/visit_status.dart';
import 'package:mobile/features/visits/domain/walking_time.dart';

/// The popups of the project map (T059), one function per kind of feature.
/// Each shows a [MapFeatureDialog], a sensor station its own
/// [StationPopupDialog] (T080). Open closes the dialog and then pushes the
/// feature's screen, so Back returns to the map with its camera and filters
/// as they were.

/// Opens [path] from a popup: first closes the dialog, then pushes the screen.
/// [context] is the map's, not the dialog's.
void _openFrom(BuildContext context, BuildContext dialogContext, String path) {
  Navigator.of(dialogContext).pop();
  context.push(path);
}

/// Shows the popup. A null [path] gives a popup without an Open button. With
/// [viewPhotos] a tap on a photo opens it full screen, read-only.
Future<void> _showPopup(
  BuildContext context,
  String title,
  List<(String, String)> lines,
  String? path, {
  Photo? photo,
  List<Photo> morePhotos = const [],
  bool viewPhotos = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => MapFeatureDialog(
      title: title,
      lines: lines,
      onOpen: path == null
          ? null
          : () => _openFrom(context, dialogContext, path),
      photo: photo,
      morePhotos: morePhotos,
      onPhotoTap: viewPhotos
          ? (tapped) => showPhotoViewer(dialogContext, tapped, canEdit: false)
          : null,
    ),
  );
}

/// An observation: its photo if it has one (the file, or from another phone
/// the server's thumbnail, T107), species and count, when, life stage,
/// behaviour and section. [taxon] and [sectionCode] are null
/// when not known on this phone, [photo] when it has none. Opens the
/// observation detail (T106).
Future<void> showObservationPopup(
  BuildContext context, {
  required ButterflyObservation observation,
  required Taxon? taxon,
  required String? sectionCode,
  required Photo? photo,
}) {
  final behaviours = [
    for (final value in behaviourValuesFromJson(observation.behaviour))
      observationValueLabel(value),
  ];
  return _showPopup(
    context,
    '${taxon?.scientificName ?? 'Butterfly'} × ${observation.count}',
    [
      ('Seen', formatLocalDateTime(observation.observedAt)),
      ('Life stage', observationValueLabel(observation.lifeStage)),
      ('Behaviour', behaviours.isEmpty ? '–' : behaviours.join(', ')),
      if (sectionCode != null) ('Section', sectionCode),
    ],
    '/projects/${observation.projectId}/observations/${observation.id}',
    photo: photo,
  );
}

/// Another member's observation (T112): its photos (T118), species and count,
/// when, and who recorded it. Read-only: no Open, because there is no editable
/// detail for it, so a tap on a photo opens it full screen from here. The main
/// one of [photos] is shown large and the others small; the images come from
/// the server when the popup shows them. The name is "Another researcher" when
/// the phone does not know it.
Future<void> showOtherObservationPopup(
  BuildContext context, {
  required ButterflyObservation observation,
  required Taxon? taxon,
  required List<Photo> photos,
}) {
  final name = observation.recordedByName;
  final mainPhoto = mainPhotoOf(photos);
  return _showPopup(
    context,
    '${taxon?.scientificName ?? 'Butterfly'} × ${observation.count}',
    [
      ('Seen', formatLocalDateTime(observation.observedAt)),
      (
        'Recorded by',
        name != null && name.isNotEmpty ? name : 'Another researcher',
      ),
    ],
    null,
    photo: mainPhoto,
    morePhotos: [
      for (final photo in photos)
        if (photo.id != mainPhoto?.id) photo,
    ],
    viewPhotos: true,
  );
}

/// A transect: code, name and length. Opens the transect detail.
Future<void> showTransectPopup(BuildContext context, Transect transect) {
  return _showPopup(context, '${transect.code} · ${transect.name}', [
    ('Length', formatDistance(transect.lengthM)),
  ], '/projects/${transect.projectId}/transects/${transect.id}');
}

/// A section: its code, transect and habitat. A section has no screen of its
/// own, so Open goes to the transect detail.
Future<void> showSectionPopup(
  BuildContext context, {
  required SectionWithHabitat entry,
  required Transect transect,
}) {
  return _showPopup(
    context,
    'Section ${entry.section.sectionCode} · ${transect.code}',
    [('Habitat', entry.habitatName ?? '–')],
    '/projects/${transect.projectId}/transects/${transect.id}',
  );
}

/// A visit's route: transect, when it started and its status. Opens the
/// visit like the transect detail does: a visit in progress in the active
/// visit screen, any other in the read-only detail.
Future<void> showRoutePopup(
  BuildContext context, {
  required SurveyVisit visit,
  required Transect? transect,
}) {
  final path = visit.status == 'in_progress'
      ? '/projects/${visit.projectId}/visits/${visit.id}'
      : '/projects/${visit.projectId}/transects/${visit.transectId}'
            '/visits/${visit.id}';
  return _showPopup(context, 'Visit route · ${transect?.code ?? '?'}', [
    ('Started', formatLocalDateTime(visit.startedAt ?? visit.createdAt)),
    ('Status', visitStatusLabel(visit.status)),
  ], path);
}

/// A plant record (T052): its photo if it has one, species (or "Unidentified
/// plant"), relation to butterflies, when, and the area of a patch. [plantName]
/// is null for an unidentified plant or one not known on this phone, [photo]
/// when it has none. Opens the plant record's form.
Future<void> showPlantPopup(
  BuildContext context, {
  required PlantResourceObservation record,
  required String? plantName,
  required Photo? photo,
}) {
  final area = record.patchAreaM2;
  return _showPopup(
    context,
    plantName ?? 'Unidentified plant',
    [
      ('Relation', plantValueLabel(record.resourceType)),
      ('Seen', formatLocalDateTime(record.observedAt)),
      if (area != null) ('Area', formatArea(area)),
    ],
    '/projects/${record.projectId}/plants/${record.id}',
    photo: photo,
  );
}

/// A habitat feature (T054): its habitat type, when it was seen, the
/// management type when one is set, and the area of a polygon or the length of
/// a line. The server computes no area for habitat features, so the figure is
/// worked out here from the stored points. [habitatName] and [managementName]
/// are null when not known on this phone. Opens the habitat feature's form.
Future<void> showHabitatPopup(
  BuildContext context, {
  required HabitatFeature record,
  required String? habitatName,
  required String? managementName,
}) {
  final shape = CapturedGeometry.fromGeoJson(record.geometryGeojson);
  return _showPopup(context, habitatName ?? 'Habitat feature', [
    ('Seen', formatLocalDateTime(record.observedAt)),
    if (managementName != null) ('Management', managementName),
    if (shape != null && shape.mode == GeometryMode.polygon)
      ('Area', formatArea(shape.areaM2)),
    if (shape != null && shape.mode == GeometryMode.line)
      ('Length', formatLength(shape.lengthM)),
  ], '/projects/${record.projectId}/habitats/${record.id}');
}

/// A focal follow (T094): species, the observer's label, when it started and
/// how long it lasted. [taxon] is null when not known on this phone. Opens the
/// follow's summary.
Future<void> showFollowPopup(
  BuildContext context, {
  required FocalFollowSession session,
  required Taxon? taxon,
}) {
  final label = session.individualLabel.trim();
  return _showPopup(
    context,
    'Focal follow · ${taxon?.scientificName ?? 'Butterfly'}',
    [
      if (label.isNotEmpty) ('Label', label),
      ('Started', formatLocalDateTime(session.startedAt)),
      (
        'Duration',
        formatWalkingTime(followDuration(session, DateTime.now().toUtc())),
      ),
    ],
    '/projects/${session.projectId}/follows/${session.id}',
  );
}

/// A sensor station (T080): what it is and its latest values from the server.
/// [habitatName] is null when the station has no habitat type on this phone,
/// [transectCodes] are the transects it serves. No Open: a station has no
/// screen of its own.
///
/// [live] is told while the popup is open, so the values update as they are
/// measured (T115; not during a visit, which follows its own station).
Future<void> showStationPopup(
  BuildContext context, {
  required LiveStationController live,
  required SensorStationLink station,
  required String? habitatName,
  required List<String> transectCodes,
}) async {
  live.openPopupStation(station.id);
  await showDialog<void>(
    context: context,
    builder: (_) => StationPopupDialog(
      station: station,
      habitatName: habitatName,
      transectCodes: transectCodes,
    ),
  );
  live.closePopupStation();
}
