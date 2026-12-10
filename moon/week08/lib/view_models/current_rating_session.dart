import 'package:flutter/foundation.dart';

import '../data/models/rating_dto.dart';
import 'auth_view_model.dart';

class CurrentRatingSession extends ChangeNotifier {
  CurrentRatingSession(this._auth) {
    _sessionVersion = _auth.sessionVersion;
    _auth.addListener(_onAuthChanged);
  }

  final AuthViewModel _auth;
  final Map<int, RatingDto> _ratings = {};
  late int _sessionVersion;

  List<RatingDto> get ratings =>
      List.unmodifiable(_ratings.values);

  bool get isEmpty => _ratings.isEmpty;

  void _onAuthChanged() {
    if (_sessionVersion != _auth.sessionVersion ||
        _auth.status == AuthStatus.signedOut) {
      _sessionVersion = _auth.sessionVersion;

      if (_ratings.isNotEmpty) {
        _ratings.clear();
        notifyListeners();
      }
    }
  }

  // 서버에서 조회한 평점 목록으로 전체 갱신
  void replaceRatings(List<RatingDto> ratings) {
    if (_auth.status != AuthStatus.signedIn) return;

    _ratings
      ..clear()
      ..addEntries(
        ratings.map(
          (rating) => MapEntry(rating.ratingId, rating),
        ),
      );

    notifyListeners();
  }

  // 평점 한 개 저장 또는 갱신
  void saveRating(RatingDto rating) {
    if (_auth.status != AuthStatus.signedIn) return;

    _ratings[rating.ratingId] = rating;
    notifyListeners();
  }

  // 평점 삭제
  void removeRating(int ratingId) {
    if (_ratings.remove(ratingId) != null) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }
}
