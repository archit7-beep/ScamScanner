import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'alert_service.dart';

final alertServiceProvider = Provider<AlertService>((ref) {
  return AlertService();
});
