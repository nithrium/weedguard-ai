import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/errors/app_error.dart';
import '../../data/auth_repository.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _otpFormKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  bool _loading = false;
  bool _sent = false;
  bool _resetDone = false;
  bool _obscurePass = true;
  bool _autofillDialogOpen = false;
  String? _lastPromptedOtp;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _sent && !_resetDone) {
      _checkClipboardForOtp();
    }
  }

  String? _extractOtp(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final match = RegExp(r'\b(\d{6,8})\b').firstMatch(raw.trim());
    return match?.group(1);
  }

  Future<void> _checkClipboardForOtp() async {
    if (_autofillDialogOpen || !mounted) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final code = _extractOtp(data?.text);
      if (code == null || !mounted) return;
      if (code == _otpCtrl.text.trim() || code == _lastPromptedOtp) return;

      _lastPromptedOtp = code;
      _autofillDialogOpen = true;

      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.auto_fix_high_rounded, color: Color(0xFF1B5E20), size: 22),
              SizedBox(width: 8),
              Text(
                'OTP Code Found',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          content: Text(
            'Use $code to auto-fill your password reset code?',
            style: const TextStyle(fontSize: 14, color: Color(0xFF2E4736), height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF5C6B60))),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Auto-Fill', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

      _autofillDialogOpen = false;
      if (accepted == true && mounted) {
        setState(() {
          _otpCtrl.text = code;
          _error = null;
        });
      }
    } catch (_) {
      _autofillDialogOpen = false;
    }
  }

  Future<void> _pasteOtpFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final code = _extractOtp(data?.text);
    if (!mounted) return;
    if (code != null) {
      setState(() {
        _otpCtrl.text = code;
        _error = null;
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No 6–8 digit code found in clipboard')),
      );
    }
  }

  Future<void> _sendCode() async {
    await AuthRepository(Supabase.instance.client)
        .sendPasswordResetEmail(_emailCtrl.text.trim());
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; });
    try {
      await _sendCode();
      if (mounted) setState(() => _sent = true);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to send reset code. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _verifyAndReset() async {
    if (!_otpFormKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; });
    try {
      await AuthRepository(Supabase.instance.client).verifyRecoveryOtpAndResetPassword(
        email: _emailCtrl.text.trim(),
        token: _otpCtrl.text.trim(),
        newPassword: _newPassCtrl.text,
      );
      if (mounted) setState(() => _resetDone = true);
    } on AppError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Invalid or expired code. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Background image ──────────────────────────────────────────
          Image.asset('assets/images/login_bg.png', fit: BoxFit.cover),

          // ── Light green tint overlay (matches template) ───────────────
          Container(color: const Color(0x22A5D6A7)),

          SafeArea(
            child: _resetDone
                ? _buildSuccessState(context)
                : (_sent ? _buildOtpResetState(context) : _buildFormState(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildFormState(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: screenH * 0.030),

            // ── Top bar ───────────────────────────────────────────────
            Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(Icons.arrow_back, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 14),
                // app icon
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset('assets/images/app_icon.png', width: 38, height: 38, fit: BoxFit.cover),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: const TextSpan(
                        children: [
                          TextSpan(
                            text: 'WeedGuard ',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1B2B1B),
                            ),
                          ),
                          TextSpan(
                            text: 'AI',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF2E7D32),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Text(
                      'Healthier Crops. Smarter Decisions.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Color(0xFF2E4A2E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            SizedBox(height: screenH * 0.045),

            // ── Card ──────────────────────────────────────────────────
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF81C784), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.10),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.55),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [

                          // ── Header: lock icon + title ─────────────
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withOpacity(0.80),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.08),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.lock_outline,
                                    color: Color(0xFF1B5E20), size: 24),
                              ),
                              const SizedBox(width: 14),
                              const Text(
                                'Reset password',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF1B2B1B),
                                ),
                              ),
                            ],
                          ),

                          // ── Green underline ───────────────────────
                          Padding(
                            padding: const EdgeInsets.only(top: 16, bottom: 20),
                            child: Container(
                              height: 3,
                              width: 40,
                              decoration: BoxDecoration(
                                color: const Color(0xFF2E7D32),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),

                          // ── Heading ───────────────────────────────
                          const Text(
                            'Forgot your password?',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF1B2B1B),
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            "Enter your email and we'll send a verification code.",
                            style: TextStyle(
                              fontSize: 14,
                              color: Color(0xFF3E5C3E),
                              fontWeight: FontWeight.w500,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 24),

                          // ── Error banner ──────────────────────────
                          if (_error != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFEF9A9A)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline,
                                      color: Color(0xFFC62828), size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(_error!,
                                        style: const TextStyle(
                                            color: Color(0xFFC62828), fontSize: 12)),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // ── Email field ───────────────────────────
                          TextFormField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Color(0xFF1B2B1B),
                              fontWeight: FontWeight.w500,
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'Email is required';
                              if (!v.contains('@')) return 'Enter a valid email';
                              return null;
                            },
                            decoration: InputDecoration(
                              hintText: 'Email address',
                              hintStyle: const TextStyle(
                                  color: Color(0xFF7A9A7A), fontSize: 14),
                              prefixIcon: const Icon(Icons.email_outlined,
                                  color: Color(0xFF4A7A4A), size: 20),
                              filled: true,
                              fillColor: Colors.white.withOpacity(0.85),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 16),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                    color: Color(0xFFB2DFDB), width: 1.2),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                    color: Color(0xFFB2DFDB), width: 1.2),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                    color: Color(0xFF2E7D32), width: 2),
                              ),
                              errorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                    color: Color(0xFFEF9A9A), width: 1.5),
                              ),
                              focusedErrorBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                    color: Color(0xFFEF9A9A), width: 2),
                              ),
                              errorStyle: const TextStyle(color: Color(0xFFC62828)),
                            ),
                          ),
                          const SizedBox(height: 20),

                          // ── Send reset link button ─────────────────
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2E7D32),
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    const Color(0xFF2E7D32).withOpacity(0.6),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 2,
                              ),
                              child: _loading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2.5, color: Colors.white),
                                    )
                                  : const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text('Send reset code',
                                            style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w800)),
                                        SizedBox(width: 8),
                                        Icon(Icons.arrow_forward, size: 18),
                                      ],
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

            SizedBox(height: screenH * 0.04),
          ],
        ),
      ),
    );
  }

  Widget _buildOtpResetState(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: screenH * 0.030),
            Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() { _sent = false; _error = null; }),
                  child: const Icon(Icons.arrow_back, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset('assets/images/app_icon.png', width: 38, height: 38, fit: BoxFit.cover),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Verify Code',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF1B2B1B)),
                ),
              ],
            ),
            SizedBox(height: screenH * 0.035),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF81C784), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.10),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.62),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Form(
                      key: _otpFormKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Enter verification code',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF1B2B1B)),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'We sent a verification code to ${_emailCtrl.text.trim()} (valid for 5 minutes). Check Inbox or Spam.',
                            style: const TextStyle(fontSize: 13, color: Color(0xFF3E5C3E), height: 1.45),
                          ),
                          const SizedBox(height: 18),
                          if (_error != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFEF9A9A)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline, color: Color(0xFFC62828), size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(_error!, style: const TextStyle(color: Color(0xFFC62828), fontSize: 12)),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _otpCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 8,
                            autofillHints: const [AutofillHints.oneTimeCode],
                            style: const TextStyle(fontSize: 16, letterSpacing: 4, fontWeight: FontWeight.w700, color: Color(0xFF1B2B1B)),
                            validator: (v) {
                              final len = v?.trim().length ?? 0;
                              if (len < 6 || len > 8) return 'Enter the 6 or 8-digit code';
                              return null;
                            },
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: 'Verification code (6–8 digits)',
                              prefixIcon: const Icon(Icons.pin_outlined, color: Color(0xFF4A7A4A), size: 20),
                              suffixIcon: TextButton.icon(
                                onPressed: _pasteOtpFromClipboard,
                                icon: const Icon(Icons.content_paste_rounded, size: 16, color: Color(0xFF1B5E20)),
                                label: const Text(
                                  'Paste',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1B5E20)),
                                ),
                              ),
                              filled: true,
                              fillColor: Colors.white.withOpacity(0.85),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _newPassCtrl,
                            obscureText: _obscurePass,
                            validator: (v) {
                              if (v == null || v.length < 6) return 'Password must be at least 6 characters';
                              return null;
                            },
                            decoration: InputDecoration(
                              hintText: 'New password',
                              prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF4A7A4A), size: 20),
                              suffixIcon: IconButton(
                                icon: Icon(_obscurePass ? Icons.visibility_off : Icons.visibility, color: const Color(0xFF4A7A4A)),
                                onPressed: () => setState(() => _obscurePass = !_obscurePass),
                              ),
                              filled: true,
                              fillColor: Colors.white.withOpacity(0.85),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _confirmPassCtrl,
                            obscureText: _obscurePass,
                            validator: (v) {
                              if (v != _newPassCtrl.text) return 'Passwords do not match';
                              return null;
                            },
                            decoration: InputDecoration(
                              hintText: 'Confirm new password',
                              prefixIcon: const Icon(Icons.lock_reset_rounded, color: Color(0xFF4A7A4A), size: 20),
                              filled: true,
                              fillColor: Colors.white.withOpacity(0.85),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _verifyAndReset,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2E7D32),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: _loading
                                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                                  : const Text('Update password', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Center(
                            child: TextButton(
                              onPressed: _loading
                                  ? null
                                  : () async {
                                      setState(() { _loading = true; _error = null; });
                                      try {
                                        await _sendCode();
                                        if (mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Reset code resent!')),
                                          );
                                        }
                                      } catch (e) {
                                        if (mounted) setState(() => _error = e.toString());
                                      } finally {
                                        if (mounted) setState(() => _loading = false);
                                      }
                                    },
                              child: const Text('Resend code', style: TextStyle(color: Color(0xFF1B5E20), fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF81C784), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.10),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF2E7D32).withOpacity(0.12),
                        border: Border.all(
                            color: const Color(0xFF2E7D32), width: 2),
                      ),
                      child: const Icon(Icons.mark_email_read_outlined,
                          size: 36, color: Color(0xFF2E7D32)),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Password updated!',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF1B2B1B),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Your password has been reset. You can now sign in with your new password.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Color(0xFF3E5C3E),
                        fontWeight: FontWeight.w500,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () => context.go('/login'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2E7D32),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 2,
                        ),
                        child: const Text('Back to sign in',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
