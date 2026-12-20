import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../controller/drim_controller.dart';
import '../theme/drim_theme.dart';
import '../widgets/avatar_crop_screen.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';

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
    try {
      final raw = await CustomPhotoPickerSheet.pickSingle(
        context,
        platform: widget.controller.nativePlatform,
        finish: widget.controller.activeFinish,
        title: 'เลือกรูปโปรไฟล์',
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
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter at least 2 characters');
      return;
    }
    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      await widget.controller.completeOnboarding(
        name,
        avatarBytes: _avatarBytes,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _creating = false;
          _error = 'Could not create profile';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final finish = widget.controller.activeFinish;
    final gutter = DrimTokens.pageGutter(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: gutter + 12, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DrimBrandMark(size: 56, accent: finish.accent),
                  const SizedBox(height: 16),
                  const Text(
                    'DrimLink',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Offline chat when there is no signal',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 36),

                  // Clean circular avatar picker
                  DrimTouchable(
                    haptic: true,
                    semanticLabel: 'Choose profile photo',
                    onTap: _pickAvatar,
                    child: Column(
                      children: [
                        Stack(
                          children: [
                            DrimAvatar(
                              label: _nameCtrl.text.isNotEmpty
                                  ? _nameCtrl.text
                                  : 'D',
                              avatarBytes: _avatarBytes,
                              size: 76,
                              highlighted: _avatarBytes != null,
                              finish: finish,
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: DrimColors.inkPrimary,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: DrimColors.canvas,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.add_rounded,
                                  size: 15,
                                  color: DrimColors.inkOnLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _avatarBytes != null ? 'Change photo' : 'Add photo',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: DrimColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  TextField(
                    controller: _nameCtrl,
                    maxLength: 24,
                    textAlign: TextAlign.center,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _creating ? null : _submit(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Your name',
                      counterText: '',
                      errorText: _error,
                    ),
                  ),
                  const SizedBox(height: 16),

                  DrimTouchable(
                    haptic: true,
                    onTap: _creating ? null : _submit,
                    semanticLabel: 'Continue',
                    child: Container(
                      width: double.infinity,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: DrimColors.inkPrimary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: _creating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DrimColors.inkOnLight,
                              ),
                            )
                          : const Text(
                              'Continue',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: DrimColors.inkOnLight,
                              ),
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
