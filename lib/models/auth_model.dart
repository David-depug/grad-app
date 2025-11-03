// lib/models/auth_model.dart
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:argon2/argon2.dart';
import '../services/email_service.dart' as mail;
import '../config.dart';

const String PASSWORD_PEPPER = 'D9f#7kLp2@wVx8qZrT1mY!uB4sE0jHcN';

class AuthModel extends ChangeNotifier {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  bool _isAuthenticated = false;
  String? _userEmail;
  String? _userName;
  Map<String, UserAccount> _userAccounts = {};
  Map<String, int> _failedAttempts = {};

  bool get isAuthenticated => _isAuthenticated;
  String? get userEmail => _userEmail;
  String? get userName => _userName;

  AuthModel() {
    _loadAuthState();
    _loadUserAccounts();
  }

  // 🔹 توليد Salt عشوائي
  String _generateSalt([int length = 16]) {
    final rand = Random.secure();
    final values = List<int>.generate(length, (i) => rand.nextInt(256));
    return base64Url.encode(values);
  }

  // 🔹 تشفير كلمة المرور باستخدام Argon2 + Pepper
  Future<String> _hashPassword(String password, String salt) async {
    final saltBytes = utf8.encode(salt);
    final params = Argon2Parameters(
      Argon2Parameters.ARGON2_id,
      saltBytes,
      version: Argon2Parameters.ARGON2_VERSION_13,
      iterations: 2,
      memoryPowerOf2: 16,
      lanes: 1,
    );
    final generator = Argon2BytesGenerator();
    generator.init(params);
    final passwordBytes = utf8.encode(password + PASSWORD_PEPPER);
    final result = Uint8List(32);
    generator.generateBytes(passwordBytes, result, 0, result.length);
    return base64Url.encode(result);
  }

  // 🔹 تحميل حالة المستخدم
  Future<void> _loadAuthState() async {
    _isAuthenticated = await _getBool('isAuthenticated') ?? false;
    _userEmail = await _storage.read(key: 'userEmail');
    _userName = await _storage.read(key: 'userName');
    notifyListeners();
  }

  // 🔹 تحميل المستخدمين المخزنين
  Future<void> _loadUserAccounts() async {
    final accountsJson = await _storage.read(key: 'userAccounts');
    if (accountsJson != null) {
      final Map<String, dynamic> accountsMap = json.decode(accountsJson);
      _userAccounts = accountsMap.map((key, value) =>
          MapEntry(key, UserAccount.fromJson(value)));
    }
  }

  // 🔹 حفظ الحالة
  Future<void> _saveAuthState() async {
    await _storage.write(key: 'isAuthenticated', value: _isAuthenticated.toString());
    if (_userEmail != null) await _storage.write(key: 'userEmail', value: _userEmail!);
    if (_userName != null) await _storage.write(key: 'userName', value: _userName!);
  }

  // 🔹 حفظ المستخدمين
  Future<void> _saveUserAccounts() async {
    final accountsMap = _userAccounts.map((key, value) => MapEntry(key, value.toJson()));
    await _storage.write(key: 'userAccounts', value: json.encode(accountsMap));
  }

  // 🔹 تقييم قوة كلمة المرور
  String evaluatePasswordStrength(String password) {
    int score = 0;
    if (password.length >= 8) score++;
    if (RegExp(r'[A-Z]').hasMatch(password)) score++;
    if (RegExp(r'[0-9]').hasMatch(password)) score++;
    if (RegExp(r'[!@#\$%^&*(),.?":{}|<>]').hasMatch(password)) score++;

    if (score <= 1) return "Weak";
    if (score == 2) return "Medium";
    return "Strong";
  }

  // 🔹 تسجيل مستخدم جديد
  Future<bool> signUp(String email, String password, String name) async {
    email = email.trim();
    password = password.trim();

    if (_userAccounts.containsKey(email)) return false;
    final salt = _generateSalt();
    final hashedPassword = await _hashPassword(password, salt);

    _userAccounts[email] = UserAccount(
      email: email,
      password: hashedPassword,
      salt: salt,
      name: name,
      activities: ['Signed up'],
      is2FAEnabled: true,
      isBiometricEnabled: false,
      lastLogin: null,
      lockUntil: null,
    );

    await _saveUserAccounts();
    _isAuthenticated = true;
    _userEmail = email;
    _userName = name;
    await _saveAuthState();
    notifyListeners();
    return true;
  }

  // 🔹 تسجيل الدخول
  Future<bool?> login(String email, String password) async {
    email = email.trim();
    password = password.trim();

    // 🔹 تحميل الحسابات إذا لم يتم تحميلها بعد
    if (_userAccounts.isEmpty) {
      await _loadUserAccounts();
    }

    if (!_userAccounts.containsKey(email)) return false;
    final account = _userAccounts[email]!;

    // تحقق من القفل
    if (account.lockUntil != null) {
      final lockDate = DateTime.tryParse(account.lockUntil!);
      if (lockDate != null && lockDate.isAfter(DateTime.now())) {
        final remaining = lockDate.difference(DateTime.now()).inMinutes;
        _addActivity(account, 'Account locked. Try again in $remaining min.');
        await _saveUserAccounts();
        return false;
      }
    }

    // 🔹 تحقق من الباسورد
    final hashedPassword = await _hashPassword(password, account.salt);
    if (hashedPassword != account.password) {
      _failedAttempts[email] = (_failedAttempts[email] ?? 0) + 1;
      _addActivity(account, 'Failed login #${_failedAttempts[email]}');
      if (_failedAttempts[email]! >= 5) {
        final until = DateTime.now().add(const Duration(minutes: 10));
        account.lockUntil = until.toIso8601String();
        _addActivity(account, 'Account locked until ${account.lockUntil}');
        await mail.EmailService.sendPasswordResetRequest(email);
      }
      await _saveUserAccounts();
      return false;
    }

    // تسجيل الدخول بنجاح
    _failedAttempts[email] = 0;
    account.lockUntil = null;
    account.lastLogin = DateTime.now().toIso8601String();
    _addActivity(account, 'Successful login');
    await _saveUserAccounts();

    if (account.is2FAEnabled) {
      final otp = _generateOtp();
      await _storage.write(key: 'otp_$email', value: otp);
      try {
        await mail.EmailService.sendOtp(email, otp);
        _addActivity(account, 'OTP sent for 2FA');
      } catch (e) {
        _addActivity(account, 'Failed to send OTP: $e');
      }
      return null;
    }

    _isAuthenticated = true;
    _userEmail = email;
    _userName = account.name;
    await _saveAuthState();
    notifyListeners();
    return true;
  }

  // 🔹 التحقق من OTP
  Future<bool> verifyOtp(String email, String otp) async {
    final storedOtp = await _storage.read(key: 'otp_$email');
    if (storedOtp == otp) {
      final account = _userAccounts[email]!;
      _isAuthenticated = true;
      _userEmail = email;
      _userName = account.name;
      await _saveAuthState();
      await _storage.delete(key: 'otp_$email');
      _addActivity(account, '2FA verified, login complete');
      notifyListeners();
      return true;
    } else {
      final account = _userAccounts[email]!;
      _addActivity(account, 'Invalid OTP attempt');
      return false;
    }
  }

  // 🔹 تسجيل الخروج
  Future<void> logout() async {
    _isAuthenticated = false;
    _userEmail = null;
    _userName = null;
    await _saveAuthState();
    notifyListeners();
  }

  // 🔹 تسجيل الأنشطة
  void _addActivity(UserAccount account, String msg) {
    account.activities.insert(0, '${DateTime.now().toIso8601String()} - $msg');
  }

  // 🔹 توليد OTP
  String _generateOtp([int length = 6]) {
    final rand = Random.secure();
    String s = '';
    for (var i = 0; i < length; i++) {
      s += rand.nextInt(10).toString();
    }
    return s;
  }

  Future<bool?> _getBool(String key) async {
    final value = await _storage.read(key: key);
    if (value == null) return null;
    return value.toLowerCase() == 'true';
  }

  // 🔹 تفعيل/تعطيل البصمة
  Future<void> toggleBiometric(String email, bool enabled) async {
    final account = _userAccounts[email];
    if (account == null) return;
    account.isBiometricEnabled = enabled;
    _addActivity(account, 'Biometric ${enabled ? 'enabled' : 'disabled'}');
    await _saveUserAccounts();
  }

  // 🔹 تفعيل/تعطيل 2FA
  Future<void> toggle2FA(String email, bool enabled) async {
    final account = _userAccounts[email];
    if (account == null) return;
    account.is2FAEnabled = enabled;
    _addActivity(account, '2FA ${enabled ? 'enabled' : 'disabled'}');
    await _saveUserAccounts();
  }

  // 🔹 طلب إعادة تعيين كلمة المرور
  Future<void> requestPasswordReset(String email) async {
    final account = _userAccounts[email];
    if (account == null) return;
    await mail.EmailService.sendPasswordResetRequest(email);
    _addActivity(account, 'Password reset requested');
    await _saveUserAccounts();
  }

  // 🔹 جلب بيانات المستخدم (للشاشة الأمنية)
  Future<Map<String, dynamic>?> getUserProfile(String email) async {
    if (!_userAccounts.containsKey(email)) return null;
    final user = _userAccounts[email]!;

    return {
      'email': user.email,
      'name': user.name,
      'lastLogin': user.lastLogin ?? 'Never',
      'is2FAEnabled': user.is2FAEnabled,
      'isBiometricEnabled': user.isBiometricEnabled,
      'activities': user.activities,
    };
  }
}

// 🔹 نموذج المستخدم
class UserAccount {
  final String email;
  final String password;
  final String salt;
  final String name;
  List<String> activities;
  bool is2FAEnabled;
  bool isBiometricEnabled;
  String? lastLogin;
  String? lockUntil;

  UserAccount({
    required this.email,
    required this.password,
    required this.salt,
    required this.name,
    required this.activities,
    required this.is2FAEnabled,
    required this.isBiometricEnabled,
    this.lastLogin,
    this.lockUntil,
  });

  Map<String, dynamic> toJson() => {
    'email': email,
    'password': password,
    'salt': salt,
    'name': name,
    'activities': activities,
    'is2FAEnabled': is2FAEnabled,
    'isBiometricEnabled': isBiometricEnabled,
    'lastLogin': lastLogin,
    'lockUntil': lockUntil,
  };

  factory UserAccount.fromJson(Map<String, dynamic> json) => UserAccount(
    email: json['email'],
    password: json['password'],
    salt: json['salt'],
    name: json['name'],
    activities: List<String>.from(json['activities'] ?? []),
    is2FAEnabled: json['is2FAEnabled'] ?? true,
    isBiometricEnabled: json['isBiometricEnabled'] ?? false,
    lastLogin: json['lastLogin'],
    lockUntil: json['lockUntil'],
  );
}
