import 'package:flutter/material.dart';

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
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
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
      await widget.controller.completeOnboarding(name);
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
                  // Quiet brand header
                  Row(
                    children: [
                      DrimBrandMark(size: 28, accent: finish.accent),
                      const SizedBox(width: 10),
                      const Text(
                        'DrimLink',
                        style: TextStyle(
                          fontSize: 17,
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
                          'Offline BLE',
                          style: DrimType.monoFigure,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: DrimTokens.s32),

                  // Editorial left-aligned headline (sentence case, no hype words)
                  const Text(
                    'Talk to nearby friends when the network drops',
                    style: DrimType.display,
                  ),
                  const SizedBox(height: DrimTokens.s12),
                  const Text(
                    'Built for concerts, crowded stages, and dead zones. Messages travel phone-to-phone over Bluetooth with X25519 end-to-end encryption.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: DrimTokens.s24),

                  // Real Product Preview Moment (shows actual live signal card instead of 3 generic icon boxes)
                  _buildLiveTransceiverPreview(finish),
                  const SizedBox(height: DrimTokens.s32),

                  // Accessible visible label above input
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

                  // High-contrast off-white primary CTA (unslop dark-theme craft rule)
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

  Widget _buildLiveTransceiverPreview(DrimFinish finish) {
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(DrimTokens.s16),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          border: Border.all(color: DrimColors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const DrimSignalMeter(rssi: -54),
                const SizedBox(width: 8),
                const Text(
                  '-54 dBm · Direct range',
                  style: DrimType.monoFigure,
                ),
                const Spacer(),
                Text(
                  'X25519',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: finish.accent,
                    fontFeatures: DrimType.tabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DrimTokens.s12),
            const Divider(height: 1, color: DrimColors.hairline),
            const SizedBox(height: DrimTokens.s12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: DrimColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: DrimColors.hairline),
                  ),
                  child: const Text(
                    'M',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Mint',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkPrimary,
                            ),
                          ),
                          SizedBox(width: 6),
                          Text(
                            '#8F2C1A',
                            style: DrimType.meta,
                          ),
                          Spacer(),
                          Text(
                            '21:40',
                            style: DrimType.meta,
                          ),
                        ],
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Meet by sound booth B after the encore',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: DrimColors.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
