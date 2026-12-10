import 'package:flutter/material.dart';
import 'package:flutter_rating_bar/flutter_rating_bar.dart';
import 'package:provider/provider.dart';

import '../core/session/session_guard.dart';
import '../data/models/rating_request.dart';
import '../data/models/tmdb_genre_dto.dart';
import '../data/models/tmdb_movie_dto.dart';
import '../data/services/favorite_api_service.dart';
import '../data/services/rating_api_service.dart';
import '../theme/app_colors.dart';
import '../view_models/auth_view_model.dart';
import '../view_models/current_rating_session.dart';
import '../view_models/favorite_detail_view_model.dart';
import '../widgets/favorite_button.dart';
import '../widgets/rating_dialog.dart';
import '../widgets/tmdb_poster_image.dart';

class TmdbMovieDetailScreen extends StatefulWidget {
  const TmdbMovieDetailScreen({
    super.key,
    required this.movie,
    this.genres = const [],
  });

  final TmdbMovieDto movie;
  final List<TmdbGenreDto> genres;

  @override
  State<TmdbMovieDetailScreen> createState() =>
      _TmdbMovieDetailScreenState();
}

class _TmdbMovieDetailScreenState extends State<TmdbMovieDetailScreen> {
  bool _isRatingDialogOpen = false;

  late final AuthViewModel _auth;
  FavoriteDetailViewModel? _favoriteViewModel;

  String? _activeAccountId;
  int? _activeSessionVersion;

  TmdbMovieDto get movie => widget.movie;

  @override
  void initState() {
    super.initState();

    _auth = context.read<AuthViewModel>();
    _auth.addListener(_onAuthChanged);

    _syncFavoriteSession(rebuild: false);
    _scheduleMemberLoad();
  }

  void _scheduleMemberLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (_auth.status == AuthStatus.signedIn &&
          _auth.member == null &&
          _auth.memberStatus == MemberLoadStatus.idle) {
        _auth.loadMember();
      }
    });
  }

  void _onAuthChanged() {
    if (!mounted) return;

    _syncFavoriteSession();
    _scheduleMemberLoad();
  }

  void _syncFavoriteSession({bool rebuild = true}) {
    final signedIn = _auth.status == AuthStatus.signedIn &&
        !_auth.storageCleanupInProgress;

    final email = signedIn &&
            _auth.memberStatus == MemberLoadStatus.success
        ? _auth.member?.email
        : null;

    final accountId = email != null && email.isNotEmpty
        ? email
        : null;

    final version = _auth.sessionVersion;

    if (accountId == _activeAccountId &&
        (accountId == null ||
            version == _activeSessionVersion)) {
      return;
    }

    _favoriteViewModel?.dispose();
    _favoriteViewModel = null;

    _activeAccountId = accountId;
    _activeSessionVersion =
        accountId == null ? null : version;

    if (accountId != null) {
      final vm = FavoriteDetailViewModel(
        movieId: widget.movie.id,
        favoriteApi: context.read<FavoriteApiService>(),
        sessionGuard: context.read<SessionGuard>(),
        accountId: accountId,
      );

      _favoriteViewModel = vm;
      vm.load();
    }

    if (rebuild && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _favoriteViewModel?.dispose();
    super.dispose();
  }

  Future<void> _openRatingDialog() async {
    if (_isRatingDialogOpen) return;

    final auth = context.read<AuthViewModel>();

    if (auth.status != AuthStatus.signedIn ||
        auth.storageCleanupInProgress) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('평점을 등록하려면 먼저 로그인해 주세요.'),
        ),
      );
      return;
    }

    final ratingService = context.read<RatingApiService>();
    final ratingSession = context.read<CurrentRatingSession>();
    final movieId = movie.id;
    final sessionVersion = auth.sessionVersion;

    setState(() {
      _isRatingDialogOpen = true;
    });

    try {
      final rating = await showDialog<double>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return RatingDialog(
            movieId: movieId,
            onSubmit: (score, comment) async {
              final created = await ratingService.createRatingV7(
                CreateRatingRequest(
                  movieId: movieId,
                  score: score,
                  comment: comment,
                ),
              );

              if (sessionVersion != auth.sessionVersion ||
                  auth.status != AuthStatus.signedIn) {
                return;
              }

              ratingSession.saveRating(created);
            },
          );
        },
      );

      if (!mounted || rating == null) return;

      if (sessionVersion != auth.sessionVersion ||
          auth.status != AuthStatus.signedIn) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${rating.toInt()}점을 등록했습니다.'),
          duration: const Duration(seconds: 2),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isRatingDialogOpen = false;
        });
      }
    }
  }

  Widget _buildFavoriteControl() {
    final vm = _favoriteViewModel;

    if (vm != null) {
      return ChangeNotifierProvider<FavoriteDetailViewModel>.value(
        value: vm,
        child: const FavoriteButton(),
      );
    }

    if (_auth.status == AuthStatus.signedIn &&
        _auth.memberStatus == MemberLoadStatus.error) {
      return SizedBox(
        width: 90,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.bookmark_border,
              color: AppColors.primary,
              size: 28,
            ),
            TextButton(
              onPressed: () => _auth.loadMember(force: true),
              child: const Text(
                '다시 시도',
                style: TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    if (_auth.status == AuthStatus.signedIn) {
      return const SizedBox(
        width: 80,
        height: 65,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.primary,
          ),
        ),
      );
    }

    return const SizedBox(
      width: 80,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bookmark_border,
            color: AppColors.textSecondary,
          ),
          SizedBox(height: 6),
          Text(
            '로그인 필요',
            style: TextStyle(fontSize: 11),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final releaseDate = movie.releaseDate;

    final year = releaseDate != null && releaseDate.isNotEmpty
        ? releaseDate.split('-').first
        : '개봉일 미정';

    final genreNames = widget.genres
        .where((genre) => movie.genreIds.contains(genre.id))
        .map((genre) => genre.name)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.white,
      appBar: AppBar(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(
            Icons.arrow_back,
            color: AppColors.textPrimary,
          ),
        ),
        title: const Text(
          'Cinema Archive',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(
              Icons.share_outlined,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          color: AppColors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed:
                  _isRatingDialogOpen ? null : _openRatingDialog,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
              icon: const Icon(
                Icons.rate_review_outlined,
                size: 18,
              ),
              label: const Text(
                '평점 남기기',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.25,
              child: TmdbPosterImage(
                posterPath:
                    movie.backdropPath ?? movie.posterPath,
                width: double.infinity,
                height: double.infinity,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                16,
                20,
                16,
                24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.start,
                          children: [
                            Text(
                              movie.title,
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              [year, ...genreNames].join(' · '),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color:
                                    AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildFavoriteControl(),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      RatingBarIndicator(
                        rating: (movie.voteAverage / 2)
                            .clamp(0.0, 5.0)
                            .toDouble(),
                        itemBuilder: (_, _) => const Icon(
                          Icons.star,
                          color: AppColors.primary,
                        ),
                        itemCount: 5,
                        itemSize: 20,
                        unratedColor: AppColors.fieldBorder,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        movie.voteAverage.toStringAsFixed(1),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        '/ 10',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (genreNames.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: genreNames.map((name) {
                        return Chip(
                          label: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          backgroundColor:
                              AppColors.statBackground,
                          side: BorderSide.none,
                          padding: EdgeInsets.zero,
                          visualDensity:
                              VisualDensity.compact,
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 28),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: AppColors.fieldBorder,
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '시놉시스',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    movie.overview.isEmpty
                        ? '줄거리 정보가 없어요.'
                        : movie.overview,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: AppColors.bodytext,
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
