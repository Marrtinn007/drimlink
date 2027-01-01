import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Bilingual localization for DrimLink.
/// English is the default and fallback for any unsupported system language.
/// When the device language is Thai (`th`), all copy switches to Thai.
class DrimL10n {
  final Locale locale;

  const DrimL10n(this.locale);

  bool get isThai => locale.languageCode.toLowerCase() == 'th';

  String t(String en, String th) => isThai ? th : en;

  static DrimL10n of(BuildContext context) {
    final instance = Localizations.of<DrimL10n>(context, DrimL10n);
    if (instance != null) return instance;
    return DrimL10n(Localizations.maybeLocaleOf(context) ?? const Locale('en'));
  }

  static const LocalizationsDelegate<DrimL10n> delegate = _DrimL10nDelegate();

  // ---- Common ----
  String get cancel => t('Cancel', 'ยกเลิก');
  String get save => t('Save', 'บันทึก');
  String get done => t('Done', 'เสร็จสิ้น');
  String get send => t('Send', 'ส่ง');
  String get select => t('Select', 'เลือก');
  String get share => t('Share', 'แชร์');
  String get copy => t('Copy', 'คัดลอก');
  String get close => t('Close', 'ปิด');
  String get reset => t('Reset', 'รีเซ็ต');
  String get retry => t('Retry', 'ลองใหม่');
  String get ok => t('OK', 'ตกลง');
  String get you => t('You', 'คุณ');
  String get online => t('Online', 'ออนไลน์');
  String get offline => t('Offline', 'ออฟไลน์');
  String get nearby => t('Nearby', 'ใกล้ตัว');
  String get veryClose => t('Very close', 'ใกล้มาก');
  String get inRange => t('In range', 'ในระยะ');
  String get meshRange => t('Mesh range', 'ระยะเมช');

  // ---- Onboarding ----
  String get onboardingHeadline => t(
        'Message close.\nNo signal needed.',
        'คุยใกล้กัน\nไม่ต้องพึ่งสัญญาณ',
      );
  String get onboardingSubtitle => t(
        'Private offline chat with friends and groups over Bluetooth mesh.',
        'แชทออฟไลน์ส่วนตัวกับเพื่อนและกลุ่มผ่านบลูทูธเมช',
      );
  String get onboardingAddPhoto => t('Add photo', 'เพิ่มรูป');
  String get onboardingNameHint => t('Your display name', 'ชื่อที่แสดง');
  String get onboardingNameError =>
      t('Please enter your name', 'กรุณาใส่ชื่อของคุณ');
  String get onboardingCta => t('Start chatting', 'เริ่มใช้งาน');
  String get onboardingRestoreCta =>
      t('Restore from backup', 'กู้คืนจากไฟล์สำรอง');

  // ---- Home / Tabs ----
  String get tabChats => t('Chats', 'แชท');
  String get tabNearby => t('Nearby', 'ใกล้ตัว');
  String get tabProfile => t('Profile', 'ฉัน');

  // ---- Chats Tab ----
  String nearbyCountLabel(int count) =>
      isThai ? '$count คนอยู่ใกล้ตัว' : '$count nearby';
  String get bluetoothOff => t('Bluetooth off', 'บลูทูธปิดอยู่');
  String get searchHint => t('Search friends or groups', 'ค้นหาเพื่อนหรือกลุ่ม');
  String get filterAll => t('All', 'ทั้งหมด');
  String get filterUnread => t('Unread', 'ยังไม่อ่าน');
  String get filterGroups => t('Groups', 'กลุ่ม');
  String get emptyChatsTitle => t('No conversations yet', 'ยังไม่มีแชท');
  String get emptyChatsBody => t(
        'Show or scan a QR pass to connect with friends offline.',
        'โชว์หรือสแกน QR เพื่อเพิ่มเพื่อนแบบออฟไลน์',
      );
  String get emptySearchBody =>
      t('No matching conversations', 'ไม่พบแชทที่ค้นหา');
  String get emptyUnreadBody => t('You are all caught up', 'อ่านครบแล้ว');
  String get emptyGroupsBody => t('No groups yet', 'ยังไม่มีกลุ่ม');
  String get addFriendQr => t('Add via QR', 'เพิ่มเพื่อนด้วย QR');
  String get newGroupTitle => t('New group', 'สร้างกลุ่มใหม่');
  String get newGroupHint => t('Group name', 'ชื่อกลุ่ม');
  String get newGroupCta => t('Create group', 'สร้างกลุ่ม');
  String get newGroupEmptyError =>
      t('Enter a group name', 'กรุณาใส่ชื่อกลุ่ม');
  String get previewPhoto => t('Photo', 'รูปภาพ');
  String get previewMeetup => t('Meetup pin', 'หมุดนัดพบ');
  String get previewSos => t('SOS alert', 'แจ้งฉุกเฉิน SOS');
  String get previewRecalled => t('Message unsent', 'ยกเลิกข้อความแล้ว');
  String get previewEmptyChat => t('Say hello', 'ทักทายเลย');
  String get previewGroupCreated =>
      t('Tap to invite via QR', 'แตะเพื่อชวนเพื่อนด้วย QR');

  // ---- Nearby Tab ----
  String get nearbyTitle => t('Nearby', 'ใกล้ตัว');
  String get nearbySubtitleScanning =>
      t('Listening via Bluetooth', 'กำลังค้นหาผ่านบลูทูธ');
  String get nearbyEmptyTitle => t('No one nearby yet', 'ยังไม่พบคนใกล้ตัว');
  String get nearbyEmptyBody => t(
        'Stay on this screen or scan a friend\'s QR pass to connect.',
        'เปิดหน้านี้ไว้หรือสแกน QR ของเพื่อนเพื่อเชื่อมต่อ',
      );
  String get nearbyScanButton => t('Scan QR', 'สแกน QR');
  String get nearbyMyQrButton => t('My QR', 'QR ของฉัน');
  String get nearbyPaired => t('Friend', 'เพื่อน');
  String get nearbyUnpaired => t('Tap to pair', 'แตะเพื่อเพิ่มเพื่อน');
  String get nearbyRefresh => t('Refresh', 'ค้นหาใหม่');
  String get nearbyRadarHint => t(
        'Bluetooth signal strength shifts peers toward the center.',
        'ระยะสัญญาณจะขยับคนใกล้ตัวเข้ามาใกล้ตรงกลาง',
      );

  // ---- Profile Tab ----
  String get editName => t('Edit name', 'แก้ชื่อ');
  String get editNameTitle => t('Display name', 'ชื่อที่แสดง');
  String get editPhoto => t('Edit photo', 'เปลี่ยนรูป');
  String get myQr => t('My QR', 'QR ของฉัน');
  String get sparkTitle => t('Drim Spark', 'Drim Spark');
  String get sparkSubtitle => t(
        'Earned when relaying encrypted messages offline.',
        'ได้จากการช่วยส่งต่อข้อความเข้ารหัสแบบออฟไลน์',
      );
  String get sparkCustodyLabel => t('Held', 'พักไว้');
  String get sparkRelayedLabel => t('Relayed', 'ส่งต่อแล้ว');
  String get finishesTitle => t('Chat theme', 'ธีมแชท');
  String get settingsTitle => t('Settings', 'การตั้งค่า');
  String get settingOfflineReceive => t('Offline receive', 'รับข้อความออฟไลน์');
  String get settingOfflineReceiveSub => t(
        'Listen for messages over Bluetooth',
        'เปิดรับข้อความผ่านบลูทูธ',
      );
  String get settingBackground =>
      t('Receive in background', 'รับข้อความตอนพับหรือล็อกจอ');
  String get settingBackgroundSub => t(
        'Turn off to save the most battery. Messages and SOS then wait until you open the app.',
        'ปิดเพื่อประหยัดแบตที่สุด แต่ข้อความและ SOS จะเข้าเมื่อเปิดแอป',
      );
  String get settingRelay => t('Relay & custody', 'ช่วยส่งต่อข้อความ');
  String get settingRelaySub => t(
        'Bridge encrypted packets to earn Spark',
        'พักและส่งต่อข้อความเข้ารหัสเพื่อรับ Spark',
      );
  String get settingCrowdSim => t('Crowd mesh simulator', 'จำลองเมชฝูงชน');
  String get settingCrowdSimSub => t(
        'Test multi-hop delivery offline',
        'ทดสอบการส่งต่อหลายฮอป',
      );
  String get finishPreviewIncoming => t('Are you here?', 'ถึงหรือยัง?');
  String get finishPreviewOutgoing => t('Front row!', 'อยู่หน้าเวทีแล้ว!');

  // ---- Chat Screen ----
  String groupMembersSummary(int total, int onlineCount) => isThai
      ? 'สมาชิก $total คน · ออนไลน์ $onlineCount'
      : '$total members · $onlineCount online';
  String get activeNearby => t('Active nearby', 'มีคนอยู่ใกล้ตัว');
  String get messageHint => t('Message...', 'ข้อความ...');
  String get emptyChatPeer => t('No messages yet', 'ยังไม่มีข้อความ');
  String get emptyChatGroup => t(
        'Tap ••• above to share the group QR code',
        'แตะ ••• ด้านบนเพื่อแชร์ QR ชวนเพื่อนเข้ากลุ่ม',
      );
  String get attachPhotoLibrary => t('Photo Library', 'คลังรูปภาพ');
  String get attachCamera => t('Camera', 'กล้องถ่ายรูป');
  String get attachMeetupPin => t('Meetup Pin', 'หมุดนัดพบ');
  String get attachSos => t('SOS Emergency', 'แจ้งฉุกเฉิน SOS');
  String get spotDialogMeetupTitle => t('Meetup spot', 'หมุดนัดพบ');
  String get spotDialogSosTitle => t('SOS alert', 'แจ้งฉุกเฉิน SOS');
  String get spotNoteHint => t('Note (optional)', 'หมายเหตุ (ไม่บังคับ)');
  String get spotLocationHint =>
      t('Spot or zone (e.g. Gate B)', 'ตำแหน่งหรือโซน (เช่น หน้าเวที)');
  String get spotEmergencyFallback => t('Emergency', 'แจ้งฉุกเฉิน');
  String get spotMeetupFallback => t('Meetup', 'จุดนัดพบ');
  String get copyMessage => t('Copy message', 'คัดลอกข้อความ');
  String get replyAction => t('Reply', 'ตอบกลับ');
  String replyingTo(String name) =>
      isThai ? 'ตอบกลับ $name' : 'Replying to $name';
  String get replyingToSelf => t('Replying to yourself', 'ตอบกลับตัวเอง');
  String get youReplied => t('You replied', 'คุณตอบกลับ');
  String youRepliedTo(String name) =>
      isThai ? 'คุณตอบกลับ $name' : 'You replied to $name';
  String get repliedToYou => t('Replied to you', 'ตอบกลับคุณ');
  String repliedTo(String sender, String target) =>
      isThai ? '$sender ตอบกลับ $target' : '$sender replied to $target';
  String get cancelSendingNow => t('Cancel sending', 'ยกเลิกการส่งทันที');
  String get unsendMessage => t('Unsend message', 'ยกเลิกข้อความ');
  String get unsendSub => t(
        'Removed on your friend\'s device when back in Bluetooth range',
        'ข้อความจะหายบนเครื่องเพื่อนเมื่ออยู่ในระยะบลูทูธ',
      );
  String get cancelShort => t('Cancel', 'ยกเลิก');
  String get statusSending => t('Sending…', 'กำลังส่ง…');
  String get statusQueued =>
      t('Waiting to meet your friend', 'รอเจอเพื่อน');
  String get statusSentAwaitingDelivery =>
      t('Someone is carrying it', 'มีคนพกไปแล้ว');
  String get statusSentGroup => t('Sent · waiting for members', 'ส่งแล้ว · รอสมาชิกรับ');
  String get statusFailed => t('Not sent · tap to retry', 'ส่งไม่สำเร็จ · แตะลองใหม่');
  String get statusRead => t('Read', 'อ่านแล้ว');
  String statusReadBy(int count) =>
      isThai ? 'อ่านแล้ว $count' : 'Read by $count';
  String statusReachedMembers(int reached, int total) =>
      isThai ? 'ถึงแล้ว $reached/$total คน' : 'Reached $reached of $total';
  String get statusDelivered => t('Delivered', 'ถึงแล้ว');
  String statusDeliveredHops(int hops) =>
      isThai ? 'ถึงแล้ว · ผ่าน $hops ทอด' : 'Delivered · $hops hops';
  String get groupDisbandedToast =>
      t('You are no longer in this group', 'คุณไม่ได้อยู่ในกลุ่มนี้แล้ว');
  String get groupQrShortcut =>
      t('Group QR pass (Save / Share)', 'QR โค้ดกลุ่ม (บันทึก / แชร์)');
  String get groupMembersTitle => t('Members', 'สมาชิกในกลุ่ม');
  String get groupNoOtherMembers =>
      t('No other members yet', 'ยังไม่มีข้อมูลสมาชิกอื่น');
  String get groupOwnerBadge => t('Owner', 'หัวกลุ่ม');
  String get disbandGroup => t('Disband group', 'ยุบกลุ่ม (ลบกลุ่ม)');
  String get leaveGroup => t('Leave group', 'ออกจากกลุ่ม');
  String disbandGroupConfirmTitle(String name) =>
      isThai ? 'ยุบกลุ่ม "$name"?' : 'Disband "$name"?';
  String leaveGroupConfirmTitle(String name) =>
      isThai ? 'ออกจากกลุ่ม "$name"?' : 'Leave "$name"?';
  String get disbandGroupConfirmBody => t(
        'Chat history and this group will be deleted and nearby members notified.',
        'ประวัติแชทและห้องกลุ่มนี้จะถูกลบ และแจ้งสมาชิกที่อยู่ในระยะบลูทูธ',
      );
  String get leaveGroupConfirmBody => t(
        'Chat history for this group will be deleted from your device.',
        'ประวัติแชทในกลุ่มนี้จะถูกลบออกจากเครื่องของคุณ',
      );
  String get disbandAction => t('Disband', 'ยุบกลุ่ม');
  String get leaveAction => t('Leave', 'ออก');
  String get detailsTitle => t('Details', 'รายละเอียด');
  String get detailsE2eeNote => t(
        'End-to-end encrypted offline chat',
        'แชทออฟไลน์เข้ารหัสแบบปลายทางถึงปลายทาง',
      );
  String couldNotAttachPhoto(Object err) =>
      isThai ? 'แนบรูปไม่สำเร็จ: $err' : 'Could not attach photo: $err';
  String get today => t('Today', 'วันนี้');
  String get yesterday => t('Yesterday', 'เมื่อวาน');

  String monthShort(int month) {
    const en = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const th = [
      'ม.ค.',
      'ก.พ.',
      'มี.ค.',
      'เม.ย.',
      'พ.ค.',
      'มิ.ย.',
      'ก.ค.',
      'ส.ค.',
      'ก.ย.',
      'ต.ค.',
      'พ.ย.',
      'ธ.ค.',
    ];
    final idx = (month - 1).clamp(0, 11);
    return isThai ? th[idx] : en[idx];
  }

  // ---- QR Pass / Scan ----
  String get qrTitleFriend => t('Friend Pass', 'เพิ่มเพื่อน');
  String get qrTitleGroup => t('Group Pass', 'บัตรเชิญกลุ่ม');
  String get qrTabMyPass => t('My Pass', 'QR ของฉัน');
  String get qrTabScan => t('Scan', 'สแกน');
  String get qrGroupLabel => t('Group pass', 'กลุ่มออฟไลน์');
  String get qrPersonalLabel => t('Personal pass', 'บัตรส่วนตัว');
  String get qrScanHint => t(
        'Point at a friend or group QR pass',
        'ส่องกล้องไปที่ QR เพื่อนหรือกลุ่ม',
      );
  String get qrSaveGallery => t('Save', 'บันทึกรูป');
  String get qrSharePass => t('Share', 'แชร์');
  String get qrCopyLink => t('Copy link', 'คัดลอกลิงก์');
  String get qrScanFromPhoto => t('From photo', 'สแกนจากรูป');
  String get qrPasteLink => t('Paste link', 'วางลิงก์');
  String get qrSavedToast =>
      t('Saved QR pass to Photos', 'บันทึกรูป QR ลงเครื่องแล้ว');
  String get qrSaveFailedToast =>
      t('Could not save QR image', 'ไม่สามารถบันทึกรูปได้');
  String get qrCopiedToast => t('Invite link copied', 'คัดลอกลิงก์แล้ว');
  String get qrInvalidToast =>
      t('Invalid DrimLink QR code', 'QR โค้ดนี้ไม่ใช่ของ DrimLink');
  String get qrNoQrInPhoto =>
      t('No QR code found in this photo', 'ไม่พบ QR โค้ดในรูปภาพนี้');
  String get qrCameraError =>
      t('Camera unavailable. Try scanning from a photo.', 'เปิดกล้องไม่ได้ ลองสแกนจากรูปภาพ');
  String get qrPasteDialogTitle => t('Paste invite link', 'วางลิงก์เชิญ');
  String get qrPasteDialogHint => t('drimlink://...', 'drimlink://...');

  // ---- Photo Picker / Crop / Viewer ----
  String get pickerTitle => t('Select photos', 'เลือกรูปภาพ');
  String get pickerSingleTitle => t('Choose photo', 'เลือกรูปภาพ');
  String get pickerSend => t('Send', 'ส่ง');
  String get pickerSelect => t('Choose', 'เลือก');
  String get pickerNoAccess => t(
        'Photo library access is required to choose photos.',
        'กรุณาอนุญาตการเข้าถึงคลังรูปภาพ',
      );
  String get pickerGrantAccess => t('Allow access', 'อนุญาต');
  String get pickerEmpty => t('No photos found', 'ไม่พบรูปภาพในเครื่อง');
  String get cropTitle => t('Position photo', 'จัดวางรูปโปรไฟล์');
  String get cropHint =>
      t('Drag or pinch to adjust', 'ลากหรือใช้สองนิ้วซูมเพื่อจัดกรอบ');
  String get cropConfirm => t('Use photo', 'ใช้รูปนี้');
  String get viewerSaved =>
      t('Saved to Photos', 'บันทึกรูปลงเครื่องแล้ว');
  String get viewerSaveFailed =>
      t('Could not save photo', 'ไม่สามารถบันทึกรูปได้');

  // ---- Crowd Mesh Simulator ----
  String get simTitle => t('Crowd mesh simulator', 'จำลองเมชฝูงชน');
  String get simRun => t('Run simulation', 'เริ่มจำลอง');
  String get simRunning => t('Running…', 'กำลังจำลอง…');
  String get simDevices => t('Devices', 'จำนวนเครื่อง');
  String get simCoverage => t('Delivery rate', 'อัตราการส่งถึง');
  String get simAvgHops => t('Avg hops', 'ฮอปเฉลี่ย');
  String get simRelays => t('Relays', 'การส่งต่อ');
  String get simDescription => t(
        'Simulates offline Bluetooth mesh packets hopping through a dense crowd.',
        'จำลองการส่งต่อข้อความบลูทูธเมชผ่านผู้คนจำนวนมากแบบออฟไลน์',
      );

  // ---- Friends Directory & Mutual QR ----
  String get friendsTitle => t('Friends', 'เพื่อนทั้งหมด');
  String get friendsMutualTab => t('Mutual', 'ยืนยันทั้งคู่');
  String get friendsAllTab => t('All', 'ทั้งหมด');
  String get mutualVerified => t('Mutual QR verified', 'สแกน QR กันทั้งสองฝ่ายแล้ว');
  String get mutualBadgeShort => t('Mutual', 'ยืนยันคู่');
  String get waitingTheirScan =>
      t('Waiting for their QR scan', 'รออีกฝ่ายสแกน QR ของคุณ');
  String get friendsEmptyMutual => t(
        'No mutual friends yet. Once both sides scan each other\'s QR and exchange a signal nearby, they appear here.',
        'ยังไม่มีเพื่อนที่ยืนยันทั้งคู่ เมื่อทั้งสองฝ่ายสแกน QR ของกันและกันและอยู่ในระยะสัญญาณจะขึ้นที่นี่',
      );
  String get friendsEmptyAll => t(
        'Scan a friend\'s QR pass to add them to your offline contacts.',
        'สแกน QR Pass ของเพื่อนเพื่อเพิ่มในรายชื่อออฟไลน์',
      );
  String get deleteFriendAction => t('Delete friend & chat', 'ลบเพื่อนและแชท');

  // ---- Block / Unblock ----
  String get blockUser => t('Block user', 'บล็อกผู้ใช้');
  String blockConfirmTitle(String name) =>
      t('Block $name?', 'บล็อก $name หรือไม่?');
  String get blockConfirmBody => t(
        'Messages, voice notes, read receipts, and #mesh broadcasts from this person will be ignored and hidden.',
        'ข้อความ เสียง การอ่าน และข้อความ #mesh จากคนนี้จะถูกซ่อนและไม่รับเข้าเครื่อง',
      );
  String get unblockAction => t('Unblock', 'ปลดบล็อก');
  String get blockedUsersTitle => t('Blocked users', 'รายชื่อที่บล็อก');
  String get blockedUsersEmpty =>
      t('No blocked users.', 'ยังไม่มีรายชื่อที่ถูกบล็อก');
  String blockedCountLabel(int count) =>
      count == 0 ? t('None', 'ไม่มี') : '$count';

  // ---- App Language ----
  String get settingLanguage => t('App language', 'ภาษาแอป');
  String get langSystem => t('System default', 'ตามเครื่อง');
  String get langEnglish => 'English';
  String get langThai => 'ไทย';

  // ---- Settings Sections & New Controls ----
  String get settingGuide => t('Guide', 'คู่มือ');
  String get sectionGeneral => t('General', 'ทั่วไป');
  String get sectionConnection => t('Connection', 'การเชื่อมต่อ');
  String get sectionPrivacy => t('Privacy & security', 'ความเป็นส่วนตัว');
  String get sectionDanger => t('Reset & wipe', 'ล้างข้อมูลฉุกเฉิน');

  // ---- Storage & Auto-Delete ----
  String get settingStorage => t('Storage & auto-delete', 'พื้นที่จัดเก็บ');
  String get storageScreenTitle => t('Storage & auto-delete', 'พื้นที่จัดเก็บข้อมูล');
  String get storageUsedTotal => t('App data on this device', 'พื้นที่แอปบนเครื่องนี้');
  String get storageWhereNote => t(
        'All messages, photos, and voice notes stay encrypted inside this device only — never uploaded to any server or saved to Photos unless you tap Save.',
        'ข้อความ รูปภาพ และเสียงทั้งหมดเก็บเข้ารหัสไว้ในเครื่องนี้เท่านั้น ไม่มีการส่งขึ้นเซิร์ฟเวอร์ และไม่บันทึกลงคลังภาพจนกว่าคุณจะกดบันทึก',
      );
  String get storagePhotosLabel => t('Photos', 'รูปภาพ');
  String get storageVoiceLabel => t('Voice notes', 'ข้อความเสียง');
  String get storageChatsRelayLabel => t('Chats & relay buffer', 'ข้อความและแคชส่งต่อ');
  String get storageAutoDeleteTitle =>
      t('Auto-delete old messages', 'ลบข้อความและสื่ออัตโนมัติ');
  String get storageAutoDeleteSub => t(
        'Automatically removes expired messages, photos, and voice notes to keep app size small.',
        'ลบข้อความ รูปภาพ และเสียงที่ครบกำหนดอัตโนมัติเพื่อไม่ให้กินพื้นที่เครื่อง',
      );
  String retentionOption(int days) {
    switch (days) {
      case 1:
        return t('24 hours', '24 ชั่วโมง');
      case 7:
        return t('7 days', '7 วัน');
      case 30:
        return t('30 days', '30 วัน');
      default:
        return t('Never', 'เก็บตลอด');
    }
  }

  String retentionShort(int days) {
    switch (days) {
      case 1:
        return t('24h', '1 วัน');
      case 7:
        return t('7d', '7 วัน');
      case 30:
        return t('30d', '30 วัน');
      default:
        return t('Off', 'ไม่ลบ');
    }
  }

  String get clearMediaTitle =>
      t('Clear photos & voice notes', 'ล้างรูปภาพและข้อความเสียง');
  String get clearMediaSub => t(
        'Frees space immediately while keeping your friends, groups, and text chats.',
        'คืนพื้นที่ทันทีโดยยังเก็บรายชื่อเพื่อน กลุ่ม และข้อความตัวอักษรไว้',
      );
  String get clearMediaConfirmTitle =>
      t('Clear all photos & voice notes?', 'ล้างรูปภาพและเสียงทั้งหมด?');
  String get clearMediaConfirmBody => t(
        'Removes all stored photos and voice clips from DrimLink on this device. Your friends and text messages stay intact.',
        'ลบรูปภาพและข้อความเสียงทั้งหมดออกจาก DrimLink บนเครื่องนี้ รายชื่อเพื่อนและข้อความตัวอักษรยังอยู่ครบ',
      );
  String clearMediaDone(int count) => t(
        'Cleared $count media items',
        'ล้างไฟล์สื่อแล้ว $count รายการ',
      );

  String get settingWifiBurst => t('P2P Wi-Fi Burst', 'เร่งความเร็ว Wi-Fi P2P');
  String settingWifiBurstSub(int peers, int bursts) => t(
        peers > 0
            ? '$peers Wi-Fi peer connected · $bursts fast transfers'
            : 'Fast direct link for larger photos and voice notes. Auto-falls back to Bluetooth.',
        peers > 0
            ? 'เชื่อมต่อ Wi-Fi $peers เครื่อง · ส่งด่วนแล้ว $bursts ครั้ง'
            : 'เร่งความเร็วส่งรูปและเสียงโดยไม่ใช้เน็ต สลับกลับ Bluetooth อัตโนมัติ',
      );

  String get settingReadReceipts => t('Send read receipts', 'ส่งสถานะอ่านแล้ว');
  String get settingReadReceiptsSub => t(
        'Let paired friends see when you read their messages.',
        'ให้เพื่อนเห็นเมื่อคุณเปิดอ่านข้อความแล้ว',
      );

  String get settingHidePreviews =>
      t('Hide message previews', 'ซ่อนข้อความบนหน้าจอล็อก');
  String get settingHidePreviewsSub => t(
        'Notifications show only "New encrypted message" without sender or text.',
        'การแจ้งเตือนจะไม่แสดงชื่อผู้ส่งและเนื้อหาข้อความบนหน้าจอล็อก',
      );

  String get settingHideSwitcher =>
      t('Hide screen in app switcher', 'ซ่อนหน้าจอเวลาสลับแอป');
  String get settingHideSwitcherSub => t(
        'Covers chats with a dark shield when switching apps or locking your screen.',
        'แสดงหน้าจอดำปิดทับแชทเมื่อปัดสลับแอปหรือพักหน้าจอ',
      );

  String get panicWipeTitle => t('Panic wipe', 'ล้างข้อมูลทั้งหมดทันที');
  String get panicWipeSub => t(
        'Deletes your identity key, friends, groups, and every message on this device.',
        'ลบคีย์ตัวตน รายชื่อเพื่อน กลุ่ม และข้อความทั้งหมดออกจากเครื่องนี้ถาวร',
      );
  String get panicWipeConfirmTitle =>
      t('Wipe all DrimLink data?', 'ล้างข้อมูล DrimLink ทั้งหมด?');
  String get panicWipeConfirmBody => t(
        'This cannot be undone. You will start fresh with a new identity key and QR pass.',
        'การกระทำนี้ย้อนกลับไม่ได้ คุณจะต้องสร้างโปรไฟล์และคีย์ใหม่ทั้งหมด',
      );
  String get panicWipeConfirmCta => t('Wipe everything', 'ล้างทั้งหมด');

  // ---- Voice Messages ----
  String get voiceMessageLabel => t('Voice message', 'ข้อความเสียง');
  String get voiceRecordingHint => t('Recording…', 'กำลังอัดเสียง…');
  String get voicePermissionDenied => t(
        'Allow microphone access in Settings to send voice messages.',
        'กรุณาอนุญาตการใช้ไมโครโฟนในการตั้งค่าเพื่อส่งข้อความเสียง',
      );
  String get voiceTooShort =>
      t('Recording too short. Hold a bit longer.', 'เสียงสั้นเกินไป ลองอัดใหม่อีกครั้ง');

  // ---- Public Nearby #mesh ----
  String get publicMeshTitle => '#mesh';
  String get publicMeshSubtitle =>
      t('Public nearby room · no QR needed', 'ห้องสาธารณะใกล้ตัว · ไม่ต้องสแกน QR');
  String publicMeshCardSub(int count) => t(
        count > 0
            ? '$count nearby · chat without scanning QR'
            : 'Open room for anyone nearby with DrimLink',
        count > 0
            ? 'ใกล้ตัว $count เครื่อง · คุยได้ทันทีไม่ต้องสแกน QR'
            : 'ห้องรวมคุยกับคนใกล้ตัวที่เปิด DrimLink',
      );
  String get publicMeshBanner => t(
        'Public nearby chat stays in memory only. Blocked users are hidden automatically.',
        'แชทสาธารณะนี้เก็บในความจำชั่วคราวเท่านั้น และซ่อนผู้ที่ถูกบล็อกให้อัตโนมัติ',
      );
  String get publicMeshEmpty => t(
        'Say hi to anyone nearby using DrimLink over Bluetooth mesh.',
        'ทักทายคนที่ใช้ DrimLink ใกล้ตัวผ่านบลูทูธเมชได้เลย',
      );
  String get publicMeshNoPeersToast => t(
        'No nearby DrimLink devices in range yet.',
        'ยังไม่พบเครื่อง DrimLink ในระยะบลูทูธ',
      );
  String get publicMeshHint => t('Message #mesh…', 'ส่งข้อความเข้า #mesh…');
  String get publicMeshClear => t('Clear', 'ล้างแชท');

  // ---- Guide & Info Tab (modeled after bitchat mesh Info) ----
  String get infoIntro => t(
        'Offline encrypted Bluetooth mesh chat. Works in concerts, camps, flights, or anywhere without cell service or Wi-Fi.',
        'แชทบลูทูธเมชแบบเข้ารหัสออฟไลน์ ใช้งานได้ในงานคอนเสิร์ต แคมป์ บนเครื่องบิน หรือที่ไม่มีสัญญาณเน็ต',
      );
  String get infoQuickGuideTitle => t('Quick guide', 'คู่มือการใช้งาน');
  String get infoPrivacyTitle => t('Privacy & security', 'ความเป็นส่วนตัวและความปลอดภัย');
  String get infoLegendTitle => t('Symbols & status', 'สัญลักษณ์และสถานะ');

  String get infoGuideChatsTitle => t('Private chats & mutual QR', 'แชทส่วนตัว & QR ยืนยันคู่');
  String get infoGuideChatsBody => t(
        'Both sides scan each other\'s QR pass to unlock end-to-end encrypted 1-to-1 chat. Once verified, a Mutual badge appears in Friends.',
        'ทั้งสองฝ่ายสแกน QR ของกันและกันเพื่อเปิดแชทเข้ารหัส 1 ต่อ 1 เมื่อแลกสัญญาณสำเร็จจะขึ้นสถานะยืนยันคู่ในหน้าเพื่อนทั้งหมด',
      );
  String get infoGuideMeshTitle => t('Nearby #mesh public room', 'ห้องสาธารณะ #mesh ใกล้ตัว');
  String get infoGuideMeshBody => t(
        'Open #mesh from Nearby to talk with people around you without scanning QR codes. Messages vanish when cleared or closed.',
        'เปิดห้อง #mesh จากแท็บใกล้เคียงเพื่อคุยกับคนรอบข้างทันทีโดยไม่ต้องสแกน QR ข้อความอยู่ในความจำชั่วคราวเท่านั้น',
      );
  String get infoGuideWifiTitle => t('P2P Wi-Fi Burst', 'เร่งความเร็ว Wi-Fi P2P');
  String get infoGuideWifiBody => t(
        'When two iPhones/iPads are close, larger photos and voice notes automatically upgrade to peer-to-peer Wi-Fi without needing a router or internet.',
        'เมื่อ iPhone/iPad อยู่ใกล้กัน รูปและเสียงขนาดใหญ่จะสลับไปส่งผ่าน Wi-Fi โดยตรงอัตโนมัติ ไม่ต้องมีเราเตอร์หรืออินเทอร์เน็ต',
      );
  String get infoGuideGesturesTitle => t('Chat gestures', 'ท่าทางใช้งานในแชท');
  String get infoGuideGesturesBody => t(
        'Swipe right on incoming bubbles or left on your own bubble to reply. Swipe left on empty space to peek send times. Swipe from the left edge to go back.',
        'ปัดขวาที่ข้อความเพื่อน หรือปัดซ้ายที่ข้อความตัวเองเพื่อตอบกลับ · ปัดซ้ายพื้นที่ว่างเพื่อดูเวลาส่ง · ปัดขอบซ้ายเพื่อย้อนกลับ',
      );

  String get infoPrivacyE2eeTitle => t('End-to-end encrypted', 'เข้ารหัสต้นทางถึงปลายทาง');
  String get infoPrivacyE2eeBody => t(
        '1-to-1 and group chats use X25519 + ChaCha20-Poly1305. Relaying phones in the crowd carry ciphertext only and cannot read your messages.',
        'แชทส่วนตัวและกลุ่มใช้ X25519 + ChaCha20-Poly1305 เครื่องที่ช่วยส่งต่อในฝูงชนเห็นแค่ข้อมูลเข้ารหัส อ่านข้อความไม่ได้',
      );
  String get infoPrivacyNoAcctTitle => t('No accounts or tracking', 'ไม่มีบัญชี ไม่มีการติดตาม');
  String get infoPrivacyNoAcctBody => t(
        'No phone number, no email, no central server, no analytics. Your keys and chats live only on this device.',
        'ไม่ต้องใช้เบอร์โทร อีเมล หรือเซิร์ฟเวอร์กลาง คีย์และประวัติแชทเก็บไว้บนเครื่องของคุณเท่านั้น',
      );
  String get infoPrivacyBgTitle => t('Battery & background', 'แบตเตอรี่และเบื้องหลัง');
  String get infoPrivacyBgBody => t(
        'DrimLink keeps receiving, with less power, while minimized or locked. Swipe the app away and it stops completely until you open it again. Helping carry messages earns +1 Spark.',
        'พับแอปหรือล็อกจอก็ยังรับข้อความ โดยใช้แบตน้อยลง ถ้าปัดแอปทิ้ง แอปจะหยุดทำงานทั้งหมดจนกว่าจะเปิดใหม่ เครื่องที่ช่วยพกข้อความไปส่งต่อจะได้ +1 Spark',
      );
  String get infoPrivacyWipeTitle => t('Privacy shield & panic wipe', 'ม่านบังหน้าจอ & ล้างฉุกเฉิน');
  String get infoPrivacyWipeBody => t(
        'Hide previews on the lock screen, obscure the app switcher thumbnail, or wipe every key and chat in one confirmed step.',
        'ซ่อนข้อความบนจอล็อก ปิดทับหน้าจอตอนสลับแอป หรือล้างข้อมูลและคีย์ทั้งหมดออกจากเครื่องได้ในครั้งเดียว',
      );

  String get legendOnline => t('Online', 'ออนไลน์');
  String get legendOnlineSub => t('Reachable now', 'ติดต่อได้ตอนนี้');
  String get legendMutual => t('Mutual', 'ยืนยันคู่');
  String get legendMutualSub => t('Both scanned QR', 'สแกน QR ทั้งสองฝั่ง');
  String get legendUnread => t('Unread', 'ยังไม่อ่าน');
  String get legendUnreadSub => t('New message', 'มีข้อความใหม่');
  String get legendDelivered => t('Delivered / Hops', 'ส่งถึง / ฮอป');
  String get legendDeliveredSub => t('Checkmark & relay path', 'ติ๊กและจำนวนทอด');
  String get legendWifi => t('Wi-Fi Burst', 'Wi-Fi P2P');
  String get legendWifiSub => t('Fast P2P transfer', 'ส่งรูปและเสียงไวขึ้น');
  String get legendVoice => t('Voice note', 'ข้อความเสียง');
  String get legendVoiceSub => t('Offline audio clip', 'คลิปเสียงออฟไลน์');
  String get legendBlocked => t('Blocked', 'ถูกบล็อก');
  String get legendBlockedSub => t('Silently dropped', 'ซ่อนและไม่รับเข้า');
  String get legendSos => t('SOS alert', 'แจ้งฉุกเฉิน SOS');
  String get legendSosSub => t('Urgent beacon', 'สัญญาณขอความช่วยเหลือ');

  // ---- Phase 4 Signature Edition ----
  String get pinChat => t('Pin to top', 'ปักหมุดไว้บนสุด');
  String get unpinChat => t('Unpin', 'เลิกปักหมุด');
  String get renameGroupTitle => t('Rename group', 'เปลี่ยนชื่อกลุ่ม');
  String get renameGroupHint => t('New group name', 'ชื่อกลุ่มใหม่');
  String get searchInChat => t('Search in chat', 'ค้นหาข้อความในแชท');
  String get searchInChatHint => t('Search messages…', 'ค้นหาข้อความ…');
  String get searchNoResults => t('No matches', 'ไม่พบข้อความ');
  String get sharedPhotosTitle => t('Shared photos', 'คลังรูปภาพรวม');
  String get sharedPhotosEmpty =>
      t('No photos shared in this chat yet.', 'ยังไม่มีรูปภาพในห้องแชทนี้');
  String get spotCustomHint =>
      t('Or type custom spot name…', 'หรือพิมพ์ชื่อจุดนัดพบเอง…');
  String get sosAcknowledge => t('Got it', 'รับทราบ');
  String get sosSomeone => t('Someone', 'มีคน');
  String get sosNobodyYet =>
      t('Nobody has answered yet', 'ยังไม่มีใครรับทราบ');
  String sosAcknowledgedBy(String names) =>
      isThai ? 'รับทราบแล้ว: $names' : 'Answered: $names';

  String get removeMemberAction => t('Remove', 'นำออก');
  String removeMemberTitle(String name) =>
      isThai ? 'นำ $name ออกจากกลุ่ม?' : 'Remove $name from the group?';
  String get removeMemberBody => t(
        'They cannot read new messages, and the group leaves their phone next time you meet. Other members get the new key when you meet them.',
        'เขาจะอ่านข้อความใหม่ไม่ได้ และกลุ่มจะหายจากเครื่องเขาเมื่อเจอคุณครั้งหน้า สมาชิกคนอื่นจะได้กุญแจใหม่เมื่อเจอคุณ',
      );
  String membersMustRescan(String names) => isThai
      ? '$names ใช้แอปรุ่นเก่า หรือยังไม่เคยเจอกันในกลุ่ม ต้องสแกน QR กลุ่มใหม่'
      : '$names must scan the group QR again: their app is older, or you have not met in this group yet.';

  // Field test
  String get fieldTest => t('Field test', 'ทดสอบสนาม');
  String get fieldTestSub => t(
        'Measure real delivery with friends',
        'วัดผลส่งข้อความจริงกับเพื่อน',
      );
  String get fieldTestIntro => t(
        'Start, then chat as usual and walk around. Results count only messages sent from this phone after you start.',
        'กดเริ่ม แล้วคุยและเดินไปมาตามปกติ ผลจะนับเฉพาะข้อความที่ส่งจากเครื่องนี้หลังกดเริ่ม',
      );
  String get fieldTestStart => t('Start', 'เริ่ม');
  String get fieldTestRestart => t('Start over', 'เริ่มใหม่');
  String get fieldTestCopy => t('Copy results', 'คัดลอกผล');
  String get fieldTestCopied => t('Copied', 'คัดลอกแล้ว');
  String get fieldTestDuration => t('Time', 'เวลาทดสอบ');
  String get fieldTestDelivered => t('Delivered', 'ส่งถึง');
  String get fieldTestDelay => t('Typical time to arrive', 'เวลาส่งถึงโดยทั่วไป');
  String get fieldTestHops => t('Most hops', 'ผ่านคนมากสุด');
  String get fieldTestNearby => t('In range now', 'อยู่ในระยะตอนนี้');
  String get fieldTestCarrying => t('Carrying for others', 'กำลังพกไปส่ง');
  String get fieldTestBattery => t('Battery used', 'แบตที่ใช้ไป');

  String get sosQuickComing => t('On my way', 'กำลังไปหา');
  String get sosQuickSafe => t("I'm safe", 'ปลอดภัยแล้ว');

  // Face ID / Touch ID App Lock
  String get settingBiometricLock => t('Face ID / Touch ID lock', 'ล็อกแอปด้วย Face ID / Touch ID');
  String get settingBiometricLockSub => t(
        'Require Face ID, Touch ID, or passcode on launch or after being away.',
        'ยืนยันตัวตนตอนเปิดแอป หรือเมื่อออกจากแอปไปนาน',
      );
  String get settingBiometricTimeoutTitle =>
      t('Ask again after leaving', 'ให้สแกนซ้ำหลังออกจากแอป');
  String biometricTimeoutLabel(int seconds) {
    return switch (seconds) {
      0 => t('App launch only', 'ตอนเปิดแอปใหม่เท่านั้น'),
      60 => t('After 1 min', 'หลัง 1 นาที'),
      300 => t('After 5 min', 'หลัง 5 นาที'),
      900 => t('After 15 min', 'หลัง 15 นาที'),
      3600 => t('After 1 hour', 'หลัง 1 ชั่วโมง'),
      _ => t('After 5 min', 'หลัง 5 นาที'),
    };
  }
  String get biometricUnlockReason =>
      t('Unlock DrimLink encrypted chats', 'ปลดล็อกแชทเข้ารหัส DrimLink');
  String get biometricLockedTitle => t('DrimLink is locked', 'DrimLink ถูกล็อกอยู่');
  String get biometricUnlockButton => t('Unlock with Face ID', 'ปลดล็อกด้วย Face ID');
  String get biometricUnavailableToast => t(
        'Device passcode or biometrics not configured.',
        'เครื่องนี้ยังไม่ได้ตั้งค่า Face ID / Touch ID หรือรหัสผ่านเครื่อง',
      );

  // Offline Encrypted Backup / Restore
  String get settingBackupTitle => t('Offline encrypted backup', 'สำรอง / กู้คืนแบบออฟไลน์');
  String get settingBackupSub => t(
        'Export or restore keys, friends, groups, and Spark.',
        'ส่งออกหรือกู้คืนคีย์ รายชื่อเพื่อน กลุ่ม และแต้ม Spark',
      );
  String get backupExportTab => t('Export', 'สำรองข้อมูล');
  String get backupRestoreTab => t('Restore', 'กู้คืนข้อมูล');
  String get backupPassphraseHint =>
      t('Passphrase (min 4 characters)', 'รหัสผ่านป้องกันไฟล์ (อย่างน้อย 4 ตัวอักษร)');
  String get backupExportNote => t(
        'Encrypted locally with PBKDF2 + ChaCha20-Poly1305. Save the .drim file or copy it before reinstalling via Sideloadly.',
        'เข้ารหัสในเครื่องด้วย PBKDF2 + ChaCha20-Poly1305 บันทึกไฟล์ .drim หรือคัดลอกเก็บไว้ก่อนลงแอปใหม่ผ่าน Sideloadly',
      );
  String get backupGenerateCta => t('Create encrypted backup', 'สร้างไฟล์สำรองเข้ารหัส');
  String get backupShareFile => t('Share .drim file', 'แชร์ไฟล์ .drim');
  String get backupCopyCode => t('Copy backup text', 'คัดลอกโค้ดสำรอง');
  String get backupCopiedToast =>
      t('Encrypted backup copied', 'คัดลอกข้อมูลสำรองเข้ารหัสแล้ว');
  String get backupPasteHint =>
      t('Paste DRIMBACKUP1:… text here', 'วางข้อความ DRIMBACKUP1:… ที่นี่');
  String get backupRestoreCta => t('Restore backup', 'กู้คืนข้อมูล');
  String backupRestoredToast(int peers, int groups) => t(
        'Restored $peers friends & $groups groups',
        'กู้คืนเพื่อน $peers คน และกลุ่ม $groups กลุ่มแล้ว',
      );
  String get backupInvalidToast => t(
        'Wrong passphrase or corrupted backup data.',
        'รหัสผ่านไม่ถูกต้องหรือข้อมูลสำรองไม่สมบูรณ์',
      );

  // Drim Spark Shop
  String get sparkShopTitle => t('Spark Shop', 'ร้านค้า Drim Spark');
  String get sparkShopCta => t('Shop', 'ร้านค้า');
  String get sparkShopTabThemes => t('Themes', 'ธีมแชท');
  String get sparkShopTabQr => t('QR Cards', 'การ์ด QR');
  String get sparkShopTabFrames => t('Frames', 'กรอบโปรไฟล์');
  String get sparkShopTabBubbles => t('Bubbles', 'กรอบข้อความ');
  String get sparkShopTabWallpapers => t('Wallpapers', 'พื้นหลังแชท');
  String get sparkAnimatedTag => t('Live', 'ขยับได้');
  String get sparkFree => t('Free', 'ฟรี');
  String get sparkEquipped => t('Equipped', 'ใช้งานอยู่');
  String get sparkOwned => t('Owned', 'มีแล้ว');
  String get sparkUseInChat => t('Use in chat', 'ใช้ในแชท');
  String get sparkZoneMeBadge => t('Your style', 'ตัวคุณ');
  String get sparkZoneChatBadge => t('Chat room', 'ห้องแชท');
  String get sparkHintFrames => t(
        'Friends see your profile frame everywhere in DrimLink',
        'เพื่อนเห็นกรอบโปรไฟล์นี้ของคุณทุกที่ในแอป',
      );
  String get sparkHintBubbles => t(
        'Shown on your new messages in every chat — stays visible on any theme',
        'ติดไปกับทุกข้อความใหม่ที่คุณส่ง ไม่หายเวลาเปลี่ยนธีมแชท',
      );
  String get sparkHintQr => t(
        'Shown on your QR pass when pairing or sharing with friends',
        'แสดงบนบัตร QR ตอนเปิดให้เพื่อนสแกนหรือแชร์รูป QR',
      );
  String get sparkHintThemes => t(
        'Unlock once, apply to any chat — everyone in that room sees it',
        'ปลดล็อกครั้งเดียว แตะเลือกห้องที่จะใช้ (เห็นเหมือนกันทั้งห้อง)',
      );
  String get sparkHintWallpapers => t(
        'Unlock once, apply to any chat — adjust blur or album photo inside chat',
        'ปลดล็อกครั้งเดียว แตะเลือกห้องที่จะใช้ (ปรับเบลอ/รูปอัลบั้มได้ในแชท)',
      );
  String sparkApplySheetTitle(String label) =>
      isThai ? 'เลือกห้องที่จะใช้ "$label"' : 'Apply "$label" to a chat';
  String get sparkApplySheetSub => t(
        'Everyone in the selected chat will see this look.',
        'ทุกคนในห้องแชทที่เลือกจะเห็นหน้าตานี้เหมือนกัน',
      );
  String get sparkApplyNoChats => t(
        'No chats yet — add a friend first, then long-press inside any chat to apply.',
        'ยังไม่มีห้องแชท — เพิ่มเพื่อนก่อน แล้วกดค้างในห้องแชทเพื่อใช้งานได้เลย',
      );
  String sparkAppliedToChatToast(String item, String chat) => isThai
      ? 'เปลี่ยน "$item" ให้ห้อง $chat แล้ว'
      : 'Applied "$item" to $chat';
  String sparkUnlockFor(int cost) =>
      isThai ? 'แลก $cost Spark' : 'Unlock · $cost Spark';
  String get sparkConfirmTitle =>
      t('Confirm Spark unlock', 'ยืนยันการแลก Spark');
  String sparkConfirmBody(String item, int cost, int remaining) => isThai
      ? 'ต้องการใช้ $cost Spark เพื่อแลก "$item" ใช่ไหม?\n\nหลังแลกจะเหลือ $remaining Spark'
      : 'Spend $cost Spark to unlock "$item"?\n\n$remaining Spark will remain.';
  String sparkConfirmCta(int cost) =>
      isThai ? 'ยืนยันแลก ($cost ⚡)' : 'Unlock ($cost ⚡)';
  String get sparkInsufficientToast => t(
        'Not enough Spark yet. Relay offline messages to earn more!',
        'Spark ยังไม่พอ ช่วยเปิดรับและส่งต่อข้อความออฟไลน์เพื่อสะสมเพิ่ม',
      );
  String sparkUnlockedToast(String name) =>
      isThai ? 'ปลดล็อกและใช้งาน "$name" แล้ว' : 'Unlocked & equipped "$name"';

  // ---- First-Launch Permissions Setup ----
  String get permSetupTitle => t('Allow permissions', 'อนุญาตการเข้าถึง');
  String get permSetupSubtitle => t(
        'Turn on each switch so DrimLink can discover nearby friends, alert you offline, and share photos or voice notes.',
        'เปิดสวิตช์แต่ละรายการเพื่อให้ DrimLink ค้นหาเพื่อนใกล้ตัว แจ้งเตือนแบบออฟไลน์ และส่งรูปหรือข้อความเสียงได้ครบ',
      );
  String permProgressCount(int granted, int total) =>
      isThai ? 'อนุญาตแล้ว $granted/$total' : '$granted/$total allowed';
  String get permBluetoothTitle => t('Bluetooth', 'บลูทูธ (Bluetooth)');
  String get permBluetoothSub => t(
        'Required to discover nearby friends and chat offline',
        'จำเป็นสำหรับค้นหาเพื่อนใกล้ตัวและส่งข้อความออฟไลน์',
      );
  String get permNotifTitle => t('Notifications', 'การแจ้งเตือน');
  String get permNotifSub => t(
        'Deliver offline message & SOS alerts on the lock screen',
        'แจ้งเตือนเมื่อมีข้อความหรือ SOS',
      );
  String get permPhotosTitle => t('Photos', 'คลังรูปภาพ');
  String get permPhotosSub => t(
        'Pick profile pictures and send encrypted photos',
        'เลือกรูปโปรไฟล์และส่งรูปภาพเข้ารหัสในแชท',
      );
  String get permCameraTitle => t('Camera', 'กล้องถ่ายรูป');
  String get permCameraSub => t(
        'Scan friend & group QR passes and take photos',
        'สแกน QR เพื่อน/กลุ่ม และถ่ายรูปส่งในแชท',
      );
  String get permMicTitle => t('Microphone', 'ไมโครโฟน');
  String get permMicSub => t(
        'Record encrypted offline voice messages',
        'อัดข้อความเสียงแบบออฟไลน์',
      );
  String get permDeniedHint => t(
        'Not allowed · Tap to open Settings',
        'ไม่ได้รับอนุญาต · แตะเพื่อเปิดการตั้งค่า',
      );
  String get permEnableAllHint => t(
        'Allow Bluetooth to discover nearby friends (others are optional)',
        'เปิดบลูทูธเพื่อค้นหาเพื่อนใกล้ตัว (รายการอื่นเปิดทีหลังได้)',
      );
  String get permContinueCta => t('Continue', 'ไปต่อ');
  String get permSkipForNow => t('Skip for now', 'ข้ามไปก่อน');

  // ---- Signature Status & Offline Nudge ----
  String get signalStatusPlaceholder => t('Set live status…', 'ตั้งสถานะสั้นๆ…');
  String get signalStatusDialogTitle => t('Live offline status', 'สถานะออฟไลน์ของคุณ');
  String get signalStatusDialogHint =>
      t('e.g. Front row 🎸 or Gate B', 'เช่น อยู่หน้าเวทีซ้าย 🎸 หรือ รอหน้าประตู 2');
  String get signalStatusClear => t('Clear', 'ล้างสถานะ');
  String get nudgeAction => t('Nudge', 'สะกิด');
  String nudgeSentToast(String name) =>
      isThai ? '⚡ สะกิด $name แล้ว' : '⚡ Nudged $name';
  String nudgeReceivedBanner(String name) =>
      isThai ? '⚡ $name สะกิดเรียกคุณ!' : '⚡ $name nudged you!';
  String get nudgeOutgoingLabel => t('You nudged', 'คุณสะกิดเรียก');
  String nudgeIncomingLabel(String name) =>
      isThai ? '$name สะกิดเรียกคุณ' : '$name nudged you';

  String weekdayName(int weekday) {
    if (isThai) {
      return switch (weekday) {
        DateTime.monday => 'วันจันทร์',
        DateTime.tuesday => 'วันอังคาร',
        DateTime.wednesday => 'วันพุธ',
        DateTime.thursday => 'วันพฤหัสบดี',
        DateTime.friday => 'วันศุกร์',
        DateTime.saturday => 'วันเสาร์',
        DateTime.sunday => 'วันอาทิตย์',
        _ => '',
      };
    }
    return switch (weekday) {
      DateTime.monday => 'Mon',
      DateTime.tuesday => 'Tue',
      DateTime.wednesday => 'Wed',
      DateTime.thursday => 'Thu',
      DateTime.friday => 'Fri',
      DateTime.saturday => 'Sat',
      DateTime.sunday => 'Sun',
      _ => '',
    };
  }

  String get notificationSoundTitle =>
      t('Notification sound', 'เสียงแจ้งเตือน');
  String get notificationSoundSub => t(
        'Tap to preview & choose alert tone for this chat',
        'แตะเพื่อฟังตัวอย่างและเลือกเสียงเฉพาะห้องนี้',
      );
}

class _DrimL10nDelegate extends LocalizationsDelegate<DrimL10n> {
  const _DrimL10nDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<DrimL10n> load(Locale locale) {
    final resolved = locale.languageCode.toLowerCase() == 'th'
        ? const Locale('th')
        : const Locale('en');
    return SynchronousFuture<DrimL10n>(DrimL10n(resolved));
  }

  @override
  bool shouldReload(covariant _DrimL10nDelegate old) => false;
}
