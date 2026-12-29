import 'package:flatmate_app/core/push/push_inbox.dart';

/// In-memory 알림함 store (no platform channels).
class MemoryPushInboxStore extends PushInboxStore {
  MemoryPushInboxStore([List<PushInboxEntry> entries = const []])
      : entries = [...entries];

  List<PushInboxEntry> entries;

  @override
  Future<List<PushInboxEntry>> load() async => [...entries];

  @override
  Future<void> save(List<PushInboxEntry> entries) async {
    this.entries = [...entries];
  }
}
