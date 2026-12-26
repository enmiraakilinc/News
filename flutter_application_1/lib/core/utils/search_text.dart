import 'package:flutter/material.dart';

/// Altındaki mesaj metinlerinde aranan kelimeyi vurgulatır.
class SearchHighlight extends InheritedWidget {
  /// [searchText] ile sadeleştirilmiş sorgu.
  final String query;
  const SearchHighlight({
    super.key,
    required this.query,
    required super.child,
  });

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SearchHighlight>()?.query ?? '';

  @override
  bool updateShouldNotify(SearchHighlight old) => query != old.query;
}

/// Sadeleştirilmiş eşleşmelerin özgün metindeki (başlangıç, bitiş) aralıkları.
List<(int, int)> searchRanges(String text, String query) {
  if (query.isEmpty) return const [];
  final plain = StringBuffer();
  final origin = <int>[];
  for (var i = 0; i < text.length; i++) {
    final unit = searchText(text[i]);
    // Ayrık yazılmış İ'nin noktası atlanır.
    if (unit == '\u0307') continue;
    for (var j = 0; j < unit.length; j++) {
      origin.add(i);
    }
    plain.write(unit);
  }
  final haystack = plain.toString();
  final ranges = <(int, int)>[];
  var at = haystack.indexOf(query);
  while (at >= 0) {
    ranges.add((origin[at], origin[at + query.length - 1] + 1));
    at = haystack.indexOf(query, at + query.length);
  }
  return ranges;
}

/// Üstteki [SearchHighlight] sorgusu vurgulanmış [Text].
class HighlightedText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const HighlightedText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final ranges = searchRanges(text, SearchHighlight.of(context));
    if (ranges.isEmpty) return Text(text, style: style);
    const mark = TextStyle(
      backgroundColor: Color(0xffffe066),
      color: Colors.black,
    );
    var offset = 0;
    final spans = <TextSpan>[];
    for (final (start, end) in ranges) {
      spans
        ..add(TextSpan(text: text.substring(offset, start)))
        ..add(TextSpan(text: text.substring(start, end), style: mark));
      offset = end;
    }
    spans.add(TextSpan(text: text.substring(offset)));
    return Text.rich(TextSpan(children: spans), style: style);
  }
}

String searchText(String value) {
  var result = value.toLowerCase().replaceAll('i\u0307', 'i');
  const letters = {
    'ı': 'i',
    'İ': 'i',
    'ş': 's',
    'ğ': 'g',
    'ü': 'u',
    'ö': 'o',
    'ç': 'c',
  };
  for (final entry in letters.entries) {
    result = result.replaceAll(entry.key, entry.value);
  }
  return result;
}
