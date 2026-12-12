import 'package:flutter/foundation.dart';

import '../models/user_model.dart';
import 'auth_service.dart';

/// Which look the app has (V2.0): FTC (Elysium × BTJ) for an FTC account,
/// and while someone creates an FTC account; otherwise FRC (Elysium blue).
class ProgramTheme extends ChangeNotifier {
  ProgramTheme._();
  static final instance = ProgramTheme._();

  String _signUp = Program.frc;

  /// The program picked on the sign-up screen (before there is an account).
  set signUpProgram(String program) {
    final value = Program.normalize(program);
    if (value == _signUp) return;
    _signUp = value;
    notifyListeners();
  }

  bool get isFtc {
    final user = AuthService.instance.currentUser;
    return user != null ? user.isFtc : _signUp == Program.ftc;
  }
}
