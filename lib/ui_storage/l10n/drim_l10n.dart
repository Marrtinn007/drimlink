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
  String get statusQueued => t('Waiting for signal', 'รอสัญญาณ');
  String get statusFailed => t('Tap to retry', 'แตะเพื่อส่งใหม่');
  String get statusRead => t('Read', 'อ่านแล้ว');
  String statusReadBy(int count) =>
      isThai ? 'อ่านแล้ว $count' : 'Read by $count';
  String get statusDelivered => t('Delivered', 'ส่งถึงแล้ว');
  String statusDeliveredHops(int hops) =>
      isThai ? 'ส่งถึงแล้ว · $hops ฮอป' : 'Delivered · $hops hops';
  String get groupDisbandedToast =>
      t('The owner disbanded this group', 'หัวกลุ่มได้ยุบกลุ่มนี้แล้ว');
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
