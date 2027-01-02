part of 'gakujo_connector.dart';

class ConnectorGoogleRequired extends ConnectorException {
  const ConnectorGoogleRequired() : super('この共有先では Google ログインが必要です。');
}

/// Browser and device receive different one-use values. Neither the URL nor
/// the pending email is saved in the share record.
class ConnectorGoogleLogin {
  ConnectorGoogleLogin._(
    this.url,
    this.label,
    this.comparison,
    this._record,
    this._attempt,
  );

  final Uri url;
  final String label;
  final String comparison;
  final String _record;
  final String _attempt;
  final _age = Stopwatch()..start();
  bool _verified = false;
  bool get expired => _age.elapsed >= const Duration(minutes: 10);
}

const _googlePath = '/share/google';
const _googleError = ConnectorException(
  'Google 連携を確認できませんでした。共有先を確認して、もう一度お試しください。',
);
const _googleExpired = ConnectorException(
  'ログインの有効期限が切れたか、取り消されました。もう一度ログインしてください。',
);
final _googleToken = RegExp(r'^[A-Za-z0-9_-]{43}$');
final _googleLabel = RegExp(r'^端末 [A-F0-9]{8}$');

extension ConnectorGoogleAccess on GakujoConnector {
  String? get googleLabel => _entry?['googleLabel'] as String?;
  bool get needsGoogle =>
      _entry?['googleRequired'] == true && googleLabel == null;

  Map<String, Object> get _googleFields => {
    'googleLabel': ?googleLabel,
    if (needsGoogle) 'googleRequired': true,
  };

  Future<void> _requireGoogle(Uri destination, String key) async {
    await _replace(
      {
        ...?_entry,
        'origin': destination.origin,
        'key': key,
        if (_entry == null) ...{
          'noShare': true,
          'registration': _Registration.none.name,
        },
        'googleRequired': true,
      }..remove('googleLabel'),
      session: _session,
    );
    throw const ConnectorGoogleRequired();
  }

  // Probe before sending any part of the snapshot. Only an older server (404)
  // or an explicit negative response allows the original pairing flow.
  Future<String?> _googleForUpload(Uri destination, String key) async {
    final record = _recordId;
    await _matchingRecords();
    _checkRecord(record);
    final response = await _request(
      'GET',
      destination.resolve(_googlePath),
      key,
      const [],
      () => _checkRecord(record),
    );
    _checkRecord(record);
    await _matchingRecords();
    GakujoConnector._checkCapacity(response.statusCode);
    final data = _jsonObject(response);
    if (response.statusCode == 404 ||
        (response.statusCode == 200 &&
            data?['required'] == false &&
            data?['linked'] == false)) {
      if (googleLabel != null || needsGoogle) throw _googleError;
      return null;
    }
    if (response.statusCode != 200 || data?['required'] != true) {
      throw _googleError;
    }
    if (data?['linked'] == false) await _requireGoogle(destination, key);
    if (data case {'linked': true, 'label': final String label}
        when _googleLabel.hasMatch(label)) {
      return label;
    }
    throw _googleError;
  }

  Future<ConnectorGoogleLogin> startGoogleLogin() {
    final record = _recordId;
    return _operations.run(() async {
      if (record == null || !needsGoogle) throw _googleError;
      final response = await _managementRequest(
        record,
        'POST',
        '$_googlePath/start',
      );
      GakujoConnector._checkCapacity(response.statusCode);
      if (response.statusCode != 200) throw _googleError;
      if (_jsonObject(response)
          case {
            'attempt': final String attempt,
            'ticket': final String ticket,
            'label': final String label,
            'comparison': final String comparison,
          }
          when _googleToken.hasMatch(attempt) &&
              _googleToken.hasMatch(ticket) &&
              _googleLabel.hasMatch(label) &&
              RegExp(r'^[0-9]{6}$').hasMatch(comparison)) {
        final url = origin!
            .resolve('/google/start')
            .replace(queryParameters: {'ticket': ticket});
        return ConnectorGoogleLogin._(url, label, comparison, record, attempt);
      }
      throw _googleError;
    });
  }

  Future<StarSyncHttpResponse> _googleAction(
    ConnectorGoogleLogin login,
    String action,
  ) async {
    if (login.expired && action != 'cancel') throw _googleExpired;
    final response = await _managementRequest(
      login._record,
      'POST',
      '$_googlePath/$action',
      body: utf8.encode(jsonEncode({'attempt': login._attempt})),
    );
    GakujoConnector._checkCapacity(response.statusCode);
    if (response.statusCode == 410) throw _googleExpired;
    return response;
  }

  Future<String?> checkGoogleLogin(ConnectorGoogleLogin login) =>
      _operations.run(() async {
        final response = await _googleAction(login, 'check');
        if (response.statusCode == 202) return null;
        final email = _jsonObject(response)?['email'];
        if (response.statusCode != 200 ||
            email is! String ||
            email.length > 254 ||
            !RegExp(r'^[^\s@<>]+@[^\s@<>]+$').hasMatch(email)) {
          throw _googleError;
        }
        login._verified = true;
        return email;
      });

  Future<void> confirmGoogleLogin(ConnectorGoogleLogin login) =>
      _operations.run(() async {
        if (!login._verified) throw _googleError;
        final response = await _googleAction(login, 'confirm');
        if (response.statusCode == 409) {
          throw const ConnectorException(
            '別の Google アカウントに連携済みか、端末数が上限に達しています。',
          );
        }
        if (response.statusCode != 204) throw _googleError;
        await _replace(
          {..._entry!, 'googleLabel': login.label}..remove('googleRequired'),
          session: _session,
        );
      });

  Future<void> cancelGoogleLogin(ConnectorGoogleLogin login) =>
      _operations.run(() async {
        login._verified = false;
        if ((await _googleAction(login, 'cancel')).statusCode != 204) {
          throw _googleError;
        }
      });
}
