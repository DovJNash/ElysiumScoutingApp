import 'auth_service.dart';

/// Whether the signed-in account is an FTC one.
bool get isFtcAccount => AuthService.instance.currentUser?.isFtc ?? false;

/// The server function of the signed-in account's program (V3): FTC teams
/// have tables of their own, and a function `ftc_x` for every FRC `x`.
String teamFunction(String name) => isFtcAccount ? 'ftc_$name' : name;
