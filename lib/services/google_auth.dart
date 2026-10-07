import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

abstract interface class DriveCredentials {
  String? get email;
  Future<String> token({String? invalidToken});
}

class GoogleAuth extends ChangeNotifier implements DriveCredentials {
  static const scopes = ['https://www.googleapis.com/auth/drive.file'];
  static const webClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const iosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  GoogleSignInAccount? _account;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _subscription;
  String? initializationError;
  bool busy = false;
  bool get configured =>
      webClientId.isNotEmpty && (!Platform.isIOS || iosClientId.isNotEmpty);
  @override
  String? get email => _account?.email;

  Future<void> initialize() async {
    if (!configured) return;
    try {
      await GoogleSignIn.instance.initialize(
        serverClientId: webClientId,
        clientId: Platform.isIOS ? iosClientId : null,
      );
      _subscription = GoogleSignIn.instance.authenticationEvents.listen(
        (event) {
          switch (event) {
            case GoogleSignInAuthenticationEventSignIn(:final user):
              _account = user;
            case GoogleSignInAuthenticationEventSignOut():
              _account = null;
          }
          notifyListeners();
        },
        onError: (Object error) {
          initializationError = error.toString();
          notifyListeners();
        },
      );
      _account = await GoogleSignIn.instance.attemptLightweightAuthentication();
    } catch (e) {
      initializationError = e.toString();
    }
    notifyListeners();
  }

  Future<void> connect() async {
    if (!configured) {
      throw StateError(
        'Koneksi Google belum disiapkan pada build ini. Mode offline tetap dapat digunakan.',
      );
    }
    busy = true;
    notifyListeners();
    try {
      _account = await GoogleSignIn.instance.authenticate(scopeHint: scopes);
      await _account!.authorizationClient.authorizeScopes(scopes);
      initializationError = null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  @override
  Future<String> token({String? invalidToken}) async {
    final account = _account;
    if (account == null) throw const DriveAuthRequired();
    if (invalidToken != null) {
      await account.authorizationClient.clearAuthorizationToken(
        accessToken: invalidToken,
      );
    }
    final authorization = await account.authorizationClient
        .authorizationForScopes(scopes);
    if (authorization == null) throw const DriveAuthRequired();
    return authorization.accessToken;
  }

  Future<void> signOut() async {
    await GoogleSignIn.instance.signOut();
    _account = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

class DriveAuthRequired implements Exception {
  const DriveAuthRequired();
  @override
  String toString() =>
      'Hubungkan kembali akun Google untuk melanjutkan upload.';
}
