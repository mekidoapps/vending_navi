abstract interface class AccountDeletionDataSource {
  Future<Map<String, Object?>> deleteAccount({required String expectedUid});
}
