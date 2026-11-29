import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../data/models/tmdb_genre_dto.dart';
import '../data/services/tmdb_movie_service.dart';
import '../view_models/load_phase.dart';
import '../view_models/paged_movies_view_model.dart';
import '../widgets/movie_page_footer.dart';
import '../widgets/status/movie_empty_widget.dart';
import '../widgets/status/movie_error_widget.dart';
import '../widgets/status/movie_loading_widget.dart';
import '../widgets/tmdb_movie_card.dart';

/// 영화 목록 — 9주차: 5주차의 "최대 30개 수집" 대신 첫 page만 보여주고 "더 보기"로 이어서 불러옵니다.
class MovieListScreen extends StatefulWidget {
  const MovieListScreen({super.key});

  @override
  State<MovieListScreen> createState() => _MovieListScreenState();
}

class _MovieListScreenState extends State<MovieListScreen> {
  // 장르 목록은 화면이 처음 만들어질 때 한 번만 가져옵니다. (build마다 요청 X)
  late final Future<List<TmdbGenreDto>> _genresFuture;

  @override
  void initState() {
    super.initState();
    _genresFuture = context.read<TmdbMovieService>().fetchGenres();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('영화'),
        actions: [
          IconButton(
            tooltip: '영화 검색',
            icon: const Icon(Icons.search),
            onPressed: () => context.push('/movies/search'),
          ),
        ],
      ),
      body: Column(
        children: [
          // 장르 Chip 목록. 장르를 바꾸면 이전 목록을 비우고 첫 page부터 다시 불러옵니다.
          SizedBox(
            height: 50,
            child: FutureBuilder<List<TmdbGenreDto>>(
              future: _genresFuture,
              builder: (context, snapshot) {
                final genres = snapshot.data ?? const <TmdbGenreDto>[];
                return Consumer<PagedMoviesViewModel>(
                  builder: (context, vm, child) {
                    return ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      children: [
                        _GenreChip(
                          label: '전체',
                          selected: vm.selectedGenreId == null,
                          onSelected: () => vm.loadInitial(genreId: null),
                        ),
                        for (final genre in genres)
                          _GenreChip(
                            label: genre.name,
                            selected: vm.selectedGenreId == genre.id,
                            onSelected: () => vm.loadInitial(genreId: genre.id),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Consumer<PagedMoviesViewModel>(
              builder: (context, vm, child) {
                switch (vm.phase) {
                  case LoadPhase.idle:
                  case LoadPhase.loading:
                    return const MovieLoadingWidget();
                  case LoadPhase.error:
                    return MovieErrorWidget(
                      onRetry: () =>
                          vm.loadInitial(genreId: vm.selectedGenreId),
                    );
                  case LoadPhase.empty:
                    return const MovieEmptyWidget();
                  case LoadPhase.ready:
                    return CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                          sliver: SliverGrid.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 16,
                              childAspectRatio: 0.65,
                            ),
                            itemCount: vm.movies.length,
                            itemBuilder: (context, index) =>
                                TmdbMovieCard(movie: vm.movies[index]),
                          ),
                        ),
                        // 카드 목록 아래 footer: 더 보기 / 추가 로딩 / 재시도 / 끝
                        SliverToBoxAdapter(child: MoviePageFooter(vm: vm)),
                      ],
                    );
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GenreChip extends StatelessWidget {
  const _GenreChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onSelected(),
      ),
    );
  }
}
