import '../data/booth_store.dart';
import '../domain/models.dart';

abstract interface class VideoStorage {
  Future<void> prepareEvent(BoothStore store, String eventId);

  Future<void> prepareSlots(
    BoothStore store,
    String eventId, {
    int count = 5,
  });

  Future<void> upload(
    BoothStore store,
    String jobId,
    void Function(double) onProgress,
  );
}
