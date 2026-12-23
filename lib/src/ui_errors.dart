import '../l10n/strings.dart';
import 'api.dart';

extension LocalizedApiFailure on ApiFailure {
  String message(AppLocalizations strings) => switch (code) {
    'enter_admin_password' => strings.enterAdminPassword,
    'enter_room_name' => strings.enterRoomName,
    'enter_room_password' => strings.enterRoomPassword,
    'enter_username' => strings.enterUsername,
    'create_room_validation' => strings.createRoomValidation,
    'invalid_server_address' => strings.serverAddressInvalid,
    'message_length_limit' => strings.messageLengthLimit,
    'wrong_room_password' => strings.wrongRoomPassword,
    'wrong_admin_password' => strings.wrongAdminPassword,
    'invalid_room_password' => strings.invalidRoomPassword,
    'invalid_room_name' => strings.invalidRoomName,
    'room_name_taken' => strings.roomNameTaken,
    'room_key_unavailable' => strings.roomKeyUnavailable,
    'invalid_nickname' => strings.invalidUsername,
    'nickname_taken' => strings.usernameTaken,
    'room_closed' => strings.roomClosed,
    'room_deleted' || 'room_not_found' => strings.roomNotFound,
    'rate_limited' => strings.rateLimited,
    'server_not_configured' => strings.serverNotConfigured,
    'session_expired' => strings.sessionExpired,
    'access_expired' => strings.accessExpired,
    'socket_replaced' => strings.socketReplaced,
    'message_too_long' => strings.messageTooLong,
    'network' => strings.networkError,
    _ => strings.unexpectedError,
  };
}
