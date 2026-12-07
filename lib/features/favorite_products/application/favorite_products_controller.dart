import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/providers/account_session_scope.dart';
import '../../product_master/domain/entities/product.dart';
import 'favorite_products_state.dart';
import 'providers/favorite_products_providers.dart';

final favoriteProductsControllerProvider =
    NotifierProvider<FavoriteProductsController, FavoriteProductsState>(
      FavoriteProductsController.new,
      name: 'favoriteProductsControllerProvider',
    );

final class FavoriteProductsController extends Notifier<FavoriteProductsState> {
  int _latestRead = 0;

  @override
  FavoriteProductsState build() {
    ref.watch(accountSessionScopeProvider);
    return const FavoriteProductsState();
  }

  bool _current(AccountSessionIdentity owner) =>
      ref.mounted &&
      ref.read(accountSessionScopeProvider.notifier).isCurrent(owner);

  Future<void> refresh() async {
    final owner = ref.read(accountSessionScopeProvider);
    if (owner.uid == null || !_current(owner)) {
      clearForGuest();
      return;
    }
    if (!state.isMutating) await _load(owner, showLoading: true);
  }

  Future<bool> add(Product product) => _change(product, add: true);

  Future<bool> remove(Product product) => _change(product, add: false);

  Future<bool> _change(Product product, {required bool add}) async {
    final owner = ref.read(accountSessionScopeProvider);
    final uid = owner.uid;
    if (uid == null ||
        state.uid != uid ||
        state.isMutating ||
        state.isLoading ||
        !_current(owner)) {
      return false;
    }
    final current = state.currentView;
    state = state.copyWith(isMutating: true, clearFailure: true);
    final service = ref.read(favoriteProductsServiceProvider);
    final apply = add ? service.add : service.remove;
    final result = await apply(
      uid: uid,
      product: product,
      current: current,
      isCurrent: () => _current(owner),
    );
    if (!_current(owner)) return false;
    final failure = result.failureOrNull;
    if (failure != null) {
      state = state.copyWith(isMutating: false, failure: failure);
      return false;
    }
    await _load(owner, showLoading: false);
    return _current(owner);
  }

  void clearFailure() {
    state = state.copyWith(clearFailure: true);
  }

  void clearForGuest() {
    _latestRead++;
    state = const FavoriteProductsState();
  }

  Future<void> _load(
    AccountSessionIdentity owner, {
    required bool showLoading,
  }) async {
    final uid = owner.uid!;
    final request = ++_latestRead;
    final initial = state.uid == uid ? state : const FavoriteProductsState();
    state = initial.copyWith(
      isAuthenticated: true,
      uid: uid,
      isLoading: showLoading,
      clearFailure: true,
    );
    final result = await ref
        .read(favoriteProductsServiceProvider)
        .load(uid: uid);
    if (!_current(owner) || request != _latestRead) return;
    final view = result.valueOrNull;
    if (view == null) {
      state = state.copyWith(
        isLoading: false,
        isMutating: false,
        failure: result.failureOrNull,
      );
      return;
    }
    state = FavoriteProductsState(
      isAuthenticated: true,
      uid: uid,
      products: view.products,
      isLegacyFallback: view.isLegacyFallback,
      nextSortOrder: view.nextSortOrder,
    );
  }
}
