part of 'gakujo_connector.dart';

const _connectionsPath = '/share/connections';
const _connectionsLimit = 1024 * 1024;
const _connectionsError = ConnectorException('接続先を確認できませんでした。時間をおいて再試行してください。');
const _inviteRequired = 'invite_required';
const _suspended = 'このサーバーでの利用が停止されています。管理者に確認してください。';

Map<String, dynamic>? _jsonObject(StarSyncHttpResponse response) {
  try {
    final value = jsonDecode(utf8.decode(response.bytes));
    if (value is Map<String, dynamic>) return value;
  } on FormatException {
    // Never forward response text to the user or a log.
  }
  return null;
}

String _bytes(int n) {
  if (n < 1024) return '$n バイト';
  const mib = 1024 * 1024;
  return n < mib
      ? '${(n / 1024).toStringAsFixed(1)} KiB（$n バイト）'
      : '${(n / mib).toStringAsFixed(1)} MiB（$n バイト）';
}

void _checkPolicyResponse(StarSyncHttpResponse response) {
  final status = response.statusCode;
  if (status != 403 && status != 409 && status != 507) return;
  final data = _jsonObject(response);
  switch ((status, data?['error'])) {
    case (403, _inviteRequired):
      throw const ConnectorException(
        'このサーバーには招待が必要です。「招待コードを使う」から端末を登録してください。',
      );
    case (403, 'suspended'):
      throw const ConnectorException(_suspended);
    case (409, 'personal_limit'):
      throw const ConnectorException(
        '個人用サーバーの登録上限に達しています。登録済みの端末または別のサーバーを使ってください。',
      );
    case (507, 'quota'):
      if (data
          case {
            'usedBytes': final int used,
            'quotaBytes': final int quota,
            'requiredBytes': final int required,
          }
          when used >= 0 && quota >= 0 && required >= 0) {
        throw ConnectorException(
          '保存容量が不足しています。共有内容を減らすか、サーバーの管理者に相談してください。'
          '\n使用中　${_bytes(used)}\n上限　${_bytes(quota)}\n更新後の合計　${_bytes(required)}'
          '${required > quota ? '\n超過分　${_bytes(required - quota)}' : ''}',
        );
      }
  }
}

class ConnectorConnections {
  const ConnectorConnections._(this.items, this.usedBytes, this.quotaBytes);

  final List<ConnectorConnection> items;
  final int usedBytes;
  final int? quotaBytes;

  ConnectorConnections _forRecord(String record) => ConnectorConnections._(
    List.unmodifiable(items.map((item) => item._forRecord(record))),
    usedBytes,
    quotaBytes,
  );

  String get usage =>
      '使用中　${_bytes(usedBytes)}\n上限　${quotaBytes == null ? '設定なし' : _bytes(quotaBytes!)}';

  static ConnectorConnections _parse(
    StarSyncHttpResponse response,
    String record,
    String key,
  ) {
    if (response.statusCode != 200 ||
        response.bytes.length > _connectionsLimit) {
      throw _connectionsError;
    }
    if (_jsonObject(response)
        case {
          'connections': final List rows,
          'usedBytes': final int used,
          'quotaBytes': final int? quota,
        }
        when used >= 0 && (quota == null || quota >= 0)) {
      final items = <ConnectorConnection>[];
      final ids = <String>{};
      for (final row in rows) {
        if (row
            case {
              'id': final String id,
              'type': final String type,
              'name': final String name,
              'host': final String host,
              'createdAt': final int? created,
            }
            when _idPattern.hasMatch(id) &&
                ids.add(id) &&
                (type == 'oauth' || type == 'token') &&
                (created == null ||
                    (created >= 0 && created <= 253402300799))) {
          items.add(
            ConnectorConnection._(
              record,
              id,
              type,
              _label(name, key),
              _label(host, key),
              created == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(
                      created * 1000,
                      isUtc: true,
                    ),
            ),
          );
        } else {
          // A partial list must not be mistaken for the complete set of grants.
          throw _connectionsError;
        }
      }
      return ConnectorConnections._(List.unmodifiable(items), used, quota);
    }
    throw _connectionsError;
  }

  static final _idPattern = RegExp(r'^[a-f0-9]{64}$');
  static final _hidden = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  );
  static final _codes = RegExp(r'(?:mbg_)?[0-9a-f]{20,}');

  static String _label(String text, String key) => text
      .replaceAll(key, '…')
      .replaceAll(_codes, '…')
      .replaceAll(_hidden, ' ')
      .trim();
}

/// Only a validated row, bound to this account and key, can be revoked.
class ConnectorConnection {
  const ConnectorConnection._(
    this._record,
    this._id,
    this.type,
    this.name,
    this.host,
    this.createdAt,
  );

  final String _record;
  final String _id;
  final String type;
  final String name;
  final String host;
  final DateTime? createdAt;

  ConnectorConnection _forRecord(String record) =>
      ConnectorConnection._(record, _id, type, name, host, createdAt);

  String get createdLabel {
    final time = createdAt;
    if (time == null) return '不明';
    final date = japanWallClock(time).toIso8601String().substring(0, 16);
    return '${date.replaceFirst('T', ' ')} JST';
  }
}
