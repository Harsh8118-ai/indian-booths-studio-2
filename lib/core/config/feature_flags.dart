/// Compile-time and V1 architectural feature gates.
///
/// Generative AI and unverified hardware integrations remain disabled in V1
/// per product scope rules.
abstract final class FeatureFlags {
  static const bool aiPhotoBoothEnabled = false;
  static const bool dslrDirectUsbEnabled = false;
  static const bool cloudSyncEnabled = false;
  static const bool externalDisplayEnabled = false;
}
