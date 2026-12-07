import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/v2_color_tokens.dart';
import '../../../app/theme/v2_radius.dart';
import '../../../app/theme/v2_spacing.dart';
import '../application/machine_registration_controller.dart';
import 'v2_registration_home_action.dart';

class V2RegistrationMethodScreen extends ConsumerWidget {
  const V2RegistrationMethodScreen({
    super.key,
    this.onPhotoSelected,
    this.onManufacturerSelected,
  });

  /// Phase 7 connection point. Null keeps the photo route unavailable while
  /// Phase 6 is being implemented.
  final VoidCallback? onPhotoSelected;

  /// P6-07 connection point.
  final VoidCallback? onManufacturerSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登録方法'),
        actions: V2RegistrationHomeAction.appBarActions(context, ref),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(V2Spacing.lg),
          children: <Widget>[
            Text(
              '自販機をどう登録しますか？',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: V2Spacing.xs),
            Text(
              '実物を確認できる方法を選んでください。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: V2Spacing.lg),
            _RegistrationMethodCard(
              key: const Key('registrationPhotoMethodCard'),
              icon: Icons.photo_camera_outlined,
              title: '写真から登録',
              description: '自販機を撮影し、ブランドと商品の候補を実物と見比べて選びます。',
              actionLabel: onPhotoSelected == null ? '準備中' : '写真から登録',
              onPressed: onPhotoSelected == null
                  ? null
                  : () {
                      ref
                          .read(machineRegistrationControllerProvider.notifier)
                          .choosePhotoMethod();
                      onPhotoSelected?.call();
                    },
            ),
            const SizedBox(height: V2Spacing.md),
            _RegistrationMethodCard(
              key: const Key('registrationManufacturerMethodCard'),
              icon: Icons.local_drink_outlined,
              title: 'メーカーから簡単登録',
              description: '写真がなくても登録できます。代表商品は「あるかも」と表示されます。',
              actionLabel: 'メーカーを選ぶ',
              onPressed: onManufacturerSelected == null
                  ? null
                  : () {
                      ref
                          .read(machineRegistrationControllerProvider.notifier)
                          .chooseManufacturerMethod();
                      onManufacturerSelected?.call();
                    },
              emphasized: true,
            ),
            const SizedBox(height: V2Spacing.md),
            const _PhaseNotice(),
          ],
        ),
      ),
    );
  }
}

class _RegistrationMethodCard extends StatelessWidget {
  const _RegistrationMethodCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onPressed,
    this.emphasized = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback? onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = V2ColorTokens.of(context);

    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceElevated,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: V2Radius.card,
        side: BorderSide(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(V2Spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primarySoft,
                    borderRadius: V2Radius.control,
                  ),
                  child: Icon(icon, color: colors.primaryStrong, size: 25),
                ),
                const SizedBox(width: V2Spacing.md),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: V2Spacing.md),
            Text(
              description,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: V2Spacing.lg),
            if (emphasized)
              FilledButton(
                key: const Key('registrationManufacturerMethodButton'),
                onPressed: onPressed,
                child: Text(actionLabel),
              )
            else
              OutlinedButton(
                key: const Key('registrationPhotoMethodButton'),
                onPressed: onPressed,
                child: Text(actionLabel),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhaseNotice extends StatelessWidget {
  const _PhaseNotice();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(
          Icons.info_outline_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: V2Spacing.xs),
        Expanded(
          child: Text(
            'ブランドが不明な場合は、メーカー選択で「分からない」を選べます。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
