// The signed-in account for the app (spec/sync.md SY-A-4…5, SY-S-6…7): the persisted session,
// the sync engine, and what starts a sync (changes, a timer, the realtime socket).

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../data/store.dart';

import 'package:atlas_client/account.dart' as acct;
import 'package:atlas_client/account.dart' show AccountSession;
import 'package:atlas_client/api.dart';

import 'attachment_remote.dart';

import 'package:atlas_client/crypto/api_token.dart';
import 'package:atlas_client/engine.dart';
import 'package:atlas_client/sharing.dart';

import 'passkey_platform.dart';

import 'package:atlas_client/passkeys.dart';

import 'state_store.dart';
import 'mapping.dart';
import 'device_identity.dart';
import 'net_probe.dart';
import 'session_vault.dart';
import 'todo_sync.dart';
import '../core/activity.dart' show effectiveActivityRetention;
import '../core/attachments.dart' show defaultMaxBlobBytes;

/// A server named at build time (`--dart-define=ATLAS_SERVER=…`).
const _buildServer = String.fromEnvironment('ATLAS_SERVER');

/// The server the sign-in screen suggests: one named at build time; on the web, the page's own
/// origin (a server serving the web app answers the API there too, as for the React Native web
/// build); in a debug build, core's local `dev` server on :8080 (the Android emulator reaches the
/// host as 10.0.2.2). Other release builds suggest none, as atlas-todo ships no server address.
String suggestedServer() {
  if (_buildServer.isNotEmpty) return _buildServer;
  if (kIsWeb && !kDebugMode) return Uri.base.origin;
  if (!kDebugMode) return '';
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://localhost:8080';
}

/// SY-A-1b: the invite code an admin's invite link (web, `/signup?invite=<code>`) carries, or ''.
String inviteFromLink() =>
    kIsWeb ? (Uri.base.queryParameters['invite'] ?? '').trim() : '';

/// SY-U-1: what the sync badge says.
enum SyncStatus {
  local,
  syncing,
  synced,
  offline,
  unreachable,
  slow,
  updateRequired,
  error,
}

/// SY-A-16: the server address is plain http off this device.
class InsecureServer implements Exception {
  const InsecureServer();
  @override
  String toString() => 'insecure server';
}

/// SY-A-14: the server cannot serve this app.
class ServerIncompatible implements Exception {
  const ServerIncompatible(this.why);
  final ServerIncompatibility why;
  @override
  String toString() => 'server incompatible: ${why.name}';
}

class AccountController extends ChangeNotifier {
  AccountController(this.store);

  static const _sessionKey = 'atlas.account.v1';
  static const _serverKey = 'atlas.server';
  static const _passwordCheckKey = 'atlas.password_check.v1';

  final AppStore store;

  /// SY-P: this platform's passkeys (null where it has none).
  PasskeyAuthenticator? passkeys = platformPasskeyAuthenticator();

  /// SY-S-12: where the sync state is kept.
  SyncStateStore stateStore = SyncStateStore.platform();

  /// SY-A-17: where the session and the password check are kept.
  SessionVault vault = SessionVault.platform();

  /// SY-A-17: [key] from the vault; a plain copy from an earlier build moves in once.
  Future<String?> _kept(String key) async {
    final v = await vault.read(key);
    if (v != null) return v;
    final sp = await SharedPreferences.getInstance();
    final old = sp.getString(key);
    if (old == null) return null;
    // Where the vault keeps nothing past the page, the plain copy stays for next time.
    if (!await vault.durable) return old;
    await vault.write(key, old);
    await sp.remove(key);
    return old;
  }

  String server = '';
  AccountSession? session;
  SyncEngine? engine;

  /// SH: shared projects, while signed in.
  SharingService? sharing;
  AtlasApi? _api;

  /// The recovery phrase of a sign-up, until the user confirms writing it down.
  String? recoveryPhrase;

  /// Whether the last sign-in was to an account that already existed (OB-2 closes the wizard).
  bool joinedExisting = false;

  /// SY-A-4b: the server ended the session (a refused refresh); shown until the next sign-in.
  bool signedOutByServer = false;
  static const _signedOutKey = 'atlas.signedOutByServer';

  /// SY-A-4b: the email of the session the server ended, to fill in when signing in again.
  String? signedOutEmail;
  static const _signedOutEmailKey = 'atlas.signedOutEmail';

  /// SY-A-4b: the server just ended the session while the app is open: the app offers to sign in
  /// again once. Whoever offers it sets this back.
  bool offerSignIn = false;

  Timer? _debounce;
  Timer? _periodic;
  WebSocketChannel? _socket;
  StreamSubscription? _socketSub;
  Timer? _reconnect;
  bool _disposed = false;
  int _sessionGen = 0;

  bool get signedIn => session != null;

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    server = sp.getString(_serverKey) ?? suggestedServer();
    signedOutByServer = sp.getBool(_signedOutKey) ?? false;
    signedOutEmail = sp.getString(_signedOutEmailKey);
    String? raw;
    try {
      raw = await _kept(_sessionKey);
    } on Object catch (e) {
      debugPrint('could not read the session: $e');
    }
    if (raw != null) {
      try {
        final s = AccountSession.fromJson(jsonDecode(raw) as Map);
        final state =
            await _keptState(s) ??
            SyncState(userId: s.userId, node: s.deviceId);
        if (_disposed) return;
        // SY-S-16: the data is gone but the sync state is not; rebuild it from the server instead
        // of reading its absence as deletes.
        final lost = store.dataMissing && state.baseline.isNotEmpty;
        if (lost) {
          _rebuildLost(state);
          store.applySynced({'version': 1});
        }
        _start(s, state);
      } catch (e) {
        debugPrint('could not restore the session: $e');
        await vault.delete(_sessionKey);
      }
    } else if (store.dataMissing) {
      await _keepLost();
    }
    if (_disposed) return;
    notifyListeners();
  }

  /// SY-S-16: [state] without what it last saw of the data, to take that from the server again. The
  /// settings count as known, so this device's defaults don't replace the account's (SY-M-6).
  void _rebuildLost(SyncState state) {
    state.baseline = {preferencesId: _ownPreferences()};
    state.resetPending = true;
  }

  /// SY-S-16, signed out: the sync state kept for signing back in (SY-A-4b) goes on without the data
  /// that was lost.
  Future<void> _keepLost() async {
    try {
      final raw = await stateStore.read();
      if (raw == null) return;
      final state = SyncState.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
      if (state.baseline.isEmpty) return;
      _rebuildLost(state);
      await stateStore.write(jsonEncode(state.toJson()));
    } on Object catch (e) {
      debugPrint('could not update the sync state: $e');
    }
  }

  MappedEntity _ownPreferences() =>
      MappedEntity('preference', prefsToWire(store.prefs.toJson()));

  Future<void> setServer(String url) async {
    server = url.trim().replaceAll(RegExp(r'/+$'), '');
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_serverKey, server);
    notifyListeners();
  }

  static const _insecureKey = 'atlas.insecureServers';

  /// SY-A-16: whether [u] may be used over plain http: on this device or the emulator's host, or
  /// once the user allowed that address.
  static bool _plainHttpOk(Uri u, Set<String> allowed) {
    if (u.scheme != 'http') return true;
    final h = u.host;
    if (h == 'localhost' ||
        h == '::1' ||
        h == '[::1]' ||
        h == '10.0.2.2' ||
        RegExp(r'^127(\.\d{1,3}){3}$').hasMatch(h)) {
      return true;
    }
    return allowed.contains(u.origin);
  }

  /// SY-A-16: allows the current server over plain http on this device.
  Future<void> allowInsecureServer() async {
    final sp = await SharedPreferences.getInstance();
    final u = Uri.tryParse(server);
    if (u == null) return;
    await sp.setStringList(
      _insecureKey,
      {...?sp.getStringList(_insecureKey), u.origin}.toList(),
    );
  }

  /// A client for signing in: refuses plain http off this device unless allowed (SY-A-16).
  Future<AtlasApi> _signInApi() async {
    final u = Uri.tryParse(server);
    if (u != null) {
      final sp = await SharedPreferences.getInstance();
      final allowed = {...?sp.getStringList(_insecureKey)};
      if (!_plainHttpOk(u, allowed)) throw const InsecureServer();
    }
    return _newApi();
  }

  AtlasApi _newApi() => AtlasApi(
    server,
    onTokens: (t) {
      final s = session;
      if (s == null) return;
      s
        ..accessToken = t.access
        ..refreshToken = t.refresh;
      unawaited(_saveSession());
    },
    onAuthExpired: () => unawaited(_endedByServer()),
  );

  /// SY-A-1, SY-S-7: a new account; the data on this device becomes the account's.
  Future<void> signUp({
    required String email,
    required String password,
    String displayName = '',
    String? invite,
  }) async {
    final api = await _signInApi();
    await _checkServer(api);
    final r = await acct.signUp(
      api,
      email: email,
      password: password,
      displayName: displayName,
      invite: _invite(invite),
      deviceName: await deviceName(),
      installKey: await installKey(),
    );
    recoveryPhrase = r.recoveryPhrase;
    await _begin(api, r.session, keepLocal: true);
  }

  /// SY-A-2, SY-S-7: an existing account. When this device holds data, [askMerge] (given how many
  /// items) decides whether it merges into the account (true) or is discarded; without it the
  /// account's data replaces this device's. The account keeps its own settings either way.
  /// SY-A-12b: [restore] cancels the scheduled deletion of the account as it signs in.
  Future<void> signIn({
    required String email,
    required String password,
    Future<bool> Function(int count)? askMerge,
    bool restore = false,
  }) async {
    final api = await _signInApi();
    await _checkServer(api);
    final s = await acct.signIn(
      api,
      email: email,
      password: password,
      deviceName: await deviceName(),
      installKey: await installKey(),
      restore: restore,
    );
    await _begin(
      api,
      s,
      keepLocal: await _resumes(s) || await _merge(askMerge),
      newAccount: false,
    );
  }

  /// SY-PK-2: signs in with a passkey (any of this device's, or one of [email]'s), as [signIn].
  Future<void> signInWithPasskey({
    String? email,
    Future<bool> Function(int count)? askMerge,
  }) async {
    final auth = passkeys;
    if (auth == null) throw const PasskeyUnavailable();
    final api = await _signInApi();
    await _checkServer(api);
    final s = await acct.signInWithPasskey(
      api,
      auth,
      email: email,
      deviceName: await deviceName(),
      installKey: await installKey(),
    );
    await _begin(
      api,
      s,
      keepLocal: await _resumes(s) || await _merge(askMerge),
      newAccount: false,
    );
  }

  /// SY-PK-3: the account's passkeys.
  Future<List<Map>> listPasskeys() async =>
      await _api?.listPasskeys() ?? const [];

  /// SY-PK-5: proof that it is the account holder: the [password], or without one a passkey.
  Future<acct.OwnerProof> _prove(String? password) async {
    final api = _api, s = session;
    if (api == null || s == null) throw StateError('signed out');
    if (password != null) return acct.proveWithPassword(api, s, password);
    final auth = passkeys;
    if (auth == null) throw const PasskeyUnavailable();
    return acct.proveWithPasskey(api, s, auth);
  }

  /// DT-2, SY-PK-5: a passkey-only account confirms it is the owner (before a plaintext export)
  /// with a single-use passkey re-authentication. Throws when it is cancelled or refused.
  Future<void> verifyPasskey() async {
    await _prove(null);
  }

  /// SY-PK-5: whether the account has a password (a passkey-only one confirms with a passkey).
  Future<bool> hasPassword() async {
    final me = await _api?.me();
    final user = me?['user'] is Map ? me!['user'] as Map : me;
    return user?['has_password'] != false;
  }

  /// SY-PK-1: a new passkey on this device; [password] (or else a passkey) proves it is the owner.
  Future<void> addPasskey({String? password, String? name}) async {
    final api = _api, s = session, auth = passkeys;
    if (api == null || s == null) return;
    if (auth == null) throw const PasskeyUnavailable();
    await acct.addPasskey(api, s, auth, await _prove(password), name: name);
  }

  Future<void> renamePasskey(String id, String name) async =>
      _api?.renamePasskey(id, name.trim());

  Future<void> removePasskey(String id, {String? password}) async {
    final api = _api;
    if (api == null) return;
    await acct.removePasskey(api, id, await _prove(password));
  }

  /// SY-PK-5: makes the account passkey-only.
  Future<void> removePassword({String? password}) async {
    final api = _api;
    if (api == null) return;
    await acct.removePassword(api, await _prove(password));
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_passwordCheckKey);
    await vault.delete(_passwordCheckKey);
  }

  /// SY-A-1b: a blank code is no code.
  static String? _invite(String? code) =>
      code == null || code.trim().isEmpty ? null : code.trim();

  /// SY-PK-4: a new account whose passkey (on this device) signs in and unlocks it; no password.
  Future<void> signUpWithPasskey({
    required String email,
    String displayName = '',
    String? passkeyName,
    String? invite,
  }) async {
    final auth = passkeys;
    if (auth == null) throw const PasskeyUnavailable();
    final api = await _signInApi();
    await _checkServer(api);
    final r = await acct.signUp(
      api,
      email: email,
      displayName: displayName,
      invite: _invite(invite),
      passkey: auth,
      passkeyName: passkeyName,
      deviceName: await deviceName(),
      installKey: await installKey(),
    );
    recoveryPhrase = r.recoveryPhrase;
    await _begin(api, r.session, keepLocal: true);
  }

  /// SY-A-6: back into an account with its recovery phrase and a new password.
  Future<void> recover({
    required String email,
    required String phrase,
    required String newPassword,
    Future<bool> Function(int count)? askMerge,
  }) async {
    final api = await _signInApi();
    await _checkServer(api);
    final s = await acct.recoverAccount(
      api,
      email: email,
      phrase: phrase,
      newPassword: newPassword,
      deviceName: await deviceName(),
      installKey: await installKey(),
    );
    await _begin(
      api,
      s,
      keepLocal: await _resumes(s) || await _merge(askMerge),
      newAccount: false,
    );
  }

  /// SY-A-14: refuses a server too old for this app or without it. One that cannot be asked
  /// (offline, an error page) is left to the sign-in itself to report.
  Future<void> _checkServer(AtlasApi api) async {
    final ServerDiscovery d;
    try {
      d = await api.discovery();
    } on NetworkError {
      return;
    } on ApiError {
      return;
    }
    // A server without the route cannot say what it speaks: the sign-in itself reports that.
    if (d.legacy) return;
    final why = d.incompatibility();
    if (why != null) throw ServerIncompatible(why);
  }

  final _discovered = <String, ServerDiscovery?>{};

  /// SY-A-14: what the server at [url] offers, asked once per address; null when it cannot be
  /// asked (offline, not an address).
  Future<ServerDiscovery?> discover(String url) async {
    final key = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (key.isEmpty) return null;
    if (_discovered.containsKey(key)) return _discovered[key];
    try {
      final d = await AtlasApi(key).discovery();
      return _discovered[key] = d;
    } catch (_) {
      return null;
    }
  }

  /// How many items this device holds (tasks, projects, habits and the like).
  int get localItemCount => entitiesOfData(store.dataJson()).length;

  /// SY-A-4b: the sync state this device kept for [s]'s account, now under [s]'s device.
  Future<SyncState?> _keptState(AccountSession s) async {
    try {
      final raw = await stateStore.read();
      if (raw == null) return null;
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      if (j['userId'] != s.userId) return null;
      return SyncState.fromJson({...j, 'node': s.deviceId});
    } on Object catch (e) {
      debugPrint('could not read the sync state: $e');
      return null;
    }
  }

  /// SY-A-4b: signing back in to the account whose sync state this device kept goes on from it.
  Future<bool> _resumes(AccountSession s) async => await _keptState(s) != null;

  Future<bool> _merge(Future<bool> Function(int count)? ask) async {
    final n = localItemCount;
    return n > 0 && ask != null && await ask(n);
  }

  /// DT-2: checks the signed-in account's password (before a plaintext export); offline, against
  /// the check kept from the last time online.
  Future<bool> verifyPassword(String password) async {
    final s = session, api = _api;
    if (s == null || api == null) return true;
    Map<String, Object?>? check;
    try {
      check = await _refreshPasswordCheck(api, s);
    } on NetworkError {
      check = await _keptPasswordCheck(s);
      if (check == null) rethrow;
    }
    return acct.checkPassword(check, s, password);
  }

  /// Fetches the password check and keeps it for offline use (DT-2).
  Future<Map<String, Object?>> _refreshPasswordCheck(
    AtlasApi api,
    AccountSession s,
  ) async {
    final check = await acct.passwordCheck(api, s);
    await vault.write(
      _passwordCheckKey,
      jsonEncode({'user': s.userId, 'check': check}),
    );
    return check;
  }

  Future<Map<String, Object?>?> _keptPasswordCheck(AccountSession s) async {
    final raw = await _kept(_passwordCheckKey);
    if (raw == null) return null;
    final j = jsonDecode(raw) as Map;
    if (j['user'] != s.userId) return null;
    return (j['check'] as Map).cast<String, Object?>();
  }

  /// SY-T-1: the account's API tokens, newest first.
  Future<List<Map>> listApiTokens() async {
    final api = _api;
    if (api == null) return const [];
    return (await api.listApiTokens())..sort(
      (a, b) => ((b['created_at'] as num?) ?? 0).compareTo(
        (a['created_at'] as num?) ?? 0,
      ),
    );
  }

  /// SY-T-1: a new token named [name], carrying wrapped copies of this account's keys; returns the
  /// token string, which is shown once and never stored.
  Future<String> createApiToken(String name) async {
    final s = session, api = _api;
    if (s == null || api == null) throw StateError('signed out');
    final parts = generateApiToken();
    await api.createApiToken({
      'id': parts.id,
      'name': name.trim(),
      'auth': deriveApiTokenKeys(parts).auth,
      ...await wrapKeysForApiToken(
        parts,
        s.userId,
        dek: s.dek,
        privateKey: s.privateKey,
      ),
    });
    return formatApiToken(parts);
  }

  Future<void> revokeApiToken(String id) async => _api?.revokeApiToken(id);

  /// SY-A-10: the account's signed-in devices, this one first.
  Future<List<Map>> listSessions() async {
    final api = _api;
    if (api == null) return const [];
    final list = [for (final x in await api.sessions()) x as Map];
    list.sort((a, b) {
      if ((a['current'] == true) != (b['current'] == true)) {
        return a['current'] == true ? -1 : 1;
      }
      return ((b['last_used_at'] as num?) ?? 0).compareTo(
        (a['last_used_at'] as num?) ?? 0,
      );
    });
    return list;
  }

  Future<void> revokeSession(String deviceId) async =>
      _api?.revokeSession(deviceId);
  Future<void> renameSession(String deviceId, String name) async =>
      _api?.renameSession(deviceId, name.trim());
  Future<void> revokeOtherSessions() async => _api?.revokeOtherSessions();

  /// SY-A-11: a new recovery phrase, put in [recoveryPhrase] to be shown once.
  Future<void> replaceRecoveryPhrase({String? password}) async {
    final s = session, api = _api;
    if (s == null || api == null) return;
    recoveryPhrase = await acct.replaceRecoveryPhrase(
      api,
      s,
      await _prove(password),
    );
    notifyListeners();
  }

  /// SY-A-12: schedules the account for deletion, signs out, and clears this device's copy of
  /// its data (synced or not).
  Future<void> deleteAccount({String? password}) async {
    final s = session, api = _api;
    if (s == null || api == null) return;
    await acct.deleteAccount(api, s, await _prove(password));
    await signOut(serverToo: false);
    await store.forgetAccountData();
  }

  /// SY-A-7: a new password for the signed-in account.
  Future<void> changePassword({
    required String current,
    required String next,
  }) async {
    final s = session, api = _api;
    if (s == null || api == null) return;
    await acct.changePassword(api, s, current: current, next: next);
    try {
      await _refreshPasswordCheck(api, s);
    } on Object {
      // Best effort: refreshed on the next online verifyPassword too.
    }
  }

  Future<void> _begin(
    AtlasApi api,
    AccountSession s, {
    required bool keepLocal,
    bool newAccount = true,
  }) async {
    _stop();
    final gen = _sessionGen;
    _api = api;
    final kept = keepLocal ? await _keptState(s) : null;
    if (_disposed || gen != _sessionGen) return;
    final state = kept ?? SyncState(userId: s.userId, node: s.deviceId);
    // The account's data replaces the device's unless it merges in.
    if (!keepLocal) {
      store.applySynced(const {
        'version': 1,
        'members': <Object?>[],
      }, keepUnreleased: false);
      store.attachmentService?.clearMemory();
    }
    // An existing account keeps its settings: this device's count as already known (SY-M-6).
    if (!newAccount && kept == null) {
      state.baseline[preferencesId] = _ownPreferences();
    }
    joinedExisting = !newAccount;
    if (signedOutByServer) {
      signedOutByServer = false;
      offerSignIn = false;
      signedOutEmail = null;
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_signedOutKey);
      await sp.remove(_signedOutEmailKey);
      if (_disposed || gen != _sessionGen) return;
    }
    session = s;
    store.actorId = s.userId;
    await _saveSession();
    if (_disposed || gen != _sessionGen) return;
    _start(s, state, api: api);
    notifyListeners();
    // DT-2: kept for an export made offline later (a passkey-only account has no password slot).
    unawaited(
      _refreshPasswordCheck(api, s).then((_) {}, onError: (Object _) {}),
    );
  }

  void confirmRecoveryPhrase() {
    recoveryPhrase = null;
    notifyListeners();
  }

  void _start(AccountSession s, SyncState state, {AtlasApi? api}) {
    final gen = ++_sessionGen;
    bool live() => !_disposed && gen == _sessionGen;
    session = s;
    store.actorId = s.userId;
    server = s.server;
    _api = api ?? (_newApi()..setTokens(s.accessToken, s.refreshToken));
    final ring = s.keyring();
    engine = SyncEngine(
      host: TodoSyncHost(store, live: live),
      api: _api!,
      keyring: ring,
      state: state,
      save: (state) => _saveState(state, live),
    )..addListener(_onEngine);
    // SH-1: project keys are fetched and opened in each round (and after membership changes).
    sharing = SharingService(api: _api!, engine: engine!, session: s);
    engine!.hydrateKeys = () async {
      try {
        final added = await sharing!.hydrate();
        sharing!.recordBaseline();
        // SH-5: complete pending key rotations (e.g. a member left) and deliver missing keys.
        if (engine!.state.cursor > 0) {
          await sharing!.rotate();
          await sharing!.deliverMissingKeys();
        }
        return added;
      } on ApiError catch (e) {
        if (e.status == 401) rethrow;
        return false;
      }
    };
    // AT-2: attachments upload at the start of each round, so their metadata goes out in it.
    final attachments = store.attachmentService;
    if (attachments != null) {
      attachments.remote = SyncAttachmentRemote(_api!, ring, engine!);
      engine!.beforeRound = () async => attachments.release(store);
      unawaited(
        _api!.attachmentMaxBlobBytes().then((n) {
          if (_disposed || gen != _sessionGen) return;
          attachments.maxBlobBytes = n ?? defaultMaxBlobBytes;
        }, onError: (_) {}),
      );
    }
    store.addListener(_onStoreChanged);
    _periodic = Timer.periodic(const Duration(minutes: 1), (_) => _autoSync());
    unawaited(_fetchPolicy(_api!, gen));
    unawaited(_fetchMe(_api!, gen));
    unawaited(
      syncInBackground().then((_) {
        if (_disposed || gen != _sessionGen) return;
        _firstSyncDone = true;
        pruneActivity();
        _connectRealtime();
      }),
    );
    _prune = Timer.periodic(const Duration(hours: 6), (_) => pruneActivity());
  }

  /// AC-4: the server's activity limit in days (`GET /instance/policy`); 0 when it sets none or
  /// is not known (offline, an older server).
  int serverActivityRetentionDays = 0;

  bool _firstSyncDone = false;
  Timer? _prune;
  int _prunedAt = 0;

  /// AD-1: whether the server lets this account reach `/admin/*` (`is_admin` of `GET /auth/me`).
  bool isAdmin = false;

  Future<void> _fetchMe(AtlasApi api, int gen) async {
    try {
      final me = await api.request<Object?>('GET', '/auth/me');
      if (_disposed || gen != _sessionGen) return;
      isAdmin = me is Map && me['is_admin'] == true;
      notifyListeners();
    } catch (_) {
      // Unknown: no admin section until the next session.
    }
  }

  /// AD-1…4: a call to the server's admin routes, as this account.
  Future<Object?> adminRequest(String method, String path, [Object? body]) {
    final api = _api;
    if (api == null) throw StateError('signed out');
    return api.request<Object?>(method, path, body);
  }

  Future<void> _fetchPolicy(AtlasApi api, int gen) async {
    try {
      final p = await api.request<Object?>('GET', '/instance/policy');
      if (_disposed || gen != _sessionGen) return;
      final d = p is Map
          ? (p['activity_retention_days'] as num?)?.toInt()
          : null;
      serverActivityRetentionDays = d != null && d > 0 ? d : 0;
      notifyListeners();
      pruneActivity();
    } catch (_) {
      // Unknown imposes nothing.
    }
  }

  /// AC-4: deletes this user's activity older than the retention that applies, once the session's
  /// first sync has brought in what other devices wrote.
  void pruneActivity() {
    final me = session?.userId;
    if (!_firstSyncDone || me == null) return;
    final days = effectiveActivityRetention(
      store.prefs.activityRetentionDays,
      serverActivityRetentionDays,
    );
    _prunedAt = days;
    store.pruneOwnActivity(me, days);
  }

  /// L-6: removes what has been in the trash for 30 days. Signed in, only after a round that went
  /// through, so what another device restored meanwhile stays; not at all on a device the server
  /// signed out, which cannot know.
  Future<void> sweepTrash() async {
    final e = engine;
    if (e == null) {
      if (!signedOutByServer) store.sweepTrash();
      return;
    }
    final gen = _sessionGen;
    await syncInBackground();
    if (_disposed || gen != _sessionGen || e.phase != SyncPhase.idle) return;
    store.sweepTrash();
  }

  /// SY-S-6: a change syncs shortly after (edits close together go in one round).
  void _onStoreChanged() {
    if (engine == null) return;
    // AC-4: a changed setting applies at once.
    final days = effectiveActivityRetention(
      store.prefs.activityRetentionDays,
      serverActivityRetentionDays,
    );
    if (_firstSyncDone && days != _prunedAt) pruneActivity();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1500), _autoSync);
  }

  /// SY-U-1b: a round asked for (Sync now, Try again): the badge spins for all of it.
  Future<void> syncNow() async {
    final e = engine;
    if (e == null) return;
    _askedRounds++;
    _updateSpin();
    try {
      await e.sync();
    } finally {
      // After a sign-out ([_stopSpin]) the count belongs to the next session.
      if (identical(e, engine)) {
        _askedRounds--;
        _updateSpin();
        notifyListeners();
      }
    }
  }

  /// A round nobody watches for (timer, edit, server push, foreground, reconnect): the badge spins
  /// only if it moves data (SY-U-1b).
  Future<void> syncInBackground() async => engine?.sync();

  /// SY-U-1b: rounds asked for with [syncNow] still running.
  int _askedRounds = 0;

  /// SY-U-1b: whether the badge shows Syncing…; once on, it stays at least [spinMin].
  bool _spinning = false;
  bool _spinMinPassed = false;
  Timer? _spinTimer;
  static const spinMin = Duration(milliseconds: 600);

  bool get _spinWanted {
    final e = engine;
    return e != null &&
        (_askedRounds > 0 || (e.phase == SyncPhase.syncing && e.transferring));
  }

  void _updateSpin() {
    if (_spinWanted) {
      if (_spinning) return;
      _spinning = true;
      _spinMinPassed = false;
      _spinTimer?.cancel();
      _spinTimer = Timer(spinMin, () {
        _spinMinPassed = true;
        _updateSpin();
        if (!_spinning && !_disposed) notifyListeners();
      });
      return;
    }
    if (_spinning && _spinMinPassed) _spinning = false;
  }

  void _stopSpin() {
    _spinTimer?.cancel();
    _spinTimer = null;
    _spinning = false;
    _askedRounds = 0;
  }

  /// SY-U-8: the server refused this app's sync protocol (HTTP 426) in the last round.
  bool get updateRequired => engine?.lastError is UpgradeRequired;

  /// A round nobody asked for (timer, edit, server push): none while an update is needed (SY-U-8).
  Future<void> _autoSync() async {
    if (updateRequired) return;
    await syncInBackground();
  }

  /// SY-U-1: whether the device has a network, checked each time the server does not answer.
  bool networkUp = false;

  void _onEngine() {
    if (_disposed) return;
    _updateSpin();
    notifyListeners();
    if (engine?.phase != SyncPhase.offline) return;
    final gen = _sessionGen;
    unawaited(
      deviceHasNetwork().then((up) {
        if (_disposed || gen != _sessionGen || up == networkUp) return;
        networkUp = up;
        notifyListeners();
      }),
    );
  }

  /// SY-U-1: what the sync badge says. SY-U-1b: Syncing… only while [_spinning]; a round that
  /// only checks keeps the word of the round before it (its error stays until a round succeeds).
  SyncStatus get syncStatus {
    final e = engine;
    if (!signedIn || e == null) return SyncStatus.local;
    if (_spinning) return SyncStatus.syncing;
    final err = e.lastError;
    final phase = e.phase == SyncPhase.syncing
        ? switch (err) {
            null => SyncPhase.idle,
            NetworkError() => SyncPhase.offline,
            _ => SyncPhase.error,
          }
        : e.phase;
    return switch (phase) {
      SyncPhase.syncing || SyncPhase.idle => SyncStatus.synced,
      SyncPhase.offline =>
        networkUp ? SyncStatus.unreachable : SyncStatus.offline,
      SyncPhase.error when err is UpgradeRequired => SyncStatus.updateRequired,
      SyncPhase.error =>
        err is ApiError && (err.status == 429 || err.status == 503)
            ? SyncStatus.slow
            : SyncStatus.error,
    };
  }

  /// SY-A-4: the changes on this device the server does not have yet: the queue, and edits made
  /// since the last round.
  int unsyncedChanges() {
    final e = engine;
    if (e == null) return 0;
    e.diffLocal();
    return e.pending;
  }

  /// SY-U-7, SY-S-15: a fresh copy from the server, the queue kept and sent first.
  Future<void> resync() async {
    final e = engine;
    if (e == null) return;
    await e.resync();
  }

  /// SY-U-5: the shared projects whose key has not reached this device: (id, name or null).
  List<(String, String?)> keylessProjects() {
    final e = engine;
    if (e == null) return const [];
    return [
      for (final id in e.keylessProjects())
        (id, store.projects.where((p) => p.id == id).firstOrNull?.name),
    ];
  }

  /// SY-U-5: leaves [projectId], dropping the changes held back for it.
  Future<void> leaveKeylessProject(String projectId) async {
    await engine?.leaveProject(projectId);
    unawaited(syncInBackground());
  }

  Future<void> _connectRealtime() async {
    final api = _api, e = engine;
    if (api == null || e == null || _disposed || _socket != null) return;
    if (updateRequired) return;
    final gen = _sessionGen;
    try {
      final url = await api.wsUrl(e.state.cursor);
      if (_disposed || gen != _sessionGen || _socket != null) return;
      final ch = WebSocketChannel.connect(url);
      if (_disposed || gen != _sessionGen) {
        unawaited(ch.sink.close());
        return;
      }
      _socket = ch;
      _socketSub = ch.stream.listen(
        (_) => _autoSync(),
        onDone: () => _socketClosed(gen),
        onError: (_) => _socketClosed(gen),
        cancelOnError: true,
      );
    } catch (_) {
      _socketClosed(gen);
    }
  }

  void _socketClosed(int gen) {
    if (gen != _sessionGen) return;
    final code = _socket?.closeCode;
    _socketSub?.cancel();
    _socketSub = null;
    _socket = null;
    if (_disposed || engine == null) return;
    // 4403: this session was revoked; reconnecting is refused and the next request ends it.
    if (code == 4403) {
      unawaited(syncInBackground());
      return;
    }
    // 4410: ops above our cursor were purged; rebuild from a snapshot, then reconnect.
    if (code == 4410) {
      engine!.resetPending = true;
      unawaited(
        syncInBackground().then((_) {
          if (_disposed || gen != _sessionGen) return;
          _connectRealtime();
        }),
      );
      return;
    }
    _reconnect?.cancel();
    _reconnect = Timer(const Duration(seconds: 15), () {
      if (_disposed || gen != _sessionGen) return;
      _connectRealtime();
    });
  }

  void _stop() {
    _sessionGen++;
    _debounce?.cancel();
    _periodic?.cancel();
    _prune?.cancel();
    _stopSpin();
    _firstSyncDone = false;
    serverActivityRetentionDays = 0;
    isAdmin = false;
    _reconnect?.cancel();
    _socketSub?.cancel();
    _socket?.sink.close();
    _socket = null;
    store.removeListener(_onStoreChanged);
    engine?.removeListener(_onEngine);
    engine = null;
    sharing = null;
  }

  /// SY-A-4b: the server refused the refresh: signed out, the data and its sync state kept.
  Future<void> _endedByServer() async {
    final s = session;
    if (s == null) return;
    signedOutByServer = true;
    offerSignIn = true;
    signedOutEmail = s.email;
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_signedOutKey, true);
    await sp.setString(_signedOutEmailKey, s.email);
    await signOut(serverToo: false, keepState: true);
  }

  /// SY-A-4: ends the session (on the server too, unless it already refused us) and forgets the
  /// keys. With [keepState] (the data stays, SY-A-4b) the sync state stays with it; otherwise it
  /// goes.
  Future<void> signOut({bool serverToo = true, bool keepState = false}) async {
    final api = _api;
    final state = engine?.state;
    _stop();
    if (keepState && state != null) {
      await store.saveNow();
      await stateStore.write(jsonEncode(state.toJson()));
    }
    if (serverToo && api != null) {
      try {
        await api.logout();
      } catch (_) {
        // Offline: the session expires on the server by itself.
      }
    }
    session = null;
    store.actorId = null;
    store.attachmentService?.remote = null;
    _api = null;
    recoveryPhrase = null;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_sessionKey);
    await sp.remove(_passwordCheckKey);
    await vault.delete(_sessionKey);
    await vault.delete(_passwordCheckKey);
    if (!keepState) await stateStore.clear();
    notifyListeners();
  }

  Future<void> _saveSession() async {
    final s = session;
    if (s == null) return;
    await vault.write(_sessionKey, jsonEncode(s.toJson()));
  }

  /// N-25: saves the data and, signed in, the sync state (its unsent changes) before another tab
  /// takes the app over.
  Future<void> saveForHandOver() async {
    final e = engine;
    if (e != null) {
      await _saveState(e.state);
    } else {
      await store.saveNow();
    }
  }

  Future<void> _saveState(SyncState state, [bool Function()? live]) async {
    if (session == null || live?.call() == false) return;
    // SY-S-12: the data first, so the state is never ahead of it.
    await store.saveNow();
    if (live?.call() == false) return; // SY-A-4: the session ended meanwhile
    await stateStore.write(jsonEncode(state.toJson()));
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
