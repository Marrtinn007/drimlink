import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';
import '../widgets/avatar_crop_screen.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';

/// Minimalist v3 Clean Matte OLED Onboarding screen.
class OnboardingScreen extends StatefulWidget {
  final DrimController controller;

  const OnboardingScreen({super.key, required this.controller});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  Uint8List? _avatarBytes;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final l10n = DrimL10n.of(context);
    try {
      final raw = await CustomPhotoPickerSheet.pickSingle(
        context,
        platform: widget.controller.nativePlatform,
        finish: widget.controller.activeFinish,
        title: l10n.pickerSingleTitle,
        maxDimension: 1200,
        quality: 90,
      );
      if (raw == null || !mounted) return;
      final cropped = await AvatarCropScreen.open(
        context,
        sourceBytes: raw,
        finish: widget.controller.activeFinish,
        platform: widget.controller.nativePlatform,
      );
      if (cropped != null && mounted) {
        setState(() => _avatarBytes = cropped);
      }
    } catch (_) {}
  }

  Future<void> _submit() async {
    final l10n = DrimL10n.of(context);
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _error = l10n.onboardingNameError);
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      await widget.controller.completeOnboarding(
        name,
        avatarBytes: _avatarBytes,
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _creating = false;
          _error = l10n.onboardingNameError;
        });
      }
    }
  }

  void _openRestoreBackupSheet() {
    final l10n = DrimL10n.of(context);
    final restoreCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    var busy = false;
    String? errorMsg;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DrimColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: DrimColors.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text(l10n.backupRestoreTab, style: DrimType.title),
                  const SizedBox(height: 12),
                  TextField(
                    controller: restoreCtrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: l10n.backupPasteHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      hintText: l10n.backupPassphraseHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setModal(() {
                              busy = true;
                              errorMsg = null;
                            });
                            try {
                              await widget.controller.restoreEncryptedBackup(
                                backupString: restoreCtrl.text,
                                passphrase: passCtrl.text,
                              );
                              HapticFeedback.mediumImpact();
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            } catch (_) {
                              setModal(() {
                                errorMsg = l10n.backupInvalidToast;
                                busy = false;
                              });
                            }
                          },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: DrimColors.inkPrimary,
                      foregroundColor: DrimColors.inkOnLight,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                      ),
                    ),
                    child: Text(
                      l10n.backupRestoreCta,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorMsg!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: DrimColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = DrimL10n.of(context);
    final finish = widget.controller.activeFinish;
    final gutter = DrimTokens.pageGutter(context);

    return Scaffold(
      backgroundColor: DrimColors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: gutter + 10, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DrimBrandMark(size: 72, accent: finish.accent),
                  const SizedBox(height: 24),
                  Text(
                    l10n.onboardingHeadline,
                    textAlign: TextAlign.center,
                    style: DrimType.display,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.onboardingSubtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 36),

                  // Circular avatar picker with unclipped matte camera badge
                  DrimTouchable(
                    haptic: true,
                    semanticLabel: l10n.onboardingAddPhoto,
                    onTap: _pickAvatar,
                    child: Column(
                      children: [
                        SizedBox(
                          width: 92,
                          height: 92,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              DrimAvatar(
                                label: _nameCtrl.text.isNotEmpty
                                    ? _nameCtrl.text
                                    : 'D',
                                avatarBytes: _avatarBytes,
                                size: 92,
                                finish: finish,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: DrimColors.surfaceHover,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: DrimColors.canvas,
                                      width: 2.4,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.camera_alt_rounded,
                                    size: 14,
                                    color: DrimColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _avatarBytes != null
                              ? l10n.editPhoto
                              : l10n.onboardingAddPhoto,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),

                  // Borderless matte pill name field
                  TextField(
                    controller: _nameCtrl,
                    maxLength: 24,
                    textAlign: TextAlign.center,
                    onChanged: (_) {
                      if (_error != null) {
                        setState(() => _error = null);
                      } else {
                        setState(() {});
                      }
                    },
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _creating ? null : _submit(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: l10n.onboardingNameHint,
                      filled: true,
                      fillColor: DrimColors.surface,
                      counterText: '',
                      errorText: _error,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Full-width primary pill button
                  DrimTouchable(
                    haptic: true,
                    onTap: _creating ? null : _submit,
                    semanticLabel: l10n.onboardingCta,
                    child: Container(
                      width: double.infinity,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: DrimColors.inkPrimary,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                      ),
                      child: _creating
                          ? const SizedBox(
                              width: 19,
                              height: 19,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DrimColors.inkOnLight,
                              ),
                            )
                          : Text(
                              l10n.onboardingCta,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: DrimColors.inkOnLight,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _creating ? null : _openRestoreBackupSheet,
                    child: Text(
                      l10n.onboardingRestoreCta,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: DrimColors.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
