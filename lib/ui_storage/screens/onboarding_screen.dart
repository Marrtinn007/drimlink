import 'package:flutter/material.dart';

import '../controller/drim_controller.dart';
import '../theme/drim_theme.dart';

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
      setState(() => _error = 'Enter a nickname (at least 2 characters).');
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
          _error = 'Failed to generate identity: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [
                            DrimColors.violetPrimary,
                            DrimColors.cyanAccent,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: DrimColors.cyanAccent.withAlpha(65),
                            blurRadius: 28,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.hub_rounded,
                        size: 42,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'DrimLink',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      color: DrimColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Offline Encrypted Mesh Chat for Concerts, Festivals & Zero-Signal Crowds.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: DrimColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 32),
                  _buildFeatureRow(
                    icon: Icons.bluetooth_connected_rounded,
                    title: '100% Offline via Bluetooth LE',
                    subtitle: 'Works in Airplane Mode with zero Wi-Fi or SIM.',
                  ),
                  const SizedBox(height: 14),
                  _buildFeatureRow(
                    icon: Icons.enhanced_encryption_rounded,
                    title: 'X25519 + ChaCha20-Poly1305',
                    subtitle: 'Keys are generated on-device and never leave.',
                  ),
                  const SizedBox(height: 14),
                  _buildFeatureRow(
                    icon: Icons.qr_code_scanner_rounded,
                    title: 'Instant QR Pairing',
                    subtitle: 'Scan a friend face-to-face to verify keys.',
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'CHOOSE YOUR DISPLAY HANDLE',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: DrimColors.cyanAccent,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _nameCtrl,
                    maxLength: 24,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _creating ? null : _submit(),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g. Neo, Mint, StageLeft',
                      counterText: '',
                      errorText: _error,
                      prefixIcon: const Icon(
                        Icons.alternate_email_rounded,
                        color: DrimColors.cyanAccent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _creating ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: DrimColors.cyanAccent,
                      foregroundColor: const Color(0xFF05131A),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _creating
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Color(0xFF05131A),
                            ),
                          )
                        : const Text(
                            'Generate Keypair & Enter DrimLink',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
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

  Widget _buildFeatureRow({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DrimColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DrimColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: DrimColors.cyanAccent.withAlpha(26),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: DrimColors.cyanAccent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: DrimColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: DrimColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
