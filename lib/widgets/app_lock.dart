// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/secure_storage.dart';
import 'package:fluffychat/widgets/lock_screen.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AppLockWidget extends StatefulWidget {
  const AppLockWidget({
    required this.child,
    required this.pincode,
    required this.useBiometrics,
    required this.isLoggedIn,
    this.storageUnavailable = false,
    super.key,
  });

  final bool isLoggedIn, useBiometrics;
  final bool storageUnavailable;
  final String? pincode;
  final Widget child;

  @override
  State<AppLockWidget> createState() => AppLock();
}

class AppLock extends State<AppLockWidget> with WidgetsBindingObserver {
  String? _pincode;
  bool _isLocked = false;
  bool _useBiometrics = false;
  bool _triedAutoBiometrics = false;
  bool _paused = false;
  bool _storageUnavailable = false;
  bool _retryingStorage = false;
  bool get isActive =>
      _pincode != null &&
      int.tryParse(_pincode!) != null &&
      _pincode!.length >= 4 &&
      !_paused;
  bool get useBiometrics => _useBiometrics;

  @override
  void initState() {
    _useBiometrics = widget.useBiometrics;
    _pincode = widget.pincode;
    _storageUnavailable = widget.storageUnavailable;
    _isLocked = isActive;
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_storageUnavailable) {
      WidgetsBinding.instance.addPostFrameCallback(_checkLoggedIn);
    }
    if (isActive && useBiometrics) unlockWithBiometrics();
  }

  Future<void> _checkLoggedIn(_) async {
    if (widget.isLoggedIn) return;

    await changePincode(null);
    setState(() {
      _isLocked = false;
    });
  }

  Future<void> _retryStorage() async {
    setState(() => _retryingStorage = true);
    try {
      final pin = await secureStorage.read(key: 'chat.fluffy.app_lock');
      final biometrics =
          await secureStorage.read(key: 'chat.fluffy.use_biometrics') == 'true';
      if (!mounted) return;
      setState(() {
        _pincode = pin;
        _useBiometrics = biometrics;
        _storageUnavailable = false;
        _isLocked = isActive;
      });
      if (!widget.isLoggedIn) {
        await _checkLoggedIn(null);
      } else if (isActive && useBiometrics) {
        await unlockWithBiometrics();
      }
    } catch (_) {
      // Keep the session behind this screen until the lock can be read.
    } finally {
      if (mounted) setState(() => _retryingStorage = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isActive && state == AppLifecycleState.hidden && !_isLocked) {
      showLockScreen();
    }
    if (_isLocked &&
        state == AppLifecycleState.resumed &&
        useBiometrics &&
        !_triedAutoBiometrics) {
      unlockWithBiometrics();
    }
  }

  bool get isLocked => _isLocked;

  Future<void> changeUseBiometrics(bool useBiometrics) async {
    await secureStorage.write(
      key: 'chat.fluffy.use_biometrics',
      value: useBiometrics.toString(),
    );
    _useBiometrics = useBiometrics;
    return;
  }

  Future<void> changePincode(String? pincode) async {
    await secureStorage.write(key: 'chat.fluffy.app_lock', value: pincode);
    _pincode = pincode;
    return;
  }

  Future<bool> unlockWithBiometrics() async {
    _triedAutoBiometrics = true;
    final localAuth = LocalAuthentication();
    final bool unlocked;
    try {
      unlocked = await localAuth.authenticate(
        localizedReason: 'Please authenticate to unlock the app.',
        persistAcrossBackgrounding: true,
        biometricOnly: true,
      );
    } on LocalAuthException {
      // E.g. biometric lockout. The user can still unlock with the PIN.
      return false;
    }
    if (unlocked) {
      setState(() {
        _isLocked = false;
        _triedAutoBiometrics = false;
      });
    }
    return unlocked;
  }

  bool unlock(String pincode) {
    final isCorrect = pincode == _pincode;
    if (isCorrect) {
      setState(() {
        _isLocked = false;
      });
    }
    return isCorrect;
  }

  void showLockScreen() => setState(() {
    _isLocked = true;
  });

  Future<T> pauseWhile<T>(Future<T> future) async {
    _paused = true;
    try {
      return await future;
    } finally {
      _paused = false;
    }
  }

  static AppLock of(BuildContext context) =>
      Provider.of<AppLock>(context, listen: false);

  @override
  Widget build(BuildContext context) => Provider<AppLock>(
    create: (_) => this,
    child: _storageUnavailable
        ? Scaffold(
            appBar: AppBar(title: Text(L10n.of(context).initAppError)),
            body: Center(
              child: FilledButton(
                onPressed: _retryingStorage ? null : _retryStorage,
                child: Text(L10n.of(context).tryAgain),
              ),
            ),
          )
        : Stack(
            fit: StackFit.expand,
            children: [widget.child, if (isLocked) const LockScreen()],
          ),
  );
}
