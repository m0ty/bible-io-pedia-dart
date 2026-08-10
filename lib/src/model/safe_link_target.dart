import 'entry_uri.dart';

/// Why a Markdown link destination was rejected by the shared safety policy.
enum SafeLinkRejection {
  empty,
  surroundingWhitespace,
  controlOrWhitespace,
  malformedUri,
  invalidEntryUri,
  insecureHttp,
  unsupportedScheme,
  missingHost,
  credentialsNotAllowed,
}

/// A link destination that is safe for a Bible Pedia consumer to act on.
///
/// The package deliberately recognizes only canonical `entry://` links and
/// credential-free HTTPS links. Platform consumers still decide *how* to
/// navigate or launch a safe target.
sealed class SafeLinkTarget {
  const SafeLinkTarget();

  /// Classifies [destination] using the package-wide navigation policy.
  static SafeLinkTargetResult classify(String destination) {
    if (destination.isEmpty) {
      return const SafeLinkTargetResult.rejected(SafeLinkRejection.empty);
    }
    if (destination != destination.trim()) {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.surroundingWhitespace,
      );
    }
    if (_rawWhitespaceOrControl.hasMatch(destination)) {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.controlOrWhitespace,
      );
    }

    if (destination.toLowerCase().startsWith('entry:')) {
      final entryUri = PediaEntryUri.tryParse(destination);
      return entryUri == null
          ? const SafeLinkTargetResult.rejected(
              SafeLinkRejection.invalidEntryUri,
            )
          : SafeLinkTargetResult.safe(SafeEntryLinkTarget(entryUri));
    }

    final uri = Uri.tryParse(destination);
    if (uri == null) {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.malformedUri,
      );
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http') {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.insecureHttp,
      );
    }
    if (scheme != 'https') {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.unsupportedScheme,
      );
    }
    if (!uri.hasAuthority || uri.host.isEmpty) {
      return const SafeLinkTargetResult.rejected(SafeLinkRejection.missingHost);
    }
    if (uri.userInfo.isNotEmpty) {
      return const SafeLinkTargetResult.rejected(
        SafeLinkRejection.credentialsNotAllowed,
      );
    }
    return SafeLinkTargetResult.safe(SafeHttpsLinkTarget(uri));
  }
}

/// A canonical in-dataset deep link.
final class SafeEntryLinkTarget extends SafeLinkTarget {
  const SafeEntryLinkTarget(this.entryUri);

  final PediaEntryUri entryUri;
}

/// A credential-free HTTPS destination suitable for an external launcher.
final class SafeHttpsLinkTarget extends SafeLinkTarget {
  const SafeHttpsLinkTarget(this.uri);

  final Uri uri;
}

/// The typed result of applying the shared safe-link policy.
final class SafeLinkTargetResult {
  const SafeLinkTargetResult.safe(SafeLinkTarget this.target)
    : rejection = null;

  const SafeLinkTargetResult.rejected(SafeLinkRejection this.rejection)
    : target = null;

  final SafeLinkTarget? target;
  final SafeLinkRejection? rejection;

  bool get isSafe => target != null;
}

final RegExp _rawWhitespaceOrControl = RegExp(r'[\x00-\x20\x7f]');
