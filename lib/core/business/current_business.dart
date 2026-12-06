/// The dairy the signed-in user belongs to. Set at sign-in from
/// userBusinesses/{authUid}; every service reads it from here.
class CurrentBusiness {
  /// The original single dairy; used until a login says otherwise.
  static const String legacyId = 'demo_business_001';

  static String id = legacyId;
}
