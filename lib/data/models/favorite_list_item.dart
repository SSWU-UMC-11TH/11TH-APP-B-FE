import 'favorite_response_dto.dart';
import 'tmdb_movie_dto.dart';

/// 내 즐겨찾기 화면의 카드 한 장 = MovieLog 즐겨찾기 + (movieId로 결합한) TMDB 영화 정보
class FavoriteListItem {
  const FavoriteListItem({
    required this.favorite,
    this.movie,
    this.errorMessage,
    this.isRetrying = false,
  });

  final FavoriteResponseDto favorite;
  final TmdbMovieDto? movie; // TMDB 조회에 실패하면 null → placeholder 카드
  final String? errorMessage;
  final bool isRetrying; // 이 카드만 다시 조회하는 중

  bool get hasMovie => movie != null;
}
