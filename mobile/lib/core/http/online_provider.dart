import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the phone has any network connection, live (T085). A connection does
/// not promise that the server can be reached. Not `autoDispose`: a widget that
/// is built again, after scrolling back to it, gets the answer at once.
final onlineProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  // The stream below only reports changes, so ask for the state now first.
  yield _isOnline(await connectivity.checkConnectivity());
  yield* connectivity.onConnectivityChanged.map(_isOnline);
});

/// The same test as `StationRepository.latest` and the sync triggers.
bool _isOnline(List<ConnectivityResult> connections) =>
    !connections.every((c) => c == ConnectivityResult.none);
