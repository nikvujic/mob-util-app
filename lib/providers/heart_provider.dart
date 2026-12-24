import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/data/app_storage.dart';
import 'package:the_app/models/heart.dart';

/// Blood pressure and pulse measurements, saved to `heart.json`. One is
/// saved as it's edited (upserted); the book keeps them newest first.
class HeartNotifier extends StateNotifier<HeartBook> {
  HeartNotifier(AppStorage storage) : super(storage.initialHeart) {
    addListener(storage.saveHeart, fireImmediately: false);
  }

  /// [reading] as it is now: added if new, else replaced.
  void save(HeartReading reading) => state = HeartBook([
        for (final r in state.readings)
          if (r.id != reading.id) r,
        reading,
      ]);

  void delete(String id) => state = HeartBook([
        for (final r in state.readings)
          if (r.id != id) r,
      ]);

  void replaceAll(HeartBook book) => state = book;
}

final heartProvider = StateNotifierProvider<HeartNotifier, HeartBook>(
  (ref) => HeartNotifier(ref.watch(appStorageProvider)),
);
