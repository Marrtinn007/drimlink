import 'dart:math' as math;

import '../mesh_router/dedup_cache.dart';

class SimConcertNode {
  final int id;
  final double xMeters;
  final double yMeters;
  final bool hasDrimLink;
  final SeenMessageCache dedupCache = SeenMessageCache(maxEntries: 256);

  SimConcertNode({
    required this.id,
    required this.xMeters,
    required this.yMeters,
    required this.hasDrimLink,
  });

  double distanceTo(SimConcertNode other) {
    final dx = xMeters - other.xMeters;
    final dy = yMeters - other.yMeters;
    return math.sqrt(dx * dx + dy * dy);
  }
}

class SimHopEdge {
  final int fromId;
  final int toId;
  final int hopNumber;

  const SimHopEdge({
    required this.fromId,
    required this.toId,
    required this.hopNumber,
  });
}

class CrowdSimResult {
  final bool delivered;
  final int senderId;
  final int recipientId;
  final List<int> winningPath;
  final List<SimHopEdge> allTransmissions;
  final Set<int> reachedNodeIds;
  final int totalBleWrites;
  final int duplicatesSuppressed;
  final int estimatedLatencyMs;
  final double straightLineMeters;

  const CrowdSimResult({
    required this.delivered,
    required this.senderId,
    required this.recipientId,
    required this.winningPath,
    required this.allTransmissions,
    required this.reachedNodeIds,
    required this.totalBleWrites,
    required this.duplicatesSuppressed,
    required this.estimatedLatencyMs,
    required this.straightLineMeters,
  });

  int get hopCount => winningPath.length <= 1 ? 0 : winningPath.length - 1;
}

/// High-density 120m x 80m Festival Arena BLE Mesh Simulator.
/// Models 2.4 GHz human-crowd attenuation, app adoption percentage, RF packet loss,
/// TTL hop limits, and DrimLink's real `SeenMessageCache` broadcast storm suppression.
class CrowdMeshSimulator {
  static const double arenaWidthMeters = 120.0;
  static const double arenaHeightMeters = 80.0;

  final math.Random _rng;

  CrowdMeshSimulator({int? seed}) : _rng = math.Random(seed);

  /// Generates a realistic festival crowd layout (denser near Main Stage at left/top,
  /// sparser near rear food/exit gates).
  List<SimConcertNode> generateFestivalCrowd({
    required int totalPeople,
    required double drimAdoptionFraction,
  }) {
    final clampedAdoption = drimAdoptionFraction.clamp(0.05, 1.0);
    final nodes = <SimConcertNode>[];

    // Pin Node 0 (You - Front Left Stage) and Node 1 (Friend - Rear Right Sound/Exit)
    nodes.add(
      SimConcertNode(
        id: 0,
        xMeters: 10,
        yMeters: 22,
        hasDrimLink: true,
      ),
    );
    nodes.add(
      SimConcertNode(
        id: 1,
        xMeters: arenaWidthMeters - 12,
        yMeters: arenaHeightMeters - 16,
        hasDrimLink: true,
      ),
    );

    for (var i = 2; i < totalPeople; i++) {
      // Slight stage-ward density bias + full-arena coverage
      final u = _rng.nextDouble();
      final x = 6 + math.pow(u, 0.86) * (arenaWidthMeters - 12);
      final y = 6 + _rng.nextDouble() * (arenaHeightMeters - 12);
      final hasApp = _rng.nextDouble() < clampedAdoption;
      nodes.add(
        SimConcertNode(
          id: i,
          xMeters: x.toDouble(),
          yMeters: y.toDouble(),
          hasDrimLink: hasApp,
        ),
      );
    }
    return nodes;
  }

  /// Simulates sending an encrypted MeshPacket from [senderId] to [recipientId]
  /// across the crowd using BFS wave hops with TTL, RF packet drop, and `SeenMessageCache`.
  CrowdSimResult simulatePacketWave({
    required List<SimConcertNode> nodes,
    int senderId = 0,
    int recipientId = 1,
    double bleRangeMeters = 24.0,
    int maxTtl = 6,
    double rfPacketLossRate = 0.12,
    String msgIdHex = 'f00dcafe12345678',
  }) {
    final byId = {for (final n in nodes) n.id: n};
    final sender = byId[senderId]!;
    final recipient = byId[recipientId]!;

    sender.dedupCache.markIfNew(msgIdHex);

    final parentOf = <int, int>{};
    final reached = <int>{senderId};
    final edges = <SimHopEdge>[];
    var frontier = <int>[senderId];

    var totalWrites = 0;
    var suppressedDups = 0;
    var deliveredAtHop = -1;

    for (var hop = 1; hop <= maxTtl && frontier.isNotEmpty; hop++) {
      final nextFrontier = <int>[];

      for (final currentId in frontier) {
        final currentNode = byId[currentId]!;
        if (!currentNode.hasDrimLink) continue;

        // Destination consumes 1-to-1 packet and does not need to re-flood
        if (currentId == recipientId) continue;

        for (final neighbor in nodes) {
          if (neighbor.id == currentId) continue;
          // Crucial reality check: phones WITHOUT DrimLink cannot act as BLE mesh relays!
          if (!neighbor.hasDrimLink) continue;
          if (currentNode.distanceTo(neighbor) > bleRangeMeters) continue;

          totalWrites++;

          // Simulate 2.4 GHz crowd body-absorption / RF collision drop
          if (_rng.nextDouble() < rfPacketLossRate) {
            continue;
          }

          // Receiver checks DrimLink's actual SeenMessageCache
          final isNew = neighbor.dedupCache.markIfNew(msgIdHex);
          if (!isNew) {
            suppressedDups++;
            continue;
          }

          edges.add(
            SimHopEdge(
              fromId: currentId,
              toId: neighbor.id,
              hopNumber: hop,
            ),
          );
          parentOf[neighbor.id] = currentId;
          reached.add(neighbor.id);

          if (neighbor.id == recipientId && deliveredAtHop < 0) {
            deliveredAtHop = hop;
          }
          nextFrontier.add(neighbor.id);
        }
      }

      if (deliveredAtHop > 0) {
        break;
      }
      frontier = nextFrontier;
    }

    final winningPath = <int>[];
    if (reached.contains(recipientId)) {
      var cur = recipientId;
      while (true) {
        winningPath.add(cur);
        if (cur == senderId) break;
        final p = parentOf[cur];
        if (p == null) break;
        cur = p;
      }
    }
    final orderedPath = winningPath.reversed.toList();
    final hops = orderedPath.length <= 1 ? 0 : orderedPath.length - 1;

    // ~45ms GATT write + ~110ms average anti-collision jitter per relay hop
    final latencyMs = hops == 0 ? 0 : (45 + (hops - 1) * 145);

    return CrowdSimResult(
      delivered: orderedPath.length >= 2,
      senderId: senderId,
      recipientId: recipientId,
      winningPath: orderedPath,
      allTransmissions: edges,
      reachedNodeIds: reached,
      totalBleWrites: totalWrites,
      duplicatesSuppressed: suppressedDups,
      estimatedLatencyMs: latencyMs,
      straightLineMeters: sender.distanceTo(recipient),
    );
  }
}
