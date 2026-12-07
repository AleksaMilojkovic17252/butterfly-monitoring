import 'package:flutter/material.dart';

/// One kind of behaviour event: the server's code (`EventType`), the label on
/// the screens and the icon of its tile and map marker.
class FollowEventType {
  const FollowEventType(this.code, this.label, this.icon);
  final String code;
  final String label;
  final IconData icon;
}

/// The codes the follow screen has to treat differently from a plain event.
const restingEvent = 'resting';
const ovipositionEvent = 'oviposition';
const lostSightEvent = 'lost_sight';

/// The events the observer can record, in the order the sheet shows them.
const followEventTypes = [
  FollowEventType('landing', 'Land', Icons.flight_land),
  FollowEventType('feeding', 'Feed', Icons.local_florist),
  FollowEventType(restingEvent, 'Rest', Icons.pause_circle_outline),
  FollowEventType('territorial', 'Territorial', Icons.flag),
  FollowEventType(ovipositionEvent, 'Oviposit', Icons.egg_outlined),
  FollowEventType('road_crossing', 'Road crossing', Icons.add_road),
  FollowEventType(lostSightEvent, 'Lost sight', Icons.visibility_off),
];

/// What an event is called in a message ("Landing recorded"). Covers every
/// code the server has, also the two the phone only gets by pull.
String followEventName(String code) => switch (code) {
  'landing' => 'Landing',
  'feeding' => 'Feeding',
  'resting' => 'Resting',
  'territorial' => 'Territorial behaviour',
  'oviposition' => 'Oviposition',
  'road_crossing' => 'Road crossing',
  'habitat_change' => 'Habitat change',
  'lost_sight' => 'Lost sight',
  _ => 'Other',
};

/// The icon of an event's marker; a code with no tile gets a plain dot.
IconData followEventIcon(String code) {
  // Only the server makes these (T091), so there is no tile for them.
  if (code == 'habitat_change') return Icons.terrain;
  for (final type in followEventTypes) {
    if (type.code == code) return type.icon;
  }
  return Icons.circle;
}
