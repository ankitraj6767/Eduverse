/// Build-time environment override, not tenant-controlled configuration.
class ApiOrigin {
  const ApiOrigin._();

  static Uri parse(String input, {required bool allowDevelopmentHttp}) {
    final origin = Uri.tryParse(input);
    if (origin == null ||
        origin.host.isEmpty ||
        !origin.hasAuthority ||
        origin.userInfo.isNotEmpty ||
        (origin.path.isNotEmpty && origin.path != '/') ||
        origin.hasQuery ||
        origin.hasFragment) {
      throw const FormatException('Use an API origin without a path');
    }

    const loopbackHosts = {'localhost', '127.0.0.1', '::1', '10.0.2.2'};
    if (origin.scheme != 'https' &&
        !(allowDevelopmentHttp &&
            origin.scheme == 'http' &&
            loopbackHosts.contains(origin.host))) {
      throw const FormatException('The API origin must use HTTPS');
    }
    return origin.replace(path: '');
  }
}
