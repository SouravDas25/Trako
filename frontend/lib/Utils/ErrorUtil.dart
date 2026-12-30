import 'package:dio/dio.dart';
import 'package:tracko/Utils/AppLog.dart';

class ErrorUtil {
  static const String _unknown = 'Something went wrong. Please try again.';

  /// What to tell the user about [error], without technical details.
  static String message(Object error) {
    AppLog.d('[ErrorUtil] $error');
    if (error is DioException) return _requestMessage(error);
    if (error is! Exception) return _unknown;
    final text = error.toString();
    const prefix = 'Exception: ';
    // The app's own exceptions carry a text that is written for the user.
    if (text.startsWith(prefix)) return text.substring(prefix.length);
    return text.contains('Exception') ? _unknown : text;
  }

  static String _requestMessage(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'The server took too long to answer. Please try again.';
      case DioExceptionType.connectionError:
        return 'Could not reach the server. Please check your connection.';
      default:
        break;
    }
    final status = error.response?.statusCode;
    if (status == 401 || status == 403) {
      return 'This does not exist any more, or you do not have access to it.';
    }
    if (status == 404) return 'This item no longer exists.';
    final data = error.response?.data;
    if ((status == 400 || status == 409) && data is Map) {
      final message = data['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    return _unknown;
  }
}
