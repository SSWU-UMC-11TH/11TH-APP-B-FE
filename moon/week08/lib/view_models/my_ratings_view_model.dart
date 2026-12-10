import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/network/api_error.dart';
import '../data/models/rating_with_movie.dart';
import '../data/models/tmdb_movie_dto.dart';
import '../data/services/rating_api_service.dart';
import '../data/services/tmdb_movie_service.dart';
import 'auth_view_model.dart';
import 'current_rating_session.dart';

enum MyRatingsLoadStatus {
  idle,
  loading,
  success,
  empty,
  error,
}

class MyRatingsViewModel extends ChangeNotifier {
  MyRatingsViewModel(
    this._ratingService,
    this._tmdbService,
    this._ratingSession,
    this._auth,
  );

  final RatingApiService _ratingService;
  final TmdbMovieService _tmdbService;
  final CurrentRatingSession _ratingSession;
  final AuthViewModel _auth;

  MyRatingsLoadStatus status = MyRatingsLoadStatus.idle;
  List<RatingWithMovie> ratings = [];
  String? errorMessage;
  bool isMutating = false;

  final Map<int, TmdbMovieDto?> _movieCache = {};

  int _requestVersion = 0;
  bool _disposed = false;

  // 요청 중 로그인이 변경되었는지 확인
  bool _isCurrent(
    int requestVersion,
    int sessionVersion,
  ) {
    return !_disposed &&
        requestVersion == _requestVersion &&
        sessionVersion == _auth.sessionVersion &&
        _auth.status == AuthStatus.signedIn;
  }

  // TMDB에서 영화 상세 정보 조회
  Future<TmdbMovieDto?> _loadMovie(int movieId) async {
    if (_movieCache.containsKey(movieId)) {
      return _movieCache[movieId];
    }

    try {
      final movie =
          await _tmdbService.fetchMovieDetail(movieId);

      if (_disposed) return null;

      _movieCache[movieId] = movie;
      return movie;
    } on DioException catch (error) {
      if (_disposed) return null;

      if (error.response?.statusCode == 404) {
        _movieCache[movieId] = null;
      }

      return null;
    } catch (error) {
      debugPrint(
        '[영화 상세 조회 오류] ${error.runtimeType}',
      );
      return null;
    }
  }

  // 서버에서 로그인한 회원의 평점 목록 조회
  Future<void> loadRatings() async {
    if (_disposed) return;

    final requestVersion = ++_requestVersion;
    final sessionVersion = _auth.sessionVersion;

    status = MyRatingsLoadStatus.loading;
    errorMessage = null;
    ratings = [];
    notifyListeners();

    // 로그인 상태 확인
    if (_auth.status != AuthStatus.signedIn) {
      status = MyRatingsLoadStatus.error;
      errorMessage = '로그인이 필요합니다.';
      notifyListeners();
      return;
    }

    // 현재 로그인한 회원 ID 확인
    final memberId = _auth.member?.memberId;

    if (memberId == null || memberId < 1) {
      status = MyRatingsLoadStatus.error;
      errorMessage =
          '회원 정보를 확인할 수 없습니다. 다시 시도해 주세요.';
      notifyListeners();
      return;
    }

    try {
      // 1. 서버에서 회원별 평점 목록 조회
      final ratingList =
          await _ratingService.getMemberRatingsV7(memberId);

      // 2. 조회 중 로그인 세션이 변경되었는지 확인
      if (!_isCurrent(requestVersion, sessionVersion)) {
        return;
      }

      // 3. 서버 응답을 현재 평점 세션에 반영
      _ratingSession.replaceRatings(ratingList);

      // 4. 서버에 평점이 없다면 빈 화면 표시
      if (ratingList.isEmpty) {
        ratings = [];
        status = MyRatingsLoadStatus.empty;
        notifyListeners();
        return;
      }

      // 5. 각 평점에 해당하는 TMDB 영화 정보 조회
      final results = await Future.wait(
        ratingList.map((rating) async {
          final movie = await _loadMovie(rating.movieId);

          return RatingWithMovie(
            rating: rating,
            movie: movie,
          );
        }),
      );

      // 6. 비동기 작업 후 로그인 상태 다시 확인
      if (!_isCurrent(requestVersion, sessionVersion)) {
        return;
      }

      // 7. 화면에 목록 표시
      ratings = results;
      status = MyRatingsLoadStatus.success;

      notifyListeners();
    } on DioException catch (error) {
      if (!_isCurrent(requestVersion, sessionVersion)) {
        return;
      }

      final code = apiErrorCode(error);

      // 인증 만료 오류 처리
      if (code == 'AUTH401_2' ||
          code == 'AUTH401_3' ||
          code == 'AUTH401_4') {
        await _auth.expireSession();
        return;
      }

      status = MyRatingsLoadStatus.error;
      errorMessage =
          '평점 목록을 불러오지 못했습니다. 다시 시도해 주세요.';

      debugPrint(
        '[평점 목록 API 오류] ${error.runtimeType}',
      );

      notifyListeners();
    } catch (error) {
      if (!_isCurrent(requestVersion, sessionVersion)) {
        return;
      }

      status = MyRatingsLoadStatus.error;
      errorMessage =
          '평점 데이터를 처리하는 중 문제가 발생했습니다.';

      debugPrint(
        '[평점 목록 처리 오류] ${error.runtimeType}',
      );

      notifyListeners();
    }
  }

  // 평점 수정
  Future<bool> updateRating({
    required int ratingId,
    required int score,
    String? comment,
  }) async {
    if (_disposed || isMutating) {
      throw StateError('이미 평점 요청을 처리 중입니다.');
    }

    if (_auth.status != AuthStatus.signedIn) {
      return false;
    }

    final sessionVersion = _auth.sessionVersion;

    isMutating = true;
    notifyListeners();

    try {
      final updated =
          await _ratingService.updateRatingV7(
        ratingId: ratingId,
        score: score,
        comment: comment,
      );

      if (_disposed ||
          sessionVersion != _auth.sessionVersion ||
          _auth.status != AuthStatus.signedIn) {
        return false;
      }

      // 수정된 평점 반영
      _ratingSession.saveRating(updated);

      // 서버에서 최신 평점 목록 다시 조회
      await loadRatings();

      return status == MyRatingsLoadStatus.success ||
          status == MyRatingsLoadStatus.empty;
    } on DioException catch (error) {
      if (!_disposed &&
          sessionVersion == _auth.sessionVersion) {
        final code = apiErrorCode(error);

        if (code == 'AUTH401_2' ||
            code == 'AUTH401_3' ||
            code == 'AUTH401_4') {
          await _auth.expireSession();
        }
      }

      rethrow;
    } finally {
      if (!_disposed) {
        isMutating = false;
        notifyListeners();
      }
    }
  }

  // 평점 삭제
  Future<bool> deleteRating(int ratingId) async {
    if (_disposed || isMutating) {
      throw StateError('이미 평점 요청을 처리 중입니다.');
    }

    if (_auth.status != AuthStatus.signedIn) {
      return false;
    }

    final sessionVersion = _auth.sessionVersion;

    isMutating = true;
    notifyListeners();

    try {
      await _ratingService.deleteRatingV7(ratingId);

      if (_disposed ||
          sessionVersion != _auth.sessionVersion ||
          _auth.status != AuthStatus.signedIn) {
        return false;
      }

      // 삭제된 평점 반영
      _ratingSession.removeRating(ratingId);

      // 서버에서 최신 평점 목록 다시 조회
      await loadRatings();

      return status == MyRatingsLoadStatus.success ||
          status == MyRatingsLoadStatus.empty;
    } on DioException catch (error) {
      if (!_disposed &&
          sessionVersion == _auth.sessionVersion) {
        final code = apiErrorCode(error);

        if (code == 'AUTH401_2' ||
            code == 'AUTH401_3' ||
            code == 'AUTH401_4') {
          await _auth.expireSession();
        }
      }

      rethrow;
    } finally {
      if (!_disposed) {
        isMutating = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _requestVersion++;
    super.dispose();
  }
}
