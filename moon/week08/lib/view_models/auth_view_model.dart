import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_error.dart';
import '../core/storage/token_storage.dart';
import '../data/models/login_models.dart';
import '../data/models/member_info.dart';
import '../data/services/auth_api_service.dart';
import '../data/services/member_api_service.dart';

enum AuthStatus {
  initializing,
  signedOut,
  authenticating,
  signedIn,
  retryRequired,
}

enum MemberLoadStatus {
  idle,
  loading,
  success,
  error,
}

class AuthViewModel extends ChangeNotifier {
  AuthViewModel(this._authApi, this._memberApi, this._storage);

  final AuthApiService _authApi;
  final MemberApiService _memberApi;
  final TokenStorage _storage;

  AuthStatus status = AuthStatus.initializing;
  MemberLoadStatus memberStatus = MemberLoadStatus.idle;
  MemberInfo? member;
  String? message;
  bool sessionExpired = false;
  bool storageCleanupInProgress = false;

  int _sessionVersion = 0;
  int get sessionVersion => _sessionVersion;

  bool _disposed = false;
  Future<void>? _tokenWrite;

  bool _isCurrent(int version) =>
      !_disposed && version == _sessionVersion;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> login(String email, String password) async {
    if (_disposed ||
        storageCleanupInProgress ||
        status == AuthStatus.authenticating) {
      return;
    }

    final version = ++_sessionVersion;

    status = AuthStatus.authenticating;
    member = null;
    memberStatus = MemberLoadStatus.idle;
    sessionExpired = false;
    message = null;
    _notify();

    try {
      final result = await _authApi.login(
        LoginRequest(email: email, password: password),
      );

      if (!_isCurrent(version)) return;

      final writing = _storage.saveAccessToken(
        result.accessToken,
      );

      _tokenWrite = writing;

      try {
        await writing;
      } finally {
        if (identical(_tokenWrite, writing)) {
          _tokenWrite = null;
        }
      }

      if (!_isCurrent(version)) return;

      status = AuthStatus.signedIn;
    } on DioException catch (error) {
      if (!_isCurrent(version)) return;

      status = AuthStatus.signedOut;
      message = apiErrorCode(error) == 'AUTH401_1'
          ? '이메일 또는 비밀번호를 확인해 주세요.'
          : '로그인 요청에 실패했어요. 잠시 후 다시 시도해 주세요.';
    } catch (_) {
      if (!_isCurrent(version)) return;

      status = AuthStatus.signedOut;
      message = '로그인 정보를 안전하게 저장하지 못했어요.';
    }

    _notify();
  }

  Future<void> restoreSession() async {
    if (_disposed || storageCleanupInProgress) return;

    final version = ++_sessionVersion;

    status = AuthStatus.initializing;
    member = null;
    memberStatus = MemberLoadStatus.idle;
    message = null;
    _notify();

    try {
      final token = await _storage.readAccessToken();

      if (!_isCurrent(version)) return;

      if (token == null || token.isEmpty) {
        status = AuthStatus.signedOut;
      } else {
        final verifiedMember = await _memberApi.fetchMe();

        if (!_isCurrent(version)) return;

        member = verifiedMember;
        memberStatus = MemberLoadStatus.success;
        status = AuthStatus.signedIn;
      }
    } on DioException catch (error) {
      if (!_isCurrent(version)) return;

      final code = apiErrorCode(error);

      if (_isExpiredCode(code)) {
        await _clearCurrentSession(expired: true);
        return;
      }

      status = AuthStatus.retryRequired;
      message = '로그인 상태를 확인하지 못했어요. 다시 시도해 주세요.';
    } catch (_) {
      if (!_isCurrent(version)) return;

      status = AuthStatus.retryRequired;
      message = '인증 저장소를 확인하지 못했어요. 다시 시도해 주세요.';
    }

    if (_isCurrent(version)) {
      _notify();
    }
  }

  Future<void> loadMember({bool force = false}) async {
    if (_disposed || storageCleanupInProgress) return;
    if (status != AuthStatus.signedIn) return;
    if (memberStatus == MemberLoadStatus.loading) return;
    if (member != null && !force) return;

    final version = _sessionVersion;

    memberStatus = MemberLoadStatus.loading;
    message = null;
    _notify();

    try {
      final result = await _memberApi.fetchMe();

      if (!_isCurrent(version)) return;

      member = result;
      memberStatus = MemberLoadStatus.success;
    } on DioException catch (error) {
      if (!_isCurrent(version)) return;

      if (_isExpiredCode(apiErrorCode(error))) {
        await _clearCurrentSession(expired: true);
        return;
      }

      memberStatus = MemberLoadStatus.error;
      message = '내 정보를 불러오지 못했어요.';
    } catch (_) {
      if (!_isCurrent(version)) return;

      memberStatus = MemberLoadStatus.error;
      message = '내 정보를 불러오지 못했어요.';
    }

    _notify();
  }

  bool _isExpiredCode(String? code) {
    return code == 'AUTH401_2' ||
        code == 'AUTH401_3' ||
        code == 'AUTH401_4';
  }

  void updateMember(MemberInfo updated) {
    if (_disposed || status != AuthStatus.signedIn) return;

    member = updated;
    memberStatus = MemberLoadStatus.success;
    _notify();
  }

  Future<void> expireSession() =>
      _clearCurrentSession(expired: true);

  Future<void> logout() =>
      _clearCurrentSession(expired: false);

  // 토큰 삭제 성공 후에만 로그아웃 상태로 전환
  Future<void> _clearCurrentSession({
    required bool expired,
  }) async {
    if (_disposed || storageCleanupInProgress) return;

    final version = ++_sessionVersion;

    storageCleanupInProgress = true;
    message = null;

    // 토큰 삭제가 완료되기 전에는
    // 기존 인증 상태와 회원 정보를 유지한다.
    _notify();

    try {
      // 진행 중인 토큰 저장이 있다면 완료를 기다린다.
      try {
        await _tokenWrite;
      } catch (_) {
        // 저장에 실패했더라도 삭제를 시도한다.
      }

      // 토큰 삭제가 실패하면 catch로 이동한다.
      await _storage.deleteAccessToken();

      if (!_isCurrent(version)) return;

      // 삭제에 성공한 경우에만 세션을 정리한다.
      member = null;
      memberStatus = MemberLoadStatus.idle;
      sessionExpired = expired;
      status = AuthStatus.signedOut;
      message = null;
    } catch (error) {
      if (!_isCurrent(version)) return;

      // 토큰 삭제 실패 시 로그아웃 완료로 처리하지 않는다.
      if (expired) {
        // 세션이 만료되었다면 로그인 유지 상태로
        // 표시하지 않고 재확인이 필요하도록 처리한다.
        status = AuthStatus.retryRequired;
        sessionExpired = false;
      }

      message = '인증 정보를 삭제하지 못했어요. 저장소 상태를 확인해 주세요.';

      debugPrint(
        '[토큰 삭제 오류] ${error.runtimeType}',
      );
    } finally {
      storageCleanupInProgress = false;

      if (_isCurrent(version)) {
        _notify();
      }
    }
  }

  void consumeSessionExpired() {
    sessionExpired = false;
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionVersion++;
    super.dispose();
  }
}
