// Sunucudaki yeni haberleri okur. Sunucu yoksa gomulu haberler gosterilir.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/data/neural_endpoint.dart';

/// id yorumlari haberle eslestirir; 100'den kucukler gomulu haberlerindir.
typedef FeedItem = ({
  int id,
  String category,
  String title,
  String body,
  String date,
  String url,
  String image,
});

/// Bozuk veya eksik kayitlar atlanir.
List<FeedItem> parseFeed(String raw) {
  final Object? data;
  try {
    data = jsonDecode(raw);
  } catch (_) {
    return [];
  }
  if (data is! List) return [];
  final seen = <int>{};
  return [
    for (final item in data)
      if (item case {
        'id': int id,
        'category': String category,
        'title': String title,
        'body': String body,
        'date': String date,
        'url': String url,
        'image': String image,
      } when id >= 100 && image.startsWith('https://') && seen.add(id))
        (
          id: id,
          category: category,
          title: title,
          body: body,
          date: date,
          url: url,
          image: image,
        ),
  ];
}

Future<List<FeedItem>> cachedFeed() async => parseFeed(
  (await SharedPreferences.getInstance()).getString('news_cache') ?? '[]',
);

/// Son basarili okumanin zamani; hic okunmadiysa null.
Future<DateTime?> cachedFeedTime() async {
  final value = (await SharedPreferences.getInstance()).getInt(
    'news_cache_time',
  );
  return value == null ? null : DateTime.fromMillisecondsSinceEpoch(value);
}

/// Ulasilamazsa null doner, eldeki liste korunur.
Future<List<FeedItem>?> fetchFeed() async {
  final base = neuralPublicUrl();
  if (base == null) return null;
  try {
    final response = await http
        .get(Uri.parse('$base/news'))
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final raw = utf8.decode(response.bodyBytes);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('news_cache', raw);
    await prefs.setInt(
      'news_cache_time',
      DateTime.now().millisecondsSinceEpoch,
    );
    return parseFeed(raw);
  } catch (_) {
    return null;
  }
}
