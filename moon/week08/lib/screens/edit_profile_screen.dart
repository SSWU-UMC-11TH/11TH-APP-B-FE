import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../view_models/auth_view_model.dart';
import '../view_models/edit_profile_view_model.dart';
import '../widgets/movielog_button.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();

    final member = context.read<AuthViewModel>().member;
    _controller = TextEditingController(
      text: member?.nickname ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final viewModel = context.read<EditProfileViewModel>();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);

    final success = await viewModel.save(_controller.text);

    if (!mounted) return;

    if (success) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('프로필을 수정했어요.'),
        ),
      );
      router.pop();
    } else if (viewModel.message != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(viewModel.message!),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = context.select<AuthViewModel, String?>(
      (auth) => auth.member?.email,
    );

    return Consumer<EditProfileViewModel>(
      builder: (context, viewModel, child) {
        final saving =
            viewModel.status == EditProfileStatus.saving;

        return PopScope(
          canPop: !saving,
          child: Scaffold(
            appBar: AppBar(
              centerTitle: true,
              title: const Text('프로필 수정'),
            ),

            // 키보드가 올라와도 스크롤할 수 있도록 수정
            body: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 48,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            initialValue: email,
                            enabled: false,
                            decoration: const InputDecoration(
                              labelText: '이메일',
                            ),
                          ),

                          const SizedBox(height: 16),

                          TextField(
                            controller: _controller,
                            enabled: !saving,
                            maxLength: 12,
                            decoration: InputDecoration(
                              labelText: '닉네임',
                              errorText: viewModel.nicknameError,
                            ),
                          ),

                          // 화면이 충분히 높을 때는
                          // 저장 버튼을 아래쪽에 배치
                          const Spacer(),

                          SizedBox(
                            width: double.infinity,
                            child: MovieLogButton(
                              label: '저장',
                              isLoading: saving,
                              onPressed: saving ? null : _submit,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
