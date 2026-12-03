import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile/core/config/shared_preferences_provider.dart';

/// The ids of the focal follows this phone is recording (T090), kept in
/// `SharedPreferences`. Only a follow in this list can be the open follow,
/// because pull brings back rows that look open and must not be recorded here:
/// the user's own follow that another phone is still recording, and one that
/// ended here but whose end the server never got (a locked visit, a discarded
/// change), so it comes back without `ended_at`. An id is added at the start
/// and removed when the follow has ended.
class PhoneFollows extends Notifier<List<String>> {
  static const _key = 'focal_follows_started_here';

  @override
  List<String> build() {
    return ref.read(sharedPreferencesProvider).getStringList(_key) ?? const [];
  }

  /// The ids as they are now, for the repository.
  List<String> get ids => state;

  /// Remembers that follow [id] is recorded on this phone.
  Future<void> add(String id) => _save([...state, id]);

  /// Forgets follow [id]: it has ended, so it is never resumed again.
  Future<void> remove(String id) => _save([
    for (final other in state)
      if (other != id) other,
  ]);

  Future<void> _save(List<String> ids) async {
    state = ids;
    await ref.read(sharedPreferencesProvider).setStringList(_key, ids);
  }
}

final phoneFollowsProvider = NotifierProvider<PhoneFollows, List<String>>(
  PhoneFollows.new,
);
