import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Clean Matte OLED Blocked Users management screen with one-tap Unblock.
class BlockedUsersScreen extends StatelessWidget {
  final DrimController controller;

  const BlockedUsersScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        final finish = controller.activeFinish;
        final blocked = controller.blockedContacts;
        final gutter = DrimTokens.pageGutter(context);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: Text(
              l10n.blockedUsersTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: blocked.isEmpty
                    ? Center(
                        child: Padding(
                          padding: EdgeInsets.all(gutter + 20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.block_rounded,
                                size: 32,
                                color: DrimColors.inkMuted,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                l10n.blockedUsersEmpty,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: DrimColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 32),
                        child: Container(
                          decoration: BoxDecoration(
                            color: DrimColors.surface,
                            borderRadius:
                                BorderRadius.circular(DrimTokens.radiusCard),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < blocked.length; i++) ...[
                                if (i > 0) const DrimDivider(indent: 66),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      DrimAvatar(
                                        label: blocked[i].nickname,
                                        avatarBytes: blocked[i].avatarBytes,
                                        size: 40,
                                        finish: finish,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          blocked[i].nickname,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                            color: DrimColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                      DrimTouchable(
                                        haptic: true,
                                        onTap: () async {
                                          HapticFeedback.selectionClick();
                                          await controller
                                              .unblockPeer(blocked[i].userId);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: DrimColors.surfaceRaised,
                                            borderRadius: BorderRadius.circular(
                                              DrimTokens.radiusPill,
                                            ),
                                          ),
                                          child: Text(
                                            l10n.unblockAction,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: DrimColors.inkPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}
