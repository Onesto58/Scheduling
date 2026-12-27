import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/prodotto_beauty.dart';
import '../services/beauty_service.dart';

final beautyServiceProvider = Provider((ref) => BeautyFirestoreService());

final beautyProfiliStreamProvider = StreamProvider<List<ProfiloBeauty>>((ref) {
  ref.keepAlive();
  return ref.watch(beautyServiceProvider).getProfili();
});

final beautyProdottiStreamProvider = StreamProvider<List<ProdottoBeauty>>((
  ref,
) {
  ref.keepAlive();
  return ref.watch(beautyServiceProvider).getProdotti();
});
