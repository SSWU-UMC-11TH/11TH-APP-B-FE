import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/session/session_guard.dart';
import 'package:flutter_application_1/data/models/tmdb_movie_dto.dart';
import 'package:flutter_application_1/data/services/favorite_api_service.dart';
import 'package:flutter_application_1/data/services/member_api_service.dart';
import 'package:flutter_application_1/data/services/rating_api_service.dart';
import 'package:flutter_application_1/data/services/sign_up_service.dart';
import 'package:flutter_application_1/data/services/tmdb_movie_service.dart';
import 'package:flutter_application_1/view_models/auth_view_model.dart';
import 'package:flutter_application_1/view_models/edit_profile_view_model.dart';
import 'package:flutter_application_1/view_models/favorite_detail_view_model.dart';
import 'package:flutter_application_1/view_models/favorites_view_model.dart';
import 'package:flutter_application_1/view_models/movie_home_view_model.dart';
import 'package:flutter_application_1/view_models/my_ratings_view_model.dart';
import 'package:flutter_application_1/view_models/paged_movies_view_model.dart';
import 'package:flutter_application_1/view_models/session_rating_store.dart';
import 'package:flutter_application_1/view_models/sign_up_view_model.dart';
import 'package:flutter_application_1/widgets/movielog_button.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../screen/edit_profile_screen.dart';
import '../screen/favorites_screen.dart';
import '../screen/home_screen.dart';
import '../screen/login_screen.dart';
import '../screen/main_screen.dart';
import '../screen/movie_detail_loader.dart';
import '../screen/movie_list_screen.dart';
import '../screen/movie_search_screen.dart';
import '../screen/my_page_screen.dart';
import '../screen/my_ratings_screen.dart';
import '../screen/sign_up_screen.dart';
import '../screen/splash_screen.dart';

/// 인증 상태별 화면 이동 규칙. redirect 안에서는 상태만 읽고 판단합니다. (API 호출 X)
String? authRedirect(AuthStatus status, String location) {
  const publicPaths = {'/login', '/register'};
  final atStart = location == '/start';
  final atPublic = publicPaths.contains(location);

  return switch (status) {
    // 토큰 확인 중 또는 확인 실패(재시도 버튼): 스플래시 화면 유지
    AuthStatus.initializing || AuthStatus.retryRequired => atStart ? null : '/start',
    // 로그아웃 또는 로그인 요청 중: 공개 화면만 허용
    AuthStatus.signedOut || AuthStatus.authenticating => atPublic ? null : '/login',
    // 로그인됨: 스플래시와 로그인·회원가입 화면은 홈으로 보냄
    AuthStatus.signedIn => (atStart || atPublic) ? '/home' : null,
  };
}

class AppRouter {
  AppRouter._();

  static final rootNavigatorKey = GlobalKey<NavigatorState>();

  static GoRouter createRouter(AuthViewModel authViewModel) {
    return GoRouter(
      initialLocation: '/start',
      navigatorKey: rootNavigatorKey,
      refreshListenable: authViewModel, // 인증 상태가 바뀌면 redirect를 다시 실행합니다.
      redirect: (context, state) =>
          authRedirect(authViewModel.status, state.uri.path),
      routes: [
        GoRoute(
          path: '/start', // 스플래시: 토큰 확인 중 / 확인 실패 시 재시도
          builder: (context, state) {
            final auth = context.watch<AuthViewModel>();
            return SplashScreen(
              message: auth.message,
              onRetry: auth.status == AuthStatus.retryRequired
                  ? auth.restoreSession
                  : null,
            );
          },
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/register',
          builder: (context, state) => ChangeNotifierProvider<SignUpViewModel>(
            create: (context) => SignUpViewModel(context.read<SignUpService>()),
            child: const SignUpScreen(),
          ),
        ),
        ShellRoute(
          builder: (context, state, child) {
            return MainScreen(
              currentIndex: indexFromLocation(state.uri.path),
              child: child,
            );
          },
          routes: [
            GoRoute(
              path: '/home',
              builder: (context, state) =>
                  ChangeNotifierProvider<MovieHomeViewModel>(
                create: (context) => MovieHomeViewModel(
                  context.read<TmdbMovieService>(),
                )..loadPopular(),
                child: const HomeScreen(),
              ),
            ),
            GoRoute(
              path: '/movies',
              // 9주차: 5주차 30개 수집(MovieListViewModel) 대신 page 단위 PagedMoviesViewModel
              builder: (context, state) =>
                  ChangeNotifierProvider<PagedMoviesViewModel>(
                create: (context) => PagedMoviesViewModel(
                  tmdbApi: context.read<TmdbMovieService>(),
                )..loadInitial(),
                child: const MovieListScreen(),
              ),
              routes: [
                // 정적인 search를 동적인 :movieId보다 먼저 등록합니다. (search가 영화 ID로 해석되지 않게)
                GoRoute(
                  path: 'search',
                  parentNavigatorKey: rootNavigatorKey, // 하단 NavigationBar를 가림
                  builder: (context, state) =>
                      ChangeNotifierProvider<PagedMoviesViewModel>(
                    // 영화 목록과는 별도의 인스턴스
                    create: (_) => PagedMoviesViewModel(
                      tmdbApi: context.read<TmdbMovieService>(),
                    ),
                    child: MovieSearchScreen(
                      onOpenMovie: (movie) async {
                        await context.push('/movies/${movie.id}', extra: movie);
                      },
                    ),
                  ),
                ),
                GoRoute(
                  path: ':movieId',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (context, state) {
                    // movieId는 URL 식별자(TmdbMovieDto.id)로만 씁니다.
                    final id =
                        int.tryParse(state.pathParameters['movieId'] ?? '');
                    if (id == null || id < 1) {
                      return Scaffold(
                        appBar: AppBar(),
                        body: const Center(child: Text('영화 ID가 올바르지 않습니다.')),
                      );
                    }
                    final auth = context.watch<AuthViewModel>();
                    final member = auth.member;
                    final guard = context.read<SessionGuard>();
                    // 내 정보가 준비되고 현재 세션과 일치할 때까지 로딩을 보여 줍니다.
                    if (member == null || guard.accountId != member.email) {
                      return _MemberGate(
                        title: '',
                        hasError: auth.memberStatus == MemberLoadStatus.error,
                        onRetry: () => auth.loadMember(force: true),
                      );
                    }
                    // extra가 없으면(직접 접근·Deep Link) Loader가 TMDB에서 다시 조회합니다.
                    final extra = state.extra;
                    return ChangeNotifierProvider<FavoriteDetailViewModel>(
                      // 계정이나 세션이 바뀌면 이전 사용자의 ViewModel을 버리고 새로 만듭니다.
                      key: ValueKey('${member.email}:${guard.generation}'),
                      create: (_) => FavoriteDetailViewModel(
                        movieId: id,
                        favoriteApi: context.read<FavoriteApiService>(),
                        sessionGuard: guard,
                        accountId: member.email,
                        onSessionExpired: auth.expireSession,
                      ),
                      child: MovieDetailLoader(
                        movieId: id,
                        initialMovie: extra is TmdbMovieDto && extra.id == id
                            ? extra
                            : null,
                      ),
                    );
                  },
                ),
              ],
            ),
            GoRoute(
              path: '/my',
              builder: (context, state) => const MyPageScreen(),
              routes: [
                GoRoute(
                  path: 'ratings', // 최종 경로: /my/ratings
                  parentNavigatorKey: rootNavigatorKey, // 하단 NavigationBar를 가림
                  // 7주차까지 쓰던 memberId 대신 토큰 기반 Service와 현재 세션 평점을 사용합니다.
                  builder: (context, state) =>
                      ChangeNotifierProvider<MyRatingsViewModel>(
                    create: (context) => MyRatingsViewModel(
                      context.read<RatingApiService>(),
                      context.read<TmdbMovieService>(),
                      context.read<SessionRatingStore>(),
                      context.read<AuthViewModel>(),
                    )..load(),
                    child: const MyRatingsScreen(),
                  ),
                ),
                // 9주차: 마이페이지 > 내 즐겨찾기 (최종 경로: /my/favorites)
                GoRoute(
                  path: 'favorites',
                  parentNavigatorKey: rootNavigatorKey, // 하단 NavigationBar를 가림
                  builder: (context, state) {
                    final auth = context.watch<AuthViewModel>();
                    final member = auth.member;
                    final guard = context.read<SessionGuard>();
                    if (member == null || guard.accountId != member.email) {
                      return _MemberGate(
                        title: '내 즐겨찾기',
                        hasError: auth.memberStatus == MemberLoadStatus.error,
                        onRetry: () => auth.loadMember(force: true),
                      );
                    }
                    return ChangeNotifierProvider<FavoritesViewModel>(
                      // 계정 A → B로 바뀌면 key가 달라져 이전 계정의 목록 상태를 버립니다.
                      key: ValueKey('${member.email}:${guard.generation}'),
                      create: (_) => FavoritesViewModel(
                        favoriteApi: context.read<FavoriteApiService>(),
                        tmdbApi: context.read<TmdbMovieService>(),
                        sessionGuard: guard,
                        accountId: member.email,
                        onSessionExpired: auth.expireSession,
                      ),
                      child: FavoritesScreen(
                        onOpenMovie: (movie) async {
                          await context.push('/movies/${movie.id}', extra: movie);
                        },
                      ),
                    );
                  },
                ),
                GoRoute(
                  path: 'profile/edit', // 최종 경로: /my/profile/edit
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (context, state) {
                    final auth = context.watch<AuthViewModel>();
                    if (auth.member == null) {
                      return Scaffold(
                        appBar: AppBar(
                          centerTitle: true,
                          title: const Text('프로필 수정'),
                        ),
                        body: Center(
                          child: auth.memberStatus == MemberLoadStatus.error
                              ? MovieLogButton(
                                  label: '다시 시도',
                                  onPressed: () =>
                                      auth.loadMember(force: true),
                                )
                              : const CircularProgressIndicator(),
                        ),
                      );
                    }
                    return ChangeNotifierProvider<EditProfileViewModel>(
                      create: (context) => EditProfileViewModel(
                        context.read<MemberApiService>(),
                        auth,
                      ),
                      child: const EditProfileScreen(),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static int indexFromLocation(String path) {
    if (path.startsWith('/movies')) return 1;
    if (path.startsWith('/my')) return 2;
    return 0;
  }
}

/// 내 정보(member)가 아직 없거나 세션 연결 전일 때 보여주는 화면.
/// 처음 들어왔을 때 내 정보를 한 번 요청하고(이미 불러오는 중이면 무시됨),
/// 실패하면 로딩만 계속 보여주지 않고 재시도 버튼을 보여줍니다.
class _MemberGate extends StatefulWidget {
  const _MemberGate({
    required this.title,
    required this.hasError,
    required this.onRetry,
  });

  final String title;
  final bool hasError;
  final VoidCallback onRetry;

  @override
  State<_MemberGate> createState() => _MemberGateState();
}

class _MemberGateState extends State<_MemberGate> {
  @override
  void initState() {
    super.initState();
    if (!widget.hasError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onRetry();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(centerTitle: true, title: Text(widget.title)),
      body: Center(
        child: widget.hasError
            ? MovieLogButton(label: '내 정보 다시 조회', onPressed: widget.onRetry)
            : const CircularProgressIndicator(),
      ),
    );
  }
}
