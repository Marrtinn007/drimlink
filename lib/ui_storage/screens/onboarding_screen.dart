import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../controller/drim_controller.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

class OnboardingScreen extends StatefulWidget {
  final DrimController controller;

  const OnboardingScreen({super.key, required this.controller});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final ImagePicker _picker = ImagePicker();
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
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 144,
        maxHeight: 144,
        imageQuality: 58,
        requestFullMetadata: false,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (mounted) {
        setState(() => _avatarBytes = bytes);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Could not load photo: $e');
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter at least 2 characters for your handle');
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
          _error = 'Could not create device keypair: $e';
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
            padding: EdgeInsets.symmetric(
              horizontal: gutter + 8,
              vertical: DrimTokens.s24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      DrimBrandMark(size: 38, accent: finish.accent),
                      const SizedBox(width: 12),
                      const Text(
                        'DrimLink',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                          color: DrimColors.inkPrimary,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: DrimColors.hairline),
                        ),
                        child: const Text(
                          'Multi-hop BLE',
                          style: DrimType.monoFigure,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DrimTokens.s24),
                  const Text(
                    'Talk to nearby friends when the network drops',
                    style: DrimType.display,
                  ),
                  const SizedBox(height: DrimTokens.s12),
                  const Text(
                    'Send messages, photos, group broadcasts, and stage pins phone-to-phone over Bluetooth mesh with X25519 end-to-end encryption.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: DrimTokens.s24),

                  // Avatar + Handle Row
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      DrimTouchable(
                        haptic: true,
                        semanticLabel: 'Choose profile picture',
                        onTap: _pickAvatar,
                        child: Stack(
                          children: [
                            DrimAvatar(
                              label: _nameCtrl.text.isNotEmpty
                                  ? _nameCtrl.text
                                  : 'D',
                              avatarBytes: _avatarBytes,
                              size: 64,
                              highlighted: _avatarBytes != null,
                              finish: finish,
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: DrimColors.inkPrimary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(
                                  Icons.camera_alt_outlined,
                                  size: 13,
                                  color: DrimColors.inkOnLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Profile photo (optional)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _avatarBytes != null
                                  ? 'Compressed for fast offline BLE sync'
                                  : 'Tap avatar to pick from gallery',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DrimTokens.s20),

                  const Text(
                    'Display handle',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: DrimTokens.s8),
                  TextField(
                    controller: _nameCtrl,
                    maxLength: 24,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _creating ? null : _submit(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'StageLeft, Mint, Leo',
                      counterText: '',
                      errorText: _error,
                    ),
                  ),
                  const SizedBox(height: DrimTokens.s8),
                  const Text(
                    'Generates an X25519 keypair stored locally on this device',
                    style: DrimType.meta,
                  ),
                  const SizedBox(height: DrimTokens.s20),

                  DrimTouchable(
                    haptic: true,
                    onTap: _creating ? null : _submit,
                    semanticLabel: 'Create offline pass',
                    child: Container(
                      width: double.infinity,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: DrimColors.inkPrimary,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusControl),
                      ),
                      child: _creating
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: DrimColors.inkOnLight,
                              ),
                            )
                          : const Text(
                              'Create offline pass',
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
