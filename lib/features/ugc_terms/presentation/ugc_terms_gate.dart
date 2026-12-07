import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../auth/application/providers/account_bound_functions.dart';
import '../../auth/application/providers/account_session_scope.dart';

abstract final class UgcTermsGate {
  static const _version = '2026-09-06';

  static Future<bool> ensure(BuildContext context, WidgetRef ref) async {
    final owner = ref.read(accountSessionScopeProvider);
    final scope = ref.read(accountSessionScopeProvider.notifier);
    bool isCurrent() => scope.isCurrent(owner);
    if (owner.uid == null || !isCurrent()) return false;
    final consentService = ref.read(ugcTermsConsentServiceProvider);
    try {
      if (await consentService.hasAcceptedCurrentTerms()) return context.mounted && isCurrent();
    } on FirebaseFunctionsException {
      if (context.mounted && isCurrent()) _error(context);
      return false;
    }
    if (!context.mounted || !isCurrent()) return false;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const UgcTermsSheet(),
    );
    if (accepted != true || !context.mounted || !isCurrent()) return false;
    try {
      await consentService.acceptCurrentTerms();
      return context.mounted && isCurrent();
    } on FirebaseFunctionsException {
      if (context.mounted && isCurrent()) _error(context);
      return false;
    }
  }

  static void _error(BuildContext context) => ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('投稿ルールを確認できませんでした。時間をおいて再度お試しください。')),
  );
}

abstract interface class UgcTermsConsentService {
  Future<bool> hasAcceptedCurrentTerms();

  Future<void> acceptCurrentTerms();
}

final ugcTermsConsentServiceProvider = Provider<UgcTermsConsentService>(
  (ref) => CallableUgcTermsConsentService(ref.watch(accountBoundFunctionsProvider)),
);

final class CallableUgcTermsConsentService implements UgcTermsConsentService {
  CallableUgcTermsConsentService(this._functions);

  final AccountBoundFunctions _functions;

  @override
  Future<bool> hasAcceptedCurrentTerms() async {
    final result = await _functions.call<Map<Object?, Object?>>('getUgcTermsConsent');
    return result.data['accepted'] == true;
  }

  @override
  Future<void> acceptCurrentTerms() async {
    await _functions.call<Map<Object?, Object?>>('acceptUgcTerms', <String, Object?>{'version': UgcTermsGate._version});
  }
}

class UgcTermsSheet extends StatelessWidget {
  const UgcTermsSheet({super.key});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text('投稿ルールの確認', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        const Text('自販機ナビでは、みんなが安心して使えるよう投稿ルールを設けています。'),
        const SizedBox(height: 12),
        const Text('虚偽情報、個人情報、危険・違法な内容、不適切な画像や文章、権利侵害、嫌がらせ、スパムは投稿しないでください。'),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => launchUrl(Uri.parse('https://vendingnavi.web.app/terms'), mode: LaunchMode.externalApplication),
          child: const Text('利用規約・投稿ルールを見る'),
        ),
        const SizedBox(height: 20),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('同意して続ける'))),
        Center(child: TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル'))),
      ]),
    ),
  );
}
