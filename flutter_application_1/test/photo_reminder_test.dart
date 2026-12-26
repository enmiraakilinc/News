import 'package:flutter_application_1/features/chat/heart_button.dart';
import 'package:flutter_application_1/features/media/photo_reminder.dart';
import 'package:flutter_application_1/features/study/course_expiry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final planned = <int, DateTime>{};
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    planned.clear();
    CourseExpiry.schedule = (id, at) async => planned[id] = at;
    CourseExpiry.unschedule = (id) async => planned.remove(id);
  });

  test('yalnızca seçilen fotoğraf 1 gün önceye kurulur ve kaldırılır', () async {
    final expires = DateTime.now().add(const Duration(days: 2));
    await PhotoReminder.sync({'a': expires});
    expect(planned, isEmpty);
    expect(await PhotoReminder.add('a', 'chat/x', expires), isTrue);
    expect(planned.values.single, expires.subtract(const Duration(days: 1)));
    await PhotoReminder.remove('a');
    expect(planned, isEmpty);
    expect(await PhotoReminder.isSet('a'), isFalse);
  });

  test('1 günden az kalmışsa kurulmaz, süre uzayınca tarih taşınır', () async {
    final soon = DateTime.now().add(const Duration(hours: 3));
    expect(await PhotoReminder.add('a', 'chat/x', soon), isFalse);
    final expires = DateTime.now().add(const Duration(days: 2));
    await PhotoReminder.add('a', 'chat/x', expires);
    final later = expires.add(const Duration(days: 5));
    await PhotoReminder.sync({'a': later});
    expect(planned.values.single, later.subtract(const Duration(days: 1)));
  });

  test('kalp rengi seçilmemişse veya tanınmıyorsa kırmızıdır', () async {
    expect(await heartColor('chat/x'), 'red');
    SharedPreferences.setMockInitialValues({
      'heart_color_null_chat/x': 'black',
      'heart_color_null_chat/y': 'pembe',
    });
    expect(await heartColor('chat/x'), 'black');
    expect(await heartColor('chat/y'), 'red');
  });
}
