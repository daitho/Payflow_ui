import '../../../payments/domain/payin_preferences_repository.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/service/session_service.dart';
import '../../domain/model/profile_model.dart';

class ProfileViewModel extends ChangeNotifier {
  final SessionService _sessionService;

  ProfileViewModel({required SessionService sessionService, this.payinRepository})
    : _sessionService = sessionService {
    _sessionService.addListener(_onSessionChanged);
    refreshPayin();
  }

  final PayinPreferencesRepository? payinRepository;
  bool cardAvailable = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void> refreshPayin() async {
    final generation = ++_generation;
    if (payinRepository == null) return;
    bool available = false;
    try {
      if (_sessionService.currentUser != null) {
        available = (await payinRepository!.read()).cardAvailable;
      }
    } catch (_) {
      // Fail closed on unavailable capabilities.
    }
    if (!_disposed && generation == _generation) {
      cardAvailable = available;
      notifyListeners();
    }
  }

  // =========================================================
  // PROFILE
  // =========================================================
  ProfileModel? get profile {
    final user = _sessionService.currentUser;
    if (user == null) {
      return null;
    }

    return ProfileModel(
      publicId: user.publicId,
      firstName: user.firstName ?? '',
      lastName: user.lastName,
      email: user.email,
      phone: user.phoneE164,
      role: user.role,
      status: user.status,
      verified: user.verified,
    );
  }

  // =========================================================
  // SESSION CHANGED
  // =========================================================
  void _onSessionChanged() {
    cardAvailable = false;
    refreshPayin();
    notifyListeners();
  }

  // =========================================================
  // DISPOSE
  // =========================================================
  @override
  void dispose() {
    _disposed = true;
    _sessionService.removeListener(_onSessionChanged);
    super.dispose();
  }
}
