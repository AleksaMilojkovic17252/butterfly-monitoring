import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The local notification of a survey-condition alert (T115), for a visit that
/// goes on while the app is in the background. Tapping it opens the app, which
/// is what Android does without further code.
///
/// The notification permission is asked for when a visit starts (T037). Without
/// it nothing is shown.
class ConditionNotification {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// One id, so a new alert replaces the one before it.
  static const _id = 115;

  /// Shows [title] and [text]. Never throws: a missed notification must not
  /// disturb the visit, and the banner in the app shows the alert too.
  Future<void> show({required String title, required String text}) async {
    try {
      await _initialize();
      await _plugin.show(
        id: _id,
        title: title,
        body: text,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'survey_conditions',
            'Survey conditions',
            channelDescription:
                'A station near the transect reports a change during a visit',
            // High: it pops up and makes a sound.
            importance: Importance.high,
            priority: Priority.high,
            // Shows every line of the reasons.
            styleInformation: BigTextStyleInformation(text),
          ),
        ),
      );
    } catch (error) {
      debugPrint('Could not show the survey-condition notification: $error');
    }
  }

  /// Takes the notification away when it no longer applies, also one an earlier
  /// run of the app left. Does nothing when there is none. Never throws.
  Future<void> cancel() async {
    try {
      await _initialize();
      await _plugin.cancel(id: _id);
    } catch (error) {
      debugPrint('Could not remove the survey-condition notification: $error');
    }
  }

  /// Sets the plugin up, once.
  Future<void> _initialize() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        // `res/drawable/ic_notification.xml`.
        android: AndroidInitializationSettings('ic_notification'),
      ),
    );
    _ready = true;
  }
}

final conditionNotificationProvider = Provider<ConditionNotification>(
  (ref) => ConditionNotification(),
);
