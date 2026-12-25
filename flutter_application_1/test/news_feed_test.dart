import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/news/news_feed.dart';

void main() {
  test('feed keeps only complete, unique, https entries', () {
    const ok =
        '{"id":100,"category":"Uzay","title":"T","body":"B","date":"K",'
        '"url":"https://a.test","image":"https://a.test/1.jpg"}';
    expect(parseFeed('[$ok,$ok,{"id":101},5]').single.id, 100);
    expect(parseFeed('[${ok.replaceFirst('100', '3')}]'), isEmpty);
    expect(parseFeed('<html>'), isEmpty);
    expect(parseFeed('{}'), isEmpty);
  });
}
