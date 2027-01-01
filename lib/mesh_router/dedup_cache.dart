import 'dart:collection';

/// Bounded LRU deduplication cache (`seen_message_ids`) preventing duplicate
/// chat deliveries and Phase 2 multi-hop broadcast loops/storms.
class SeenMessageCache {
  final int maxEntries;
  final Duration ttlExpiry;
  final LinkedHashMap<String, DateTime> _seen = LinkedHashMap<String, DateTime>();

  SeenMessageCache({
    this.maxEntries = 1024,
    this.ttlExpiry = const Duration(minutes: 30),
  });

  int get length => _seen.length;

  /// Returns `true` if [msgIdHex] has NOT been seen recently (and records it).
  /// Returns `false` if [msgIdHex] is a duplicate.
  bool markIfNew(String msgIdHex, {DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final key = msgIdHex.toLowerCase();

    final existingAt = _seen[key];
    if (existingAt != null) {
      if (now.difference(existingAt) <= ttlExpiry) {
        // Refresh LRU recency order
        _seen.remove(key);
        _seen[key] = existingAt;
        return false;
      }
      _seen.remove(key);
    }

    _seen[key] = now;
    while (_seen.length > maxEntries) {
      _seen.remove(_seen.keys.first);
    }
    return true;
  }

  bool contains(String msgIdHex, {DateTime? nowOverride}) {
    final now = nowOverride ?? DateTime.now();
    final ts = _seen[msgIdHex.toLowerCase()];
    if (ts == null) return false;
    return now.difference(ts) <= ttlExpiry;
  }

  void clear() {
    _seen.clear();
  }
}
