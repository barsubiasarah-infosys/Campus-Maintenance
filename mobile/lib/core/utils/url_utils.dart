/// Ensures an API base [Uri] ends with a trailing `/` so relative endpoint
/// paths (such as `'auth/login/'` or `'requests/'`) resolve beneath the base
/// path rather than replacing or concatenating onto its final segment.
Uri ensureTrailingSlashUri(Uri baseUri) {
  final path = baseUri.path;
  if (path.endsWith('/')) {
    return baseUri;
  }
  return baseUri.replace(path: '$path/');
}

/// Returns the effective TCP port for HTTP(S) origin comparisons.
int effectiveHttpPort(Uri uri) {
  if (uri.hasPort) return uri.port;
  switch (uri.scheme.toLowerCase()) {
    case 'https':
      return 443;
    case 'http':
      return 80;
    default:
      return -1;
  }
}

/// Returns `true` when [a] and [b] share the exact same HTTP(S) scheme,
/// case-insensitive host, and effective port, with no embedded userinfo.
bool isSameHttpOrigin(Uri a, Uri b) {
  if (!a.hasScheme || !b.hasScheme) return false;
  if (a.host.isEmpty || b.host.isEmpty) return false;
  if (a.userInfo.isNotEmpty || b.userInfo.isNotEmpty) return false;

  final schemeA = a.scheme.toLowerCase();
  final schemeB = b.scheme.toLowerCase();
  if ((schemeA != 'http' && schemeA != 'https') || schemeA != schemeB) {
    return false;
  }

  if (a.host.toLowerCase() != b.host.toLowerCase()) {
    return false;
  }

  return effectiveHttpPort(a) == effectiveHttpPort(b);
}

/// Validates a pagination URL (typically DRF's absolute `next` or `previous`
/// link) against [configuredBaseUri].
///
/// Returns the validated absolute [Uri] preserving query parameters when the
/// URL uses `http`/`https`, matches [configuredBaseUri]'s exact origin, stays
/// within [configuredBaseUri]'s base path, and contains no userinfo, fragments,
/// or `..` path traversal segments. Returns `null` if rejected.
Uri? tryValidatePaginationUri(String rawUrl, {required Uri configuredBaseUri}) {
  final normalizedBase = ensureTrailingSlashUri(configuredBaseUri);
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty || trimmed.startsWith('//')) {
    return null;
  }
  if (trimmed.contains(RegExp(r'\s'))) {
    return null;
  }

  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return null;
  if (parsed.userInfo.isNotEmpty || parsed.hasFragment) {
    return null;
  }
  if (parsed.pathSegments.contains('..') || parsed.pathSegments.contains('.')) {
    return null;
  }

  final Uri candidate;
  if (parsed.hasScheme || parsed.hasAuthority) {
    if (!isSameHttpOrigin(normalizedBase, parsed)) {
      return null;
    }
    candidate = parsed;
  } else {
    candidate = normalizedBase.resolveUri(parsed);
    if (!isSameHttpOrigin(normalizedBase, candidate)) {
      return null;
    }
  }

  final basePathPrefix = normalizedBase.path; // Always ends with '/'
  final candidatePath = candidate.path;
  final baseWithoutTrailing = basePathPrefix.length > 1
      ? basePathPrefix.substring(0, basePathPrefix.length - 1)
      : basePathPrefix;

  final withinApiPath =
      candidatePath.startsWith(basePathPrefix) ||
      candidatePath == baseWithoutTrailing;
  if (!withinApiPath) {
    return null;
  }

  return candidate;
}
