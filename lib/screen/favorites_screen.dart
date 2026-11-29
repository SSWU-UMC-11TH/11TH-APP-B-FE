import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models/favorite_list_item.dart';
import '../data/models/tmdb_movie_dto.dart';
import '../view_models/favorites_view_model.dart';
import '../view_models/load_phase.dart';
import '../widgets/movielog_button.dart';
import '../widgets/status/movie_loading_widget.dart';
import '../widgets/tmdb_movie_card.dart';

/// 마이페이지 > 내 즐겨찾기 (하단 NavigationBar 없음, 중앙 제목 + 뒤로가기)
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key, required this.onOpenMovie});

  /// 상세 화면으로 이동하고, 돌아올 때까지 기다립니다.
  final Future<void> Function(TmdbMovieDto movie) onOpenMovie;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FavoritesViewModel>().refresh();
    });
  }

  Future<void> _open(FavoritesViewModel vm, TmdbMovieDto movie) async {
    await widget.onOpenMovie(movie);
    if (!mounted) return;
    // 상세에서 해제하고 돌아오면 목록을 다시 조회합니다. (ViewModel도 현재 세션인지 다시 확인)
    await vm.refresh(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F8F6),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          '내 즐겨찾기',
          style: TextStyle(
            color: Color(0xFF6B4EFF),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Consumer<FavoritesViewModel>(
        builder: (context, vm, _) {
          switch (vm.phase) {
            case LoadPhase.idle:
            case LoadPhase.loading:
              return const MovieLoadingWidget();
            case LoadPhase.empty:
              return const Center(
                child: Text(
                  '아직 즐겨찾기한 영화가 없습니다.',
                  style: TextStyle(color: Colors.black54),
                ),
              );
            case LoadPhase.error:
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        vm.errorMessage ?? '조회 오류입니다.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      MovieLogButton(label: '다시 시도', onPressed: vm.refresh),
                    ],
                  ),
                ),
              );
            case LoadPhase.ready:
              return RefreshIndicator(
                onRefresh: vm.refresh,
                child: GridView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 16,
                    childAspectRatio: 0.65,
                  ),
                  itemCount: vm.items.length,
                  itemBuilder: (context, index) {
                    final item = vm.items[index];
                    final movie = item.movie;
                    if (movie == null) {
                      return _MissingMovieCard(
                        item: item,
                        onRetry: () => vm.retryMovie(item.favorite.movieId),
                      );
                    }
                    // 기존 영화 카드를 그대로 쓰고, 이동만 직접 처리합니다.
                    return TmdbMovieCard(
                      movie: movie,
                      onTap: () => _open(vm, movie),
                    );
                  },
                ),
              );
          }
        },
      ),
    );
  }
}

/// TMDB 영화 정보를 못 가져온 카드: 영화 #{movieId} placeholder + 이 카드만 재조회
class _MissingMovieCard extends StatelessWidget {
  const _MissingMovieCard({required this.item, required this.onRetry});

  final FavoriteListItem item;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFD8D2E0),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.broken_image_outlined, color: Colors.black45),
                const SizedBox(height: 8),
                Text(
                  item.errorMessage ?? '영화 정보가 없습니다.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
                const SizedBox(height: 8),
                MovieLogButton(
                  width: 110,
                  label: '정보 재조회',
                  isLoading: item.isRetrying,
                  onPressed: onRetry,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '영화 #${item.favorite.movieId}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
      ],
    );
  }
}
