import 'dart:async';
import 'dart:typed_data';

import 'package:drimlink/ble_transport/ble_transport_service.dart';
import 'package:drimlink/identity_crypto/crypto_service.dart';
import 'package:drimlink/identity_crypto/identity_models.dart';
import 'package:drimlink/identity_crypto/key_storage.dart';
import 'package:drimlink/ui_storage/controller/drim_controller.dart';
import 'package:drimlink/ui_storage/storage/drim_database.dart';
import 'package:drimlink/ui_storage/storage/models.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Three real DrimLink controllers, each with its own database, talking over a pretend
/// radio. Run: flutter run -d web-server -t lib/mesh_check.dart (from tool/preview).
/// Results are printed to the browser console and shown on the page.
final _log = ValueNotifier<String>('running…');

class _Air {
  final Map<String, _Radio> radios = {};

  /// Pairs in range, as "a|b" in both directions.
  final Set<String> links = {};

  void link(_Phone a, _Phone b, {bool on = true}) {
    for (final pair in ['${a.id}|${b.id}', '${b.id}|${a.id}']) {
      on ? links.add(pair) : links.remove(pair);
    }
    a.radio.announce();
    b.radio.announce();
  }
}

class _Radio extends BleTransportService {
  final _Air air;
  String me = '';
  final _nearby = StreamController<List<NearbyBlePeer>>.broadcast();
  final _packets = StreamController<Uint8List>.broadcast();

  _Radio(this.air);

  void announce() => _nearby.add(currentNearbyPeers);

  @override
  Stream<List<NearbyBlePeer>> get nearbyPeersStream => _nearby.stream;
  @override
  Stream<Uint8List> get incomingPacketsStream => _packets.stream;
  @override
  List<NearbyBlePeer> get currentNearbyPeers => [
        for (final id in air.radios.keys)
          if (isUserNearby(id))
            NearbyBlePeer(
              peripheralId: id,
              userId: id,
              advName: id,
              rssi: -50,
              lastSeenAt: DateTime.now(),
            ),
      ];
  @override
  bool get hasAnyNearbyPeers => currentNearbyPeers.isNotEmpty;
  @override
  bool isUserNearby(String userId) =>
      isRunning &&
      (air.radios[userId.toLowerCase()]?.isRunning ?? false) &&
      air.links.contains('$me|${userId.toLowerCase()}');
  bool _on = false;
  @override
  bool get isRunning => _on;
  void _switch(bool on) {
    _on = on;
    for (final r in air.radios.values) {
      r.announce();
    }
  }

  @override
  Future<void> start({
    required String localUserId,
    bool inBackground = false,
  }) async =>
      _switch(true);
  @override
  Future<void> stop() async => _switch(false);
  @override
  Future<void> syncConnectedPeers() async {}
  @override
  Future<void> refreshDiscovery() async {}

  @override
  Future<void> sendDirectPacket({
    required String targetUserId,
    required Uint8List packetBytes,
    bool urgent = false,
  }) async {
    if (!isUserNearby(targetUserId)) throw StateError('out of range');
    air.radios[targetUserId.toLowerCase()]!._packets.add(packetBytes);
  }

  @override
  Future<int> broadcastPacket({
    required Uint8List packetBytes,
    Set<String> excludeUserIds = const {},
    bool urgent = false,
  }) async {
    final targets = currentNearbyPeers
        .map((p) => p.userId!)
        .where((id) => !excludeUserIds.contains(id))
        .toList();
    for (final id in targets) {
      air.radios[id]!._packets.add(packetBytes);
    }
    return targets.length;
  }
}

class _Phone {
  final DrimController controller;
  final _Radio radio;

  _Phone(this.controller, this.radio);

  String get id => controller.identity!.userId;

  static Future<_Phone> create(String name, _Air air) async {
    await databaseFactory.setDatabasesPath('/check_$name');
    await deleteDatabase('/check_$name/drimlink_offline_v1.db');
    final radio = _Radio(air);
    final controller = DrimController(
      cryptoService: CryptoService(keyStorage: InMemoryKeyStorage()),
      bleTransport: radio,
    );
    await controller.bootstrap();
    await controller.completeOnboarding(name);
    radio.me = controller.identity!.userId;
    air.radios[radio.me] = radio;
    await controller.completePermissionsSetup();
    return _Phone(controller, radio);
  }

  List<ChatMessage> group(String gid) => controller.messagesForGroup(gid);
  bool has(String gid, String text) => group(gid).any((m) => m.body == text);
}

Future<void> _until(String what, bool Function() ok, {int seconds = 40}) async {
  final deadline = DateTime.now().add(Duration(seconds: seconds));
  while (!ok()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('FAILED: $what');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  _say('ok: $what');
}

void _say(String line) {
  // ignore: avoid_print
  print('CHECK $line');
  _log.value = '${_log.value}\n$line';
}

/// Chats stored openly by an older version stay readable and become encrypted.
Future<void> _checkOldDatabase() async {
  await databaseFactory.setDatabasesPath('/check_old');
  await deleteDatabase('/check_old/drimlink_offline_v1.db');
  final db = DrimDatabase();
  await db.initialize();
  final photo = Uint8List.fromList(List.generate(5000, (i) => i % 251));
  final groupKey = Uint8List.fromList(List.filled(32, 9));
  await db.upsertPeer(
      userId: 'aa', nickname: 'Old friend', publicKeyBytes: Uint8List(32));
  await db.upsertGroup(groupId: 'bb', name: 'Old', secretKeyBytes: groupKey);
  await db.insertMessage(ChatMessage(
    msgId: '01',
    conversationId: 'aa',
    isOutgoing: true,
    kind: RichMessageKind.image,
    body: 'เก่า',
    imageBytes: photo,
    createdAt: DateTime(2026),
    status: ChatMessageStatus.read,
  ));
  final raw = await openDatabase('/check_old/drimlink_offline_v1.db');
  if (!'${await raw.query('messages')}'.contains('เก่า')) {
    throw StateError('FAILED: expected an open message to start with');
  }

  final me = List.filled(32, 1), restored = List.filled(32, 2);
  Future<void> expectReadable(DrimDatabase d, String what) async {
    final m = (await d.getMessagesForConversation('aa', isGroup: false)).single;
    final ok = m.body == 'เก่า' &&
        ByteCodec.toHex(m.imageBytes!) == ByteCodec.toHex(photo) &&
        ByteCodec.toHex((await d.getGroupSecretKey('bb'))!) ==
            ByteCodec.toHex(groupKey) &&
        (await d.getPeersWithLatestMessage()).single.lastMessagePreview ==
            '[รูปภาพ] เก่า';
    if (!ok) throw StateError('FAILED: $what');
    _say('ok: $what');
  }

  await db.unlock(me);
  await expectReadable(db, 'old chats stay readable');
  final row = (await raw.query('messages')).single;
  final storedKey = (await raw.query('groups')).single['secret_key'] as List<int>;
  if (row['body'] == 'เก่า' ||
      (row['image_bytes'] as List).length == photo.length ||
      storedKey.length == 32) {
    throw StateError('FAILED: old chats still stored openly');
  }

  Future<DrimDatabase> reopen(List<int> key) async {
    final d = DrimDatabase();
    await d.initialize();
    await d.unlock(key);
    return d;
  }

  await expectReadable(await reopen(me), 'and after a restart');
  await db.allowIdentityKey(restored);
  await expectReadable(await reopen(restored), 'and after restoring a backup');
  final stranger = await reopen(List.filled(32, 3));
  final seen = await stranger.getMessagesForConversation('aa', isGroup: false);
  if (seen.single.body.isNotEmpty || seen.single.imageBytes != null) {
    throw StateError('FAILED: readable with a wrong key');
  }
  await expectReadable(await reopen(me), 'and a wrong key does no harm');
}

Future<void> _run() async {
  await _checkOldDatabase();
  final air = _Air();
  final alice = await _Phone.create('Alice', air);
  final bob = await _Phone.create('Bob', air);
  final cat = await _Phone.create('Cat', air);

  // Alice and Bob are friends; Cat only shares a group with them.
  await alice.controller.processScannedQr(bob.controller.identity!.toQrInviteUri());
  await bob.controller.processScannedQr(alice.controller.identity!.toQrInviteUri());

  final room = await alice.controller.createGroupRoom('Squad');
  final gid = room.groupId;
  GroupRoom roomOf(_Phone p) => p.controller.findGroup(gid)!;
  air.link(alice, bob);
  air.link(alice, cat);
  air.link(bob, cat);
  for (final p in [bob, cat]) {
    await p.controller.processScannedQr(roomOf(alice).toQrInvite().toQrInviteUri());
  }
  for (final p in [alice, bob, cat]) {
    await p.controller.openConversation(gid, isGroup: true);
  }
  await _until('everyone knows the two other members and their keys', () {
    return [alice, bob, cat].every((p) {
      final others =
          p.controller.membersForGroup(gid).where((m) => m.userId != p.id);
      return others.length == 2 && others.every((m) => m.publicKeyBytes != null);
    });
  });

  // 1. Cat is away while Alice writes; Bob is near.
  air.link(alice, cat, on: false);
  air.link(bob, cat, on: false);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  await alice.controller.sendToGroup(group: roomOf(alice), text: 'first');
  await _until('near member gets the group message', () => bob.has(gid, 'first'));
  ChatMessage first() => alice.group(gid).firstWhere((m) => m.body == 'first');
  await _until('sender sees 1 of 2 reached, not delivered', () {
    final reach = alice.controller.groupReachFor(gid, first().msgId);
    return reach.reached == 1 &&
        reach.total == 2 &&
        first().status == ChatMessageStatus.sent;
  });
  if (cat.has(gid, 'first')) throw StateError('FAILED: Cat was out of range');
  air.link(alice, cat);
  await _until('late member still gets it', () => cat.has(gid, 'first'));
  await _until('sender then sees it delivered',
      () => first().status == ChatMessageStatus.delivered);
  if (cat.group(gid).where((m) => m.body == 'first').length != 1) {
    throw StateError('FAILED: duplicate message');
  }

  // 2. A 1-to-1 message and its receipt both travel through Cat.
  air.link(alice, bob, on: false);
  await alice.controller.openConversation(bob.id, isGroup: false);
  await alice.controller.sendToPeer(
    peer: alice.controller.findContact(bob.id)!,
    text: 'via cat',
  );
  ChatMessage direct() => alice.controller
      .messagesForPeer(bob.id)
      .firstWhere((m) => m.body == 'via cat');
  await Future<void>.delayed(const Duration(milliseconds: 600));
  air.link(alice, cat, on: false);
  air.link(bob, cat);
  await _until('friend gets the carried message', () {
    return bob.controller.contacts.first.lastMessagePreview == 'via cat';
  });
  if (direct().status == ChatMessageStatus.delivered) {
    throw StateError('FAILED: receipt cannot have arrived yet');
  }
  await Future<void>.delayed(const Duration(seconds: 4));
  air.link(bob, cat, on: false);
  air.link(alice, cat);
  await _until('receipt is carried back without meeting the friend',
      () => direct().status == ChatMessageStatus.delivered);

  // 3. Alice removes Cat while Bob is away; Bob gets the new key later.
  final oldKey = roomOf(alice).secretKeyBytes;
  final mustRescan = await alice.controller.removeGroupMember(gid, cat.id);
  if (mustRescan.isNotEmpty) throw StateError('FAILED: $mustRescan');
  await _until('removed member loses the group',
      () => cat.controller.findGroup(gid) == null);
  await alice.controller.sendToGroup(group: roomOf(alice), text: 'without cat');
  air.link(alice, bob);
  await _until('remaining member receives the new key', () {
    final key = roomOf(bob).secretKeyBytes;
    return ByteCodec.toHex(key) == ByteCodec.toHex(roomOf(alice).secretKeyBytes) &&
        ByteCodec.toHex(key) != ByteCodec.toHex(oldKey);
  });
  await _until('and reads what was sent after the removal',
      () => bob.has(gid, 'without cat'));
  if (bob.controller.membersForGroup(gid).any((m) => m.userId == cat.id)) {
    throw StateError('FAILED: Cat still listed');
  }

  // 4. SOS and its answer.
  await alice.controller.sendToGroup(
    group: roomOf(alice),
    kind: RichMessageKind.sos,
    spotLabel: 'Gate 2',
  );
  await _until('SOS arrives',
      () => bob.group(gid).any((m) => m.kind == RichMessageKind.sos));
  final sos = bob.group(gid).firstWhere((m) => m.kind == RichMessageKind.sos);
  await bob.controller
      .sendToGroup(group: roomOf(bob), text: 'ack', replyToMsgId: sos.msgId);
  await _until(
      'sender sees who answered',
      () => alice.group(gid).any(
          (m) => m.replyToMsgId == sos.msgId && m.senderName == 'Bob'));

  // 5. Field test numbers.
  await alice.controller.startFieldTest();
  await alice.controller.sendToGroup(group: roomOf(alice), text: 'measured');
  await Future<void>.delayed(const Duration(seconds: 4));
  final result = (await alice.controller.readFieldTest())!.stats;
  if (result.sent != 1 || result.delivered != 1 || result.medianDelay == null) {
    throw StateError('FAILED: field test ${result.sent}/${result.delivered}');
  }
  _say('ok: field test counts it');

  // 6. With background receive off, messages wait until the app is opened.
  await bob.controller.setBackgroundReceive(false);
  await bob.controller.onAppHidden();
  if (bob.radio.isRunning) throw StateError('FAILED: radio on in background');
  await alice.controller.sendToGroup(group: roomOf(alice), text: 'while closed');
  await Future<void>.delayed(const Duration(seconds: 4));
  if (bob.has(gid, 'while closed')) {
    throw StateError('FAILED: received while closed');
  }
  _say('ok: nothing is received while the app is closed');
  await bob.controller.onAppResumed();
  await _until('it arrives when the app is opened again',
      () => bob.has(gid, 'while closed'));
  await bob.controller.setBackgroundReceive(true);
  await bob.controller.onAppHidden();
  if (!bob.radio.isRunning) throw StateError('FAILED: background receive ignored');
  await alice.controller.sendToGroup(group: roomOf(alice), text: 'locked');
  await _until('received with the screen locked', () => bob.has(gid, 'locked'));
  await bob.controller.onAppResumed();

  // 7. Disbanding reaches a member who was away.
  air.link(alice, bob, on: false);
  await alice.controller.disbandGroup(gid);
  final aliceDb = await openDatabase('/check_Alice/drimlink_offline_v1.db');
  if ((await aliceDb.query('group_key_notices')).isEmpty) {
    throw StateError('FAILED: no notice queued');
  }
  air.link(alice, bob);
  await _until('a member who was away learns the group is gone',
      () => bob.controller.findGroup(gid) == null);
  await Future<void>.delayed(const Duration(seconds: 2));
  if ((await aliceDb.query('group_key_notices',
          where: 'user_id = ?', whereArgs: [bob.id]))
      .isNotEmpty) {
    throw StateError('FAILED: notice not confirmed');
  }

  // 8. The database file holds no readable messages.
  final stored = await aliceDb.query('messages');
  if (stored.isEmpty || '$stored'.contains('via cat')) {
    throw StateError('FAILED: readable messages in the database');
  }
  _say('ok: stored messages are encrypted');
  _say('ALL PASSED');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ValueListenableBuilder(
        valueListenable: _log,
        builder: (_, text, __) => Center(child: Text(text)),
      ),
    ),
  );
  runZonedGuarded(_run, (e, st) => _say('$e\n$st'));
}
