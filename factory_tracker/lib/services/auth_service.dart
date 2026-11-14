import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';

/// Uploading needs a signed-in admin and there isn't one (never signed in,
/// signed out, or the saved login is no longer valid).
class SignInRequired implements Exception {
  const SignInRequired();
}

/// The account signed in fine but is not an admin.
class NotAnAdmin implements Exception {
  const NotAnAdmin();
}

/// The app is used by an admin signed in with their own account. Nothing is
/// stored in the app itself: Supabase keeps the login on the phone and renews
/// it, so signing in is needed once.
class AuthService {
  SupabaseClient get _client => Supabase.instance.client;

  bool get hasSession => _client.auth.currentSession != null;

  String? get email => _client.auth.currentUser?.email;

  static bool _isAdmin(User? user) => user?.appMetadata['app_role'] == 'admin';

  /// Needs internet. Throws [NotAnAdmin] for a non-admin account and
  /// [AuthException] for wrong credentials or no connection.
  Future<void> signIn(String email, String password) async {
    final response = await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    if (!_isAdmin(response.user)) {
      await _dropSession();
      throw const NotAnAdmin();
    }
    await LocalDb.setMeta('signed_out', '0');
  }

  /// Works offline. Submissions still waiting on the phone are kept and go
  /// up after the next sign-in.
  Future<void> signOut() async {
    await LocalDb.setMeta('signed_out', '1');
    await _dropSession();
  }

  Future<bool> get signedOutOnPurpose async =>
      await LocalDb.getMeta('signed_out') == '1';

  /// Makes sure there is a valid admin login before syncing. Throws
  /// [SignInRequired] if the user has to sign in again, or a network error
  /// if the login could not be renewed because there is no connection.
  Future<void> ensureSession() async {
    final session = _client.auth.currentSession;
    if (session == null || !_isAdmin(session.user)) {
      throw const SignInRequired();
    }
    if (!session.isExpired) return;

    try {
      await _client.auth.refreshSession();
    } on AuthRetryableFetchException {
      rethrow; // no connection: try again later, keep the login
    } on AuthException {
      throw const SignInRequired(); // login revoked or account removed
    }
    if (_client.auth.currentSession == null) throw const SignInRequired();
  }

  Future<void> _dropSession() async {
    try {
      // Removes the saved login first, then tells the server; the second
      // part fails offline, which is fine.
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  }
}
