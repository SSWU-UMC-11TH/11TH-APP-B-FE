/// 즐겨찾기 응답 (POST /v8/favorites result, GET /v8/favorites result 배열의 원소)
/// 제목·포스터는 없으므로 movieId로 TMDB 영화 정보를 따로 가져옵니다.
class FavoriteResponseDto {
  const FavoriteResponseDto({
    required this.favoriteId,
    required this.movieId,
    required this.createdAt,
  });

  factory FavoriteResponseDto.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const FormatException('FavoriteResponseDto must be a JSON object.');
    }
    final rawCreatedAt = json['createdAt'];
    return FavoriteResponseDto(
      favoriteId: (json['favoriteId'] as num).toInt(),
      movieId: (json['movieId'] as num).toInt(),
      createdAt: rawCreatedAt is String
          ? (DateTime.tryParse(rawCreatedAt) ?? DateTime.now())
          : DateTime.now(),
    );
  }

  final int favoriteId;
  final int movieId; // TMDB 영화 ID
  final DateTime createdAt;
}
