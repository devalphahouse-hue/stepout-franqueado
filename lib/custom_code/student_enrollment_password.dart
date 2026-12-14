import 'dart:math';

/// Bootstrap credential used only to create a new student account.
/// Never display, persist or log it. Paid onboarding issues the actual access.
String createStudentEnrollmentPassword() {
  final random = Random.secure();
  const alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  return 'So!9${List.generate(32, (_) => alphabet[random.nextInt(alphabet.length)]).join()}';
}
