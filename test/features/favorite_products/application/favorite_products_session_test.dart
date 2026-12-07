import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/core/result/app_result.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/favorite_products/application/favorite_products_controller.dart';
import 'package:vending_app/features/favorite_products/application/providers/favorite_products_providers.dart';
import 'package:vending_app/features/favorite_products/domain/entities/favorite_product_record.dart';
import 'package:vending_app/features/favorite_products/domain/entities/favorite_products_snapshot.dart';
import 'package:vending_app/features/favorite_products/domain/repositories/favorite_products_repository.dart';
import 'package:vending_app/features/product_master/application/providers/product_master_providers.dart';
import 'package:vending_app/features/product_master/data/fixtures/product_master_fixture.dart';
import 'package:vending_app/features/product_master/domain/entities/product.dart';
import 'package:vending_app/features/product_master/domain/repositories/product_repository.dart';

import '../../../support/session_test_auth.dart';

void main() {
  late SessionTestAuth auth;
  late _Favorites favorites;
  late ProviderContainer container;

  setUp(() async {
    auth = SessionTestAuth('a');
    favorites = _Favorites();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        favoriteProductsRepositoryProvider.overrideWithValue(favorites),
        productRepositoryProvider.overrideWithValue(_Products()),
      ],
    );
    container.listen(favoriteProductsControllerProvider, (_, _) {});
    await _settle();
  });

  tearDown(() async {
    container.dispose();
    await auth.close();
  });

  test(
    'an earlier account cannot replace the new account after a delayed load',
    () async {
      final controller = container.read(
        favoriteProductsControllerProvider.notifier,
      );
      final slow = Completer<AppResult<FavoriteProductsSnapshot>>();
      favorites.delayRead = slow;
      final first = controller.refresh();

      auth.switchTo('b');
      await _settle();
      await controller.refresh();
      slow.complete(_snapshot(0));
      await first;
      final state = container.read(favoriteProductsControllerProvider);
      expect(state.uid, 'b');
      expect(state.products, [ProductMasterFixture.products[1]]);
    },
  );

  test(
    'legacy materialization cannot start a second write after re-registration',
    () async {
      final controller = container.read(
        favoriteProductsControllerProvider.notifier,
      );
      favorites.delayRead = Completer<AppResult<FavoriteProductsSnapshot>>()
        ..complete(
          AppResult.success(
            FavoriteProductsSnapshot(
              legacyFavoriteNames: [ProductMasterFixture.products.first.name],
            ),
          ),
        );
      await controller.refresh();
      expect(
        container.read(favoriteProductsControllerProvider).isLegacyFallback,
        isTrue,
      );
      final pending = Completer<AppResult<bool>>();
      favorites.delayMigration = pending;
      final saved = controller.remove(ProductMasterFixture.products.first);
      expect(favorites.migrations, ['a']);
      auth.switchTo(null);
      await _settle();
      auth.switchTo('b');
      await _settle();
      pending.complete(const AppResult.success(true));
      final accepted = await saved;
      expect(favorites.writeOwners, isEmpty);
      expect(accepted, isFalse);
    },
  );

  test(
    'guest and same-UID re-login reject a pending mutation and its reload',
    () async {
      final controller = container.read(
        favoriteProductsControllerProvider.notifier,
      );
      await controller.refresh();
      final slow = Completer<AppResult<bool>>();
      favorites.delayWrite = slow;
      final saved = controller.add(ProductMasterFixture.products[2]);

      auth.switchTo(null);
      await _settle();
      expect(
        container.read(favoriteProductsControllerProvider).products,
        isEmpty,
      );
      expect(
        await controller.add(ProductMasterFixture.products.first),
        isFalse,
      );
      expect(
        await controller.remove(ProductMasterFixture.products.first),
        isFalse,
      );
      auth.switchTo('a');
      await _settle();
      await controller.refresh();
      final before = favorites.reads.length;
      slow.complete(const AppResult<bool>.success(true));
      expect(await saved, isFalse);
      expect(favorites.reads.length, before);
      expect(favorites.writeOwners, ['a']);
    },
  );
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);
AppResult<FavoriteProductsSnapshot> _snapshot(int index) => AppResult.success(
  FavoriteProductsSnapshot(
    records: [
      FavoriteProductRecord(
        productId: ProductMasterFixture.products[index].id.value,
        sortOrder: 0,
      ),
    ],
  ),
);

final class _Products extends Fake implements ProductRepository {
  @override
  Future<AppResult<List<Product>>> getProducts({
    bool activeOnly = true,
  }) async => AppResult.success(ProductMasterFixture.products);
}

final class _Favorites extends Fake implements FavoriteProductsRepository {
  final reads = <String>[];
  final writeOwners = <String>[];
  final migrations = <String>[];
  Completer<AppResult<FavoriteProductsSnapshot>>? delayRead;
  Completer<AppResult<bool>>? delayWrite;
  Completer<AppResult<bool>>? delayMigration;

  @override
  Future<AppResult<bool>> materializeLegacyFallback({
    required String uid,
    required List<String> productIds,
  }) {
    migrations.add(uid);
    return delayMigration!.future;
  }

  @override
  Future<AppResult<bool>> remove({
    required String uid,
    required String productId,
  }) async {
    writeOwners.add(uid);
    return const AppResult.success(true);
  }

  @override
  Future<AppResult<FavoriteProductsSnapshot>> load({
    required String uid,
  }) async {
    reads.add(uid);
    final pending = delayRead;
    delayRead = null;
    return pending == null ? _snapshot(uid == 'b' ? 1 : 0) : pending.future;
  }

  @override
  Future<AppResult<bool>> add({
    required String uid,
    required String productId,
    required int sortOrder,
  }) {
    writeOwners.add(uid);
    return delayWrite?.future ?? Future.value(const AppResult.success(true));
  }
}
