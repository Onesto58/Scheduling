import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/bobina.dart';
import '../services/bobine_service.dart';

final bobineServiceProvider = Provider((ref) => BobineFirestoreService());

final bobineStreamProvider = StreamProvider<List<Bobina>>((ref) {
  ref.keepAlive();
  final service = ref.watch(bobineServiceProvider);
  return service.getBobine();
});
