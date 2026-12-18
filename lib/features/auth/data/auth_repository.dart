import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_error.dart';

class AuthRepository {
  final SupabaseClient _client;
  AuthRepository(this._client);

  User? get currentUser => _client.auth.currentUser;
  Session? get currentSession => _client.auth.currentSession;
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Future<void> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {'full_name': fullName},
      );
      if (response.user == null) {
        throw const AuthError('Sign up failed. Please try again.');
      }
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const AuthError();
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const NetworkError();
    }
  }

  /// Native Android/iOS Google Sign-In using GoogleSignIn + Supabase signInWithIdToken.
  /// Works seamlessly for both Login (existing users) and Sign Up (new users).
  /// Returns true if signed in, false if the user cancelled the picker.
  Future<bool> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        await _client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: 'io.supabase.weedguard://login-callback/',
        );
        return true;
      }

      final googleSignIn = GoogleSignIn(
        serverClientId: AppConstants.googleWebClientId,
        scopes: const ['email', 'profile'],
      );

      // Always clear any cached Google account selection so the native account
      // chooser appears every time after sign-out or when switching accounts.
      try {
        await googleSignIn.signOut();
      } catch (_) {}

      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        // User dismissed the native account picker
        return false;
      }

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      final accessToken = googleAuth.accessToken;

      if (idToken == null) {
        throw const AuthError('Google sign-in did not return an ID token. Check Web Client ID & SHA-1.');
      }

      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );
      return true;
    } on PlatformException catch (e) {
      debugPrint('[AuthRepository] Native GoogleSignIn PlatformException (${e.code}: ${e.message})');
      if (e.code == 'sign_in_canceled') {
        return false;
      }
      throw AuthError(
        'Google Sign-In failed (${e.code}): ${e.message ?? 'unknown'}. Ensure APK SHA-1 (58:F5:14:63:B5:74:5B:73:32:38:01:4B:10:46:4F:C0:BB:33:18:EE) matches Google Cloud Android client.',
      );
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } on AuthError {
      rethrow;
    } catch (e) {
      throw AuthError('Google sign-in failed ($e). Please check your network and Google Play Services.');
    }
  }

  /// Sends OTP to phone. Phone must be in E.164 format e.g. +919876543210
  Future<void> sendPhoneOtp({required String phone}) async {
    try {
      await _client.auth.signInWithOtp(phone: phone);
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const NetworkError();
    }
  }

  /// Verifies OTP and signs in. Returns true on success.
  Future<void> verifyPhoneOtp({required String phone, required String token}) async {
    try {
      await _client.auth.verifyOTP(
        phone: phone,
        token: token,
        type: OtpType.sms,
      );
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const NetworkError();
    }
  }

  /// Check if phone is already registered (has a profile row).
  Future<bool> isPhoneRegistered({required String phone}) async {
    try {
      final result = await _client
          .from('profiles')
          .select('id')
          .eq('phone', phone)
          .maybeSingle();
      return result != null;
    } catch (_) {
      // If profiles table doesn't exist or query fails, allow attempt
      return true;
    }
  }

  /// Sign up with phone OTP flow – sends OTP for registration.
  Future<void> sendPhoneOtpForSignUp({
    required String phone,
    required String fullName,
  }) async {
    try {
      await _client.auth.signInWithOtp(
        phone: phone,
        data: {'full_name': fullName},
      );
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const NetworkError();
    }
  }

  Future<void> signOut() async {
    try {
      try {
        await GoogleSignIn(
          serverClientId: AppConstants.googleWebClientId,
        ).signOut();
      } catch (_) {}
      await _client.auth.signOut();
    } catch (_) {
      throw const AuthError('Sign out failed.');
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email);
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } catch (_) {
      throw const NetworkError();
    }
  }

  Future<void> verifyRecoveryOtpAndResetPassword({
    String? email,
    String? phone,
    required String token,
    required String newPassword,
  }) async {
    try {
      if (phone != null && phone.isNotEmpty) {
        await _client.auth.verifyOTP(
          phone: phone,
          token: token,
          type: OtpType.sms,
        );
      } else if (email != null && email.isNotEmpty) {
        await _client.auth.verifyOTP(
          email: email,
          token: token,
          type: OtpType.recovery,
        );
      } else {
        throw const AuthError('Email or phone number is required.');
      }
      await _client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
    } on AuthException catch (e) {
      throw AuthError(e.message);
    } on AuthError {
      rethrow;
    } catch (_) {
      throw const NetworkError();
    }
  }
}
