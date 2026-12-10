import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_error.dart';
import '../core/session/session_guard.dart';
import '../core/utils/safe_notify.dart';
import '../data/services/favorite_api_service.dart';

class FavoriteDetailViewModel extends ChangeNotifier with SafeNotify {
  FavoriteDetailViewModel({
    required this.movieId,
    required this.favoriteApi,
    required this.sessionGuard,
    required this.accountId,
  });

  final int movieId;
  final FavoriteApiService favoriteApi;
  final SessionGuard sessionGuard;
  final String accountId;

  bool isFavorite = false;
  bool hasLoadedStatus = false;
  bool isLoading = false;
  bool isSaving = false;
  String? errorMessage;

  ({int generation, bool ok}) _snapshot() {
    final generation = sessionGuard.generation;

    return (
      generation: generation,
      ok: sessionGuard.isCurrent(generation, accountId) && !isDisposed,
    );
  }

  bool _isCurrent(int generation) {
    return !isDisposed &&
        sessionGuard.isCurrent(generation, accountId);
  }

  // 영화 상세 진입 시 즐겨찾기 상태 조회
  Future<void> load() async {
    if (isDisposed || isLoading || isSaving) return;

    final snap = _snapshot();
    if (!snap.ok) return;

    isLoading = true;
    errorMessage = null;
    notifyIfAlive();

    try {
      final result = await favoriteApi.checkFavorite(
        movieId: movieId,
      );

      if (!_isCurrent(snap.generation)) return;

      isFavorite = result.isFavorite;
      hasLoadedStatus = true;
      errorMessage = null;
    } catch (_) {
      if (!_isCurrent(snap.generation)) return;

      errorMessage = '즐겨찾기 여부를 확인하지 못했습니다.';
    } finally {
      // 세션이 바뀌어도 살아 있는 ViewModel의 로딩은 해제
      if (!isDisposed) {
        isLoading = false;
        notifyIfAlive();
      }
    }
  }

  // 즐겨찾기 등록 또는 해제
  Future<void> toggle() async {
    if (isDisposed || isSaving || isLoading || !hasLoadedStatus) {
      return;
    }

    final snap = _snapshot();
    if (!snap.ok) return;

    final before = isFavorite;

    isSaving = true;
    errorMessage = null;
    notifyIfAlive();

    try {
      if (before) {
        await favoriteApi.deleteFavorite(movieId: movieId);

        if (!_isCurrent(snap.generation)) return;

        isFavorite = false;
      } else {
        await favoriteApi.addFavorite(movieId: movieId);

        if (!_isCurrent(snap.generation)) return;

        isFavorite = true;
      }
    } on DioException catch (error) {
      if (!_isCurrent(snap.generation)) return;

      final code = apiErrorCode(error);

      // 이미 등록되었거나 이미 해제된 경우
      // POST/DELETE를 반복하지 않고 서버 상태를 재조회
      if (code == 'FAVORITE409_1' ||
          code == 'FAVORITE404_1') {
        try {
          final synced = await favoriteApi.checkFavorite(
            movieId: movieId,
          );

          if (!_isCurrent(snap.generation)) return;

          isFavorite = synced.isFavorite;
          errorMessage = null;
        } catch (_) {
          if (!_isCurrent(snap.generation)) return;

          isFavorite = before;
          errorMessage = '서버 상태를 다시 확인하지 못했습니다.';
        }
      } else {
        isFavorite = before;
        errorMessage = before
            ? '즐겨찾기 해제에 실패했습니다.'
            : '즐겨찾기 등록에 실패했습니다.';
      }
    } catch (_) {
      if (!_isCurrent(snap.generation)) return;

      isFavorite = before;
      errorMessage = before
          ? '즐겨찾기 해제에 실패했습니다.'
          : '즐겨찾기 등록에 실패했습니다.';
    } finally {
      // 이전 세션 응답은 반영하지 않지만,
      // 요청 완료 후 로딩 플래그는 반드시 해제
      if (!isDisposed) {
        isSaving = false;
        notifyIfAlive();
      }
    }
  }
}
