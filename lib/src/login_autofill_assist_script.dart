import 'generated/login_autofill_assist.g.dart';
import 'generated/login_autofill_assist_teardown.g.dart';

class LoginAutofillAssistScript {
  const LoginAutofillAssistScript._();

  static const channelName = 'MoreBetterGakujoLoginAutofill';

  static String buildTeardown() {
    return gakujoLoginAutofillAssistTeardownJs;
  }

  static String build({
    GakujoLoginAutofillCredentials? credentials,
    bool debugLogging = false,
  }) {
    return gakujoLoginAutofillAssistJs({
      'debugLogging': debugLogging,
      'savedUsername': credentials?.loginId,
      'savedPassword': credentials?.password,
      'savedCredentialRevision': credentials == null
          ? null
          : credentials.revision ?? 'legacy-credentials',
      'logChannelName': channelName,
    });
  }
}

class GakujoLoginAutofillCredentials {
  const GakujoLoginAutofillCredentials({
    required this.loginId,
    required this.password,
    this.revision,
  });

  final String loginId;
  final String password;
  final String? revision;
}
