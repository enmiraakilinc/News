// Sunucu (Oracle / neural-api) adresi ve veri kaynağı seçimi tek yerde durur.

/// Tek doğru kaynak Oracle'dır. Derlemede ayar verilmese bile birincil mod
/// açıktır; Firebase'e yalnızca `--dart-define=NEURAL_POSTGRES_PRIMARY=false`
/// ile bilerek dönülür. Böylece hiçbir derleme sessizce eski Firebase
/// kayıtlarına bağlanmaz.
const bool kNeuralPostgresPrimary = bool.fromEnvironment(
  'NEURAL_POSTGRES_PRIMARY',
  defaultValue: true,
);

bool? _primaryForTesting;

/// Çalışma anındaki kaynak seçimi. Uygulamada her zaman [kNeuralPostgresPrimary];
/// yalnızca testler eski yerel modu sınamak için değiştirebilir.
bool get neuralPostgresPrimary => _primaryForTesting ?? kNeuralPostgresPrimary;

// ignore: avoid_setters_without_getters
set neuralPostgresPrimaryForTesting(bool? value) => _primaryForTesting = value;

/// Derlemede `NEURAL_PUBLIC_URL` verilmezse kullanılan canlı sunucu adresi.
const String kNeuralDefaultPublicUrl = 'https://neural-api-8gpb.onrender.com';

const String kNeuralPublicUrlRaw = String.fromEnvironment(
  'NEURAL_PUBLIC_URL',
  defaultValue: kNeuralDefaultPublicUrl,
);

/// Derlemede verilen (ya da varsayılan) genel sunucu adresini okur.
String? neuralPublicUrl() {
  final uri = Uri.tryParse(kNeuralPublicUrlRaw);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return uri.origin;
}
