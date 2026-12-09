import 'package:flutter_riverpod/flutter_riverpod.dart';

final syncClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
