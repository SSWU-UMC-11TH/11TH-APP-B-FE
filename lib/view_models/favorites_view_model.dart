import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_error.dart';
import '../core/session/session_guard.dart';
import '../core/utils/map_bounded.dart';
import '../core/utils/safe_notify.dart';
import '../data/models/favorite_list_item.dart';
import '../data/services/favorite_api_service.dart';
import '../data/services/tmdb_movie_service.dart';
import 'load_phase.dart';

/// 마이페이지 > 내 즐겨찾기
/// MovieLog 즐겨찾기 목록(movieId)에 TMDB 영화 정보(제목·포스터)를 결합합니다.
class FavoritesViewModel extends ChangeNotifier with SafeNotify {
  FavoritesViewModel({
    required this.favoriteApi,
    required this.tmdbApi,
    required this.sessionGuard,
    required this.accountId,
    required this.onSessionExpired,
    this.enrichmentConcurrency = 5,
  });

  final FavoriteApiService favoriteApi;
  final TmdbMovieService tmdbApi;
  final SessionGuard sessionGuard;
  final String accountId;
  final Future<void> Function() onSessionExpired;
  final int enrichmentConcurrency;

  LoadPhase phase = LoadPhase.idle;
  List<FavoriteListItem> items = const [];
  String? errorMessage;
  int _refreshGeneration = 0;

  bool _isStale(int sessionGeneration, int refreshGeneration) =>
      !sessionGuard.isCurrent(sessionGeneration, accountId) ||
      refreshGeneration != _refreshGeneration ||
      isDisposed;

  /// 즐겨찾기 목록을 다시 조회하고 TMDB 영화 정보를 최대 5개씩 동시에 보충합니다.
  /// [silent]가 true면 기존 목록을 유지한 채 갱신합니다. (상세에서 돌아왔을 때)
  Future<void> refresh({bool silent = false}) async {
    final sessionGeneration = sessionGuard.generation;
    if (!sessionGuard.isCurrent(sessionGeneration, accountId) || isDisposed) {
      return;
    }
    final refreshGeneration = ++_refreshGeneration;
    if (!silent || phase != LoadPhase.ready) {
      phase = LoadPhase.loading;
    }
    errorMessage = null;
    notifyIfAlive();

    try {
      final favorites = await favoriteApi.fetchMyFavorites();
      if (_isStale(sessionGeneration, refreshGeneration)) return;

      // 영화 한 건의 조회 실패가 목록 전체를 실패시키지 않도록 카드별 결과로 바꿉니다.
      final enriched = await mapBounded(
        favorites,
        enrichmentConcurrency,
        (favorite) async {
          try {
            final movie = await tmdbApi.fetchMovieDetail(favorite.movieId);
            return FavoriteListItem(favorite: favorite, movie: movie);
          } catch (_) {
            return FavoriteListItem(
              favorite: favorite,
              errorMessage: '영화 정보를 불러오지 못했습니다.',
            );
          }
        },
      );
      if (_isStale(sessionGeneration, refreshGeneration)) return;

      items = enriched;
      phase = items.isEmpty ? LoadPhase.empty : LoadPhase.ready;
    } catch (error) {
      if (_isStale(sessionGeneration, refreshGeneration)) return;
      if (error is DioException && isSessionExpiredCode(apiErrorCode(error))) {
        await onSessionExpired(); // 현재 세션의 401만 정리 → Router가 /login으로 이동
        return;
      }
      phase = LoadPhase.error;
      errorMessage = '내 즐겨찾기 목록을 불러오지 못했습니다.';
    } finally {
      if (!_isStale(sessionGeneration, refreshGeneration)) notifyIfAlive();
    }
  }

  /// 영화 정보를 못 가져온 카드 한 장만 TMDB에서 다시 조회합니다. 다른 카드는 그대로 둡니다.
  Future<void> retryMovie(int movieId) async {
    final sessionGeneration = sessionGuard.generation;
    final refreshGeneration = _refreshGeneration;
    final index = items.indexWhere((item) => item.favorite.movieId == movieId);
    if (index < 0 || items[index].isRetrying) return;

    _replace(
      movieId,
      (item) => FavoriteListItem(favorite: item.favorite, isRetrying: true),
    );

    try {
      final movie = await tmdbApi.fetchMovieDetail(movieId);
      if (_isStale(sessionGeneration, refreshGeneration)) return;
      _replace(
        movieId,
        (item) => FavoriteListItem(favorite: item.favorite, movie: movie),
      );
    } catch (_) {
      if (_isStale(sessionGeneration, refreshGeneration)) return;
      _replace(
        movieId,
        (item) => FavoriteListItem(
          favorite: item.favorite,
          errorMessage: '영화 정보를 불러오지 못했습니다.',
        ),
      );
    }
  }

  void _replace(int movieId, FavoriteListItem Function(FavoriteListItem) update) {
    items = [
      for (final item in items)
        item.favorite.movieId == movieId ? update(item) : item,
    ];
    notifyIfAlive();
  }
}
