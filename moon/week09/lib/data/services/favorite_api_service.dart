import 'package:dio/dio.dart';

import '../models/common_response.dart';
import '../models/favorite_check_dto.dart';
import '../models/favorite_response_dto.dart';

class FavoriteApiService {
  FavoriteApiService(this._dio);

  final Dio _dio;

  void _validateSuccess(bool isSuccess) {
    if (!isSuccess) {
      throw StateError('즐겨찾기 API 요청에 실패했습니다.');
    }
  }

  // 즐겨찾기 등록
  Future<FavoriteResponseDto> addFavorite({
    required int movieId,
  }) async {
    final response = await _dio.post(
      '/v8/favorites',
      data: {'movieId': movieId},
    );

    final body = CommonResponse<FavoriteResponseDto>.fromJson(
      response.data as Map<String, dynamic>,
      FavoriteResponseDto.fromJson,
    );

    _validateSuccess(body.isSuccess);

    final result = body.result;
    if (result == null) {
      throw const FormatException('즐겨찾기 등록 응답이 비어 있습니다.');
    }

    return result;
  }

  // 내 즐겨찾기 목록 조회
  Future<List<FavoriteResponseDto>> fetchMyFavorites() async {
    final response = await _dio.get('/v8/favorites');

    final body = CommonResponse<List<FavoriteResponseDto>>.fromJson(
      response.data as Map<String, dynamic>,
      (value) => (value as List<dynamic>)
          .map(FavoriteResponseDto.fromJson)
          .toList(),
    );

    _validateSuccess(body.isSuccess);

    final result = body.result;
    if (result == null) {
      throw const FormatException('즐겨찾기 목록 응답이 비어 있습니다.');
    }

    return result;
  }

  // 특정 영화의 즐겨찾기 여부 조회
  Future<FavoriteCheckDto> checkFavorite({
    required int movieId,
  }) async {
    final response = await _dio.get('/v8/favorites/$movieId');

    final body = CommonResponse<FavoriteCheckDto>.fromJson(
      response.data as Map<String, dynamic>,
      (value) => FavoriteCheckDto.fromJson(
        value,
        movieId: movieId,
      ),
    );

    _validateSuccess(body.isSuccess);

    final result = body.result;
    if (result == null) {
      throw const FormatException('즐겨찾기 여부 응답이 비어 있습니다.');
    }

    return result;
  }

  // 즐겨찾기 해제
  Future<void> deleteFavorite({
    required int movieId,
  }) async {
    final response = await _dio.delete('/v8/favorites/$movieId');

    final body = CommonResponse<Object?>.fromJson(
      response.data as Map<String, dynamic>,
      (value) => value,
    );

    _validateSuccess(body.isSuccess);
  }
}
