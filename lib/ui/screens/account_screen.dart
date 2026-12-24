import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../enhanced/download/download_settings.dart';
import '../../providers/book_provider.dart';
import '../../providers/reader_tasks.dart';

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});
  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _savingReviewConsent = false;
  @override
  Widget build(BuildContext context) {
    final consent = ref.watch(reviewConsentProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('账号管理')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('平台账号', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      for (final site in ReaderSite.values) ...[
                        if (site != ReaderSite.values.first)
                          const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.person_outline_rounded),
                          title: Text('${site.label}小说'),
                          subtitle: const Text('暂未接入平台登录 · 无本地会话'),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text('当前版本不收集平台账号或登录凭据。评论开关只控制猫番的请求，无法授予平台访问权限。'),
                const SizedBox(height: 26),
                Text('评论访问', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('授权访问并自动加载评论'),
                        subtitle: const Text(
                          '仅在拥有合法访问与使用权时开启。开启后选中书籍自动读取评分与首批书评，下载时按收录设置匹配段评；可随时关闭。',
                        ),
                        value: consent.asData?.value ?? false,
                        onChanged: consent.isLoading || _savingReviewConsent
                            ? null
                            : (value) async {
                                setState(() => _savingReviewConsent = true);
                                try {
                                  await DownloadSettings.saveReviewConsent(
                                    value,
                                  );
                                  if (!mounted) return;
                                  ref.invalidate(reviewConsentProvider);
                                  if (!value) {
                                    ref
                                        .read(qimaoCollectorProvider)
                                        .clearCache();
                                    ref
                                            .read(fanqieRecentProvider.notifier)
                                            .state =
                                        const {};
                                    ref
                                            .read(
                                              qimaoReviewSessionsProvider
                                                  .notifier,
                                            )
                                            .state =
                                        const {};
                                    ref
                                            .read(
                                              qimaoTaskReviewsProvider.notifier,
                                            )
                                            .state =
                                        const {};
                                  } else {
                                    final book = ref.read(bookProvider).book;
                                    if (book != null) {
                                      await ref.read(
                                        autoBookReviewLoaderProvider,
                                      )(book);
                                    }
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('授权设置保存失败')),
                                    );
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(
                                      () => _savingReviewConsent = false,
                                    );
                                  }
                                }
                              },
                      ),
                      if (consent.hasError)
                        const ListTile(title: Text('无法读取授权设置，自动访问已禁用')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
