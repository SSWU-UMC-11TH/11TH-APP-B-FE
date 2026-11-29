import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/models/tmdb_movie_dto.dart';
import '../view_models/load_phase.dart';
import '../view_models/paged_movies_view_model.dart';
import '../widgets/movie_page_footer.dart';
import '../widgets/movielog_button.dart';
import '../widgets/status/movie_loading_widget.dart';
import '../widgets/tmdb_movie_card.dart';

/// 영화 검색 (/movies/search) — 하단 NavigationBar 없음, 중앙 제목 + 뒤로가기
/// 글자를 입력할 때마다 요청하지 않고, 제출할 때만 page 1부터 요청합니다.
class MovieSearchScreen extends StatefulWidget {
  const MovieSearchScreen({super.key, required this.onOpenMovie});

  final Future<void> Function(TmdbMovieDto movie) onOpenMovie;

  @override
  State<MovieSearchScreen> createState() => _MovieSearchScreenState();
}

class _MovieSearchScreenState extends State<MovieSearchScreen> {
  final _text = TextEditingController();
  String _submittedQuery = '';
  String? _inputError;

  void _submitSearch(String value) {
    final query = value.trim();
    if (query.isEmpty) {
      // 빈 검색어는 서버에 보내지 않습니다.
      setState(() => _inputError = '검색어를 입력해 주세요.');
      return;
    }
    setState(() {
      _inputError = null;
      _submittedQuery = query;
    });
    FocusScope.of(context).unfocus();
    // 새 검색은 이전 결과를 비우고 page 1부터 (generation으로 이전 검색어의 늦은 응답 무시)
    context.read<PagedMoviesViewModel>().loadInitial(query: query);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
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
          '영화 검색',
          style: TextStyle(
            color: Color(0xFF6B4EFF),
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _submitSearch,
                    decoration: InputDecoration(
                      hintText: '영화 제목을 입력하세요',
                      errorText: _inputError,
                      filled: true,
                      fillColor: Colors.grey[100],
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '검색',
                  onPressed: () => _submitSearch(_text.text),
                  icon: const Icon(Icons.search, color: Color(0xFF6B4EFF)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Consumer<PagedMoviesViewModel>(
              builder: (context, vm, _) {
                switch (vm.phase) {
                  case LoadPhase.idle: // 처음 진입한 상태
                    return const Center(
                      child: Text(
                        '검색어를 입력해 주세요.',
                        style: TextStyle(color: Colors.black54),
                      ),
                    );
                  case LoadPhase.loading:
                    return const MovieLoadingWidget();
                  case LoadPhase.error:
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(vm.errorMessage ?? '조회 오류입니다.'),
                          const SizedBox(height: 16),
                          MovieLogButton(
                            label: '다시 시도',
                            onPressed: () =>
                                vm.loadInitial(query: _submittedQuery),
                          ),
                        ],
                      ),
                    );
                  case LoadPhase.empty: // 요청은 성공했지만 결과가 없는 상태
                    return Center(
                      child: Text(
                        '"$_submittedQuery" 검색 결과가 없습니다.',
                        style: const TextStyle(color: Colors.black54),
                      ),
                    );
                  case LoadPhase.ready:
                    return CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          sliver: SliverGrid.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 16,
                              childAspectRatio: 0.65,
                            ),
                            itemCount: vm.movies.length,
                            itemBuilder: (context, index) {
                              final movie = vm.movies[index];
                              return TmdbMovieCard(
                                movie: movie,
                                onTap: () => widget.onOpenMovie(movie),
                              );
                            },
                          ),
                        ),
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
