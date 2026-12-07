import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vending_app/core/firebase/firebase_providers.dart';
import 'package:vending_app/features/auth/application/providers/auth_providers.dart';
import 'package:vending_app/features/favorite_products/application/providers/favorite_products_providers.dart';
import 'package:vending_app/features/user_profile/application/providers/user_profile_providers.dart';

import '../../../support/session_test_auth.dart';

void main() {
  late _Firestore firestore;
  late SessionTestAuth auth;
  late ProviderContainer container;
  setUp(() async {
    firestore = _Firestore();
    auth = SessionTestAuth('a');
    container = ProviderContainer(
      overrides: [
        firestoreProvider.overrideWithValue(firestore),
        authRepositoryProvider.overrideWithValue(auth),
      ],
    );
    container.listen(userProfileDataSourceProvider, (_, _) {});
    container.listen(favoriteProductsDataSourceProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
  });
  tearDown(() async {
    container.dispose();
    await auth.close();
  });

  for (final action in ['create-profile', 'rename-profile', 'add-favorite']) {
    test(
      '$action drops a write if the account leaves during transaction.get',
      () async {
        firestore.readBarrier = Completer<void>();
        final profiles = container.read(userProfileDataSourceProvider);
        final favorites = container.read(favoriteProductsDataSourceProvider);
        final pending = switch (action) {
          'create-profile' => profiles.getOrCreateProfile(uid: 'a'),
          'rename-profile' => profiles.saveDisplayName(
            uid: 'a',
            displayName: '旧名',
          ),
          _ => favorites.add(uid: 'a', productId: 'tea', sortOrder: 0),
        };
        await firestore.readStarted.future;
        auth.switchTo(null);
        await Future<void>.delayed(Duration.zero);
        auth.switchTo('a');
        await Future<void>.delayed(Duration.zero);
        firestore.readBarrier!.complete();
        final outcome = await _outcome(pending);
        expect(firestore.writes, isEmpty);
        expect(outcome, isA<StateError>());
        expect(firestore.reads, [
          action == 'add-favorite'
              ? 'users/a/favorite_products/tea'
              : 'users/a',
        ]);
      },
    );
  }

  test(
    'SDK retry cannot read or create a profile after a switch to B',
    () async {
      firestore.exists = true;
      firestore.retryBarrier = Completer<void>();
      final pending = container
          .read(userProfileDataSourceProvider)
          .getOrCreateProfile(uid: 'a');
      await firestore.retryReady.future;
      auth.switchTo('b');
      await Future<void>.delayed(Duration.zero);
      firestore.exists = false;
      firestore.retryBarrier!.complete();
      final outcome = await _outcome(pending);
      expect(firestore.reads, ['users/a']);
      expect(firestore.writes, isEmpty);
      expect(outcome, isA<StateError>());
    },
  );

  test(
    'stale favorites list cannot initiate reads of profile and migration state',
    () async {
      firestore.readBarrier = Completer<void>();
      final pending = container
          .read(favoriteProductsDataSourceProvider)
          .load(uid: 'a');
      await firestore.readStarted.future;
      auth.switchTo('b');
      await Future<void>.delayed(Duration.zero);
      firestore.readBarrier!.complete();
      final outcome = await _outcome(pending);
      expect(firestore.reads, ['users/a/favorite_products']);
      expect(outcome, isA<StateError>());
    },
  );

  test(
    'current session still creates missing profile and favorite only for the requested owner',
    () async {
      final profiles = container.read(userProfileDataSourceProvider);
      final favorites = container.read(favoriteProductsDataSourceProvider);
      await profiles.getOrCreateProfile(uid: 'a');
      await favorites.add(uid: 'a', productId: 'tea', sortOrder: 0);
      expect(firestore.writes, ['users/a', 'users/a/favorite_products/tea']);
      await expectLater(
        () => profiles.getOrCreateProfile(uid: 'b'),
        throwsStateError,
      );
      await expectLater(
        () => favorites.remove(uid: 'b', productId: 'tea'),
        throwsStateError,
      );
      expect(firestore.reads, ['users/a', 'users/a/favorite_products/tea']);
    },
  );
}

Future<Object?> _outcome(Future<Object?> future) async {
  try {
    return await future;
  } catch (error) {
    return error;
  }
}

typedef _Json = Map<String, dynamic>;

class _Firestore extends Fake implements FirebaseFirestore {
  final reads = <String>[];
  final writes = <String>[];
  final readStarted = Completer<void>();
  final retryReady = Completer<void>();
  Completer<void>? readBarrier;
  Completer<void>? retryBarrier;
  var exists = false;

  Future<void> read(String path) async {
    reads.add(path);
    if (!readStarted.isCompleted) readStarted.complete();
    await readBarrier?.future;
  }

  @override
  CollectionReference<_Json> collection(String path) => _Collection(this, path);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final first = await handler(_Transaction(this));
    if (retryBarrier == null) return first;
    retryReady.complete();
    await retryBarrier!.future;
    return handler(_Transaction(this));
  }
}

// Controlled SDK doubles pause precisely at the app's await boundary.
// ignore: subtype_of_sealed_class
class _Collection extends Fake implements CollectionReference<_Json> {
  _Collection(this.store, this.path);
  final _Firestore store;
  @override
  final String path;
  @override
  DocumentReference<_Json> doc([String? id]) => _Document(store, '$path/$id');
  @override
  Query<_Json> orderBy(Object field, {bool descending = false}) => this;
  @override
  Future<QuerySnapshot<_Json>> get([GetOptions? options]) async {
    await store.read(path);
    return _QueryResult();
  }
}

// ignore: subtype_of_sealed_class
class _Document extends Fake implements DocumentReference<_Json> {
  _Document(this.store, this.path);
  final _Firestore store;
  @override
  final String path;
  @override
  CollectionReference<_Json> collection(String name) =>
      _Collection(store, '$path/$name');
  @override
  Future<void> delete() async {
    store.writes.add(path);
  }

  @override
  Future<DocumentSnapshot<_Json>> get([GetOptions? options]) async {
    await store.read(path);
    return _Snapshot(store.exists);
  }
}

class _Transaction extends Fake implements Transaction {
  _Transaction(this.store);
  final _Firestore store;
  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) async {
    await store.read(ref.path);
    return _Snapshot<T>(store.exists);
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    store.writes.add(ref.path);
    return this;
  }
}

// ignore: subtype_of_sealed_class
class _Snapshot<T extends Object?> extends Fake implements DocumentSnapshot<T> {
  _Snapshot(this.exists);
  @override
  final bool exists;
  @override
  T? data() => null;
}

class _QueryResult extends Fake implements QuerySnapshot<_Json> {
  @override
  List<QueryDocumentSnapshot<_Json>> get docs => [];
}
