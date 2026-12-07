import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/providers/account_bound_functions.dart';
import '../../auth/application/providers/account_session_scope.dart';

abstract interface class BlockedContentGateway {
  Future<Object?> getBlockedContentIds();
  Future<Object?> resolveContentBlockMode(Map<String, Object?> data);
  Future<void> change({
    required String operation,
    required Map<String, Object?> data,
  });
}

final class FirebaseBlockedContentGateway implements BlockedContentGateway {
  FirebaseBlockedContentGateway(this._functions);

  final AccountBoundFunctions _functions;

  @override
  Future<Object?> getBlockedContentIds() async =>
      (await _functions.call<Object?>('getBlockedContentIds'))
          .data;

  @override
  Future<Object?> resolveContentBlockMode(Map<String, Object?> data) async =>
      (await _functions.call<Object?>('resolveContentBlockMode', data))
          .data;

  @override
  Future<void> change({
    required String operation,
    required Map<String, Object?> data,
  }) async {
    await _functions.call<Object?>(operation, data);
  }
}

final blockedContentGatewayProvider = Provider<BlockedContentGateway>(
  (ref) => FirebaseBlockedContentGateway(ref.watch(accountBoundFunctionsProvider)),
  name: 'blockedContentGatewayProvider',
);

enum ContentBlockMode { actor, content }

final class ContentBlockTarget {
  const ContentBlockTarget({
    required this.targetType,
    required this.machineId,
    this.photoId,
    this.productId,
  });

  final String targetType;
  final String machineId;
  final String? photoId;
  final String? productId;

  @override
  bool operator ==(Object other) =>
      other is ContentBlockTarget &&
      other.targetType == targetType &&
      other.machineId == machineId &&
      other.photoId == photoId &&
      other.productId == productId;

  @override
  int get hashCode => Object.hash(targetType, machineId, photoId, productId);

  Map<String, Object?> toMap() => <String, Object?>{
    'targetType': targetType,
    'machineId': machineId,
    'photoId': photoId,
    'productId': productId,
  };
}

final contentBlockModeProvider =
    FutureProvider.family<ContentBlockMode, ContentBlockTarget>((
      ref,
      target,
    ) async {
      final owner = ref.watch(accountSessionScopeProvider);
      if (owner.uid == null ||
          !ref.read(accountSessionScopeProvider.notifier).isCurrent(owner)) {
        return ContentBlockMode.content;
      }
      final data = await ref
          .watch(blockedContentGatewayProvider)
          .resolveContentBlockMode(target.toMap());
      if (data is Map && data['blockMode'] == 'actor') {
        return ContentBlockMode.actor;
      }
      return ContentBlockMode.content;
    }, name: 'contentBlockModeProvider');

final blockedContentProvider =
    NotifierProvider<BlockedContentController, BlockedContentState>(
      BlockedContentController.new,
    );

final class BlockedContentState {
  const BlockedContentState({
    this.machineIds = const <String>{},
    this.photoIds = const <String>{},
    this.productIds = const <String>{},
    this.blocks = const <BlockedContentEntry>[],
  });

  final Set<String> machineIds;
  final Set<String> photoIds;
  final Set<String> productIds;
  final List<BlockedContentEntry> blocks;
}

final class BlockedContentEntry {
  const BlockedContentEntry({
    required this.handle,
    required this.kind,
    required this.targetType,
    this.machineId,
    this.photoId,
    this.productId,
  });
  final String handle;
  final String kind;
  final String targetType;
  final String? machineId;
  final String? photoId;
  final String? productId;
}

final class BlockedContentController extends Notifier<BlockedContentState> {
  int _readRevision = 0;

  @override
  BlockedContentState build() {
    final owner = ref.watch(accountSessionScopeProvider);
    if (owner.uid != null) {
      Future.microtask(() {
        if (_current(owner)) return refresh();
      });
    }
    return const BlockedContentState();
  }

  bool _current(AccountSessionIdentity owner) =>
      ref.mounted &&
      ref.read(accountSessionScopeProvider.notifier).isCurrent(owner);

  Future<void> refresh() async {
    final owner = ref.read(accountSessionScopeProvider);
    if (owner.uid == null || !_current(owner)) return;
    final revision = ++_readRevision;
    try {
      final data = await ref
          .read(blockedContentGatewayProvider)
          .getBlockedContentIds();
      if (data is! Map) return;
      Set<String> ids(String key) => ((data[key] as List?) ?? const <Object>[])
          .whereType<String>()
          .toSet();
      if (!_current(owner) || revision != _readRevision) return;
      state = BlockedContentState(
        machineIds: ids('machineIds'),
        photoIds: ids('photoIds'),
        productIds: ids('productIds'),
        blocks: ((data['blocks'] as List?) ?? const <Object>[])
            .whereType<Map>()
            .map(
              (item) => BlockedContentEntry(
                handle: item['handle'] as String? ?? '',
                kind: item['kind'] as String? ?? 'content',
                targetType: item['targetType'] as String? ?? 'machine',
                machineId: item['machineId'] as String?,
                photoId: item['photoId'] as String?,
                productId: item['productId'] as String?,
              ),
            )
            .where((item) => item.handle.isNotEmpty)
            .toList(),
      );
    } catch (_) {
      if (!_current(owner) || revision != _readRevision) return;
      state = const BlockedContentState();
    }
  }

  Future<bool> block({
    required String targetType,
    required String machineId,
    String? photoId,
    String? productId,
  }) =>
      _change('blockContentSource', targetType, machineId, photoId, productId);

  Future<bool> unblock({
    required String targetType,
    required String machineId,
    String? photoId,
    String? productId,
  }) => _change(
    'unblockContentSource',
    targetType,
    machineId,
    photoId,
    productId,
  );

  Future<bool> unblockHandle(String handle) =>
      _apply('unblockContentSource', <String, Object?>{'handle': handle});

  Future<bool> _change(
    String name,
    String targetType,
    String machineId,
    String? photoId,
    String? productId,
  ) => _apply(name, <String, Object?>{
    'targetType': targetType,
    'machineId': machineId,
    'photoId': photoId,
    'productId': productId,
  });

  Future<bool> _apply(String name, Map<String, Object?> data) async {
    final owner = ref.read(accountSessionScopeProvider);
    if (owner.uid == null || !_current(owner)) return false;
    try {
      await ref
          .read(blockedContentGatewayProvider)
          .change(operation: name, data: data);
      if (!_current(owner)) return false;
      await refresh();
      return _current(owner);
    } catch (_) {
      return false;
    }
  }

  void clear() {
    _readRevision++;
    state = const BlockedContentState();
  }
}
