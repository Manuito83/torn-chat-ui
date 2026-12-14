import 'dart:ui';

const mapLinkScheme = 'tornpda';
const mapLinkHost = 'map';
const _webHosts = {'tornpda.com', 'www.tornpda.com'};

final _codePattern = RegExp(r'^[A-Z]{3}$');

const _sceneRange = (min: -8000.0, max: 20000.0);
const _extentRange = (min: 20.0, max: 30000.0);

bool _isMapLink(Uri uri) {
  if (uri.scheme == mapLinkScheme) return uri.host == mapLinkHost;
  return uri.scheme == 'https' && _webHosts.contains(uri.host) && (uri.path == '/map' || uri.path == '/map/');
}

// Null for a bad link
({Rect camera, String? territory, Map<String, String> query})? readMapLinkPlace(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || !_isMapLink(uri)) return null;
  final Map<String, String> query;
  try {
    query = uri.queryParameters;
  } catch (_) {
    return null;
  }

  double? number(String key, ({double min, double max}) range) {
    final value = double.tryParse(query[key] ?? '');
    return value != null && value >= range.min && value <= range.max ? value : null;
  }

  final x = number('x', _sceneRange);
  final y = number('y', _sceneRange);
  final w = number('w', _extentRange);
  final h = number('h', _extentRange);
  if (x == null || y == null || w == null || h == null) return null;

  final territory = query['t'];
  return (
    camera: Rect.fromCenter(center: Offset(x, y), width: w, height: h),
    territory: territory != null && _codePattern.hasMatch(territory) ? territory : null,
    query: query,
  );
}
