// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'dart:async';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_application_1/features/media/media_names_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/chat/chat_widgets.dart';
import 'package:flutter_application_1/core/utils/refresh_stream.dart';
import 'package:flutter_application_1/core/theme/chat_theme.dart';
import 'package:flutter_application_1/features/contacts/contacts_screen.dart';
import 'package:flutter_application_1/features/chat/chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'First entry shows conversations while profile and contact sync are still pending',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final profile = Completer<String?>();
      final contacts = Completer<void>();
      var listens = 0;
      final stream = StreamController<List<Conversation>>(
        onListen: () {
          listens++;
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ContactsScreen(
            profileLoader: () => profile.future,
            contactLoader: () => contacts.future,
            conversationsLoader: () => stream.stream,
          ),
        ),
      );
      stream.add([
        Conversation(
          id: 'test-chat',
          group: false,
          title: '',
          members: [],
          names: {'friend': 'Defne'},
        ),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('Defne'), findsOneWidget);
      expect(tester.takeException(), isNull);
      profile.complete('Ben');
      contacts.complete();
      await tester.pumpAndSettle();
      expect(find.text('Defne'), findsOneWidget);
      expect(listens, 1);
      // Finish the real badge's Firebase readiness timeout while still mounted.
      await tester.pump(const Duration(seconds: 24));
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(stream.close);
    },
  );
  testWidgets('Profile failure leaves conversations visible on first entry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final profile = Completer<String?>();
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          profileLoader: () => profile.future,
          contactLoader: () async {},
          conversationsLoader: () => Stream.value([
            Conversation(
              id: 'test-chat',
              group: true,
              title: 'Ders grubu',
              members: [],
              names: {},
            ),
          ]),
        ),
      ),
    );
    profile.completeError(TimeoutException('network'));
    await tester.pumpAndSettle();
    expect(find.text('Ders grubu'), findsOneWidget);
    expect(
      find.text('Profil bilgisi alınamadı; sohbetlerini yine de açabilirsin.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 24));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Plus menu opens upward and groups offer only direct contacts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Conversation chat(String id, bool group, Map<String, String> names) =>
        Conversation(
          id: id,
          group: group,
          title: group ? 'Ders grubu' : '',
          members: names.keys.toList(),
          names: names,
        );
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          profileLoader: () async => 'Ben',
          contactLoader: () async {},
          conversationsLoader: () => Stream.value([
            chat('a', false, {'u1': 'Defne'}),
            chat('b', false, {'u2': 'Ece'}),
            chat('g', true, {'u3': 'Yabancı'}),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('letters-divider')), findsOneWidget);
    expect(find.byTooltip('Grup kur'), findsNothing);
    final plus = find.byType(FloatingActionButton);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    for (final label in ['Kod üret', 'Kod gir', 'Grup kur']) {
      expect(
        tester.getBottomLeft(find.text(label)).dy,
        lessThanOrEqualTo(tester.getTopLeft(plus).dy),
      );
    }
    await tester.tap(find.text('Grup kur'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .map((tile) => (tile.title! as Text).data),
      ['Defne', 'Ece'],
    );
    await tester.pump(const Duration(seconds: 24));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Pinned chats move up; hidden chats need the secret code', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    Conversation chat(String id, String name) => Conversation(
      id: id,
      group: true,
      title: name,
      members: [],
      names: {},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsScreen(
          profileLoader: () async => 'Ben',
          contactLoader: () async {},
          conversationsLoader: () =>
              Stream.value([chat('a', 'Ada'), chat('b', 'Bora')]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double top(String text) => tester.getTopLeft(find.text(text)).dy;

    await tester.longPress(find.text('Bora'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sabitle'));
    await tester.pumpAndSettle();
    expect(top('Bora'), lessThan(top('Ada')));
    expect(top('Posni'), lessThan(top('Bora')));

    await tester.longPress(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gizle'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.enterText(find.byType(TextField).last, '2468');
      await tester.tap(find.text('Kaydet'));
      // _ask kapanis animasyonu icin 300 ms bekler.
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }
    expect(find.text('Ada'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('chat_hidden_ids_'), 'a');
    expect(prefs.getString('chat_hidden_code_'), startsWith('v1:'));
    expect(prefs.getString('chat_hidden_code_'), isNot(contains(':2468')));

    final search = find.byKey(const ValueKey('chat-search'));
    await tester.enterText(search, 'ada');
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsNothing);
    await tester.enterText(search, '2468');
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Bora'), findsNothing);
    await tester.longPress(find.text('Ada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gizlemeyi kaldır'));
    await tester.pumpAndSettle();
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 24));
    await tester.pumpWidget(const SizedBox());
  });
  for (final video in [false, true]) {
    testWidgets(
      'Multiple${video ? 'videos' : 'photos'} use one confirmation and cancellation sends nothing',
      (tester) async {
        var sent = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: ChatComposer(
                onSend: (_, _) async {
                  sent++;
                },
                pickGallery: (pickedVideo) async {
                  expect(pickedVideo, video);
                  return [
                    XFile.fromData(
                      Uint8List(10),
                      name: video ? 'one.mp4' : 'one.jpg',
                    ),
                    XFile.fromData(
                      Uint8List(10),
                      name: video ? 'two.mp4' : 'two.jpg',
                    ),
                  ];
                },
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Fotoğraf veya video'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(video ? 'Galeriden video seç' : 'Galeriden fotoğraf seç'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MediaNamesScreen), findsOneWidget);
        expect(find.byType(TextFormField), findsNWidgets(2));
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(sent, 0);
      },
    );
  }
  testWidgets(
    'Long press copies received message without other actions enabled',
    (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'];
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              mine: false,
              text: 'Ders notu\nİkinci satır',
              time: '12:00',
            ),
          ),
        ),
      );
      await tester.longPress(find.text('Ders notu\nİkinci satır'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kopyala'));
      await tester.pumpAndSettle();
      expect(copied, 'Ders notu\nİkinci satır');
    },
  );
  testWidgets('Only secret-word letters offer future delivery', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ChatComposer(onSend: (_, _) async {}),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Ekle'));
    await tester.pumpAndSettle();
    expect(find.text('Geleceğe gönder'), findsNothing);
    await tester.tapAt(const Offset(400, 10));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ChatComposer(
            coupleId: 'secret-word-pair',
            onSend: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Ekle'));
    await tester.pumpAndSettle();
    expect(find.text('Geleceğe gönder'), findsOneWidget);
  });
  testWidgets('Received messages offer delete-for-me', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            mine: false,
            text: 'Karşı tarafın mesajı',
            time: '12:00',
            onDelete: () {},
            onDeleteForMe: () {},
          ),
        ),
      ),
    );
    await tester.longPress(find.text('Karşı tarafın mesajı'));
    await tester.pumpAndSettle();
    expect(find.text('Kendimden sil'), findsOneWidget);
    expect(find.text('Herkesten sil'), findsNothing);
  });
  testWidgets('Message bubble keeps a stable dismiss key after rebuild', (
    tester,
  ) async {
    Widget bubble() => const MaterialApp(
      home: Scaffold(
        body: MessageBubble(
          mine: false,
          text: 'Kararlı mesaj',
          time: '12:00',
          starMessageId: 'message-id',
        ),
      ),
    );
    await tester.pumpWidget(bubble());
    final before = tester.widget<Dismissible>(find.byType(Dismissible)).key;
    await tester.pumpWidget(bubble());
    final after = tester.widget<Dismissible>(find.byType(Dismissible)).key;
    expect(after, before);
  });
  testWidgets('Sending keeps focus and preserves edits during delivery', (
    tester,
  ) async {
    final delivery = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ChatComposer(onSend: (_, _) => delivery.future),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'First');
    await tester.tap(find.byTooltip('Gönder'));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), 'Next draft');
    delivery.complete();
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Next draft',
    );
  });

  testWidgets('Chat reserves keyboard space once and keeps messages visible', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    const bodyKey = ValueKey('messages');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScaffold(
          body: const SizedBox.expand(key: bodyKey),
          bottomNavigationBar: ChatComposer(onSend: (_, _) async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(bodyKey)).height, greaterThan(400));
    expect(
      tester.getBottomRight(find.byType(TextField)).dy,
      lessThanOrEqualTo(500),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).maxLines, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Chat theme picker groups light/dark themes and saves choice', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ChatThemes.selected.value = 'blue';
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScaffold(
          appBar: AppBar(actions: const [ChatThemeButton()]),
          body: const Text('Sohbet'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Sohbet'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byTooltip('Sohbet teması'));
    await tester.pumpAndSettle();
    expect(find.text('Aydınlık Temalar'), findsOneWidget);
    expect(find.text('Karanlık Temalar'), findsOneWidget);
    for (final removed in ['Karanlık', 'Açık', 'Mor', 'Şeftali', 'Nane']) {
      expect(find.text(removed), findsNothing, reason: removed);
    }
    // Leylak, aydinlik basligiyla karanlik basligi arasinda.
    final lightY = tester.getCenter(find.text('Aydınlık Temalar')).dy;
    final darkY = tester.getCenter(find.text('Karanlık Temalar')).dy;
    final lilacY = tester.getCenter(find.text('Leylak')).dy;
    expect(lilacY, inExclusiveRange(lightY, darkY));
    expect(tester.getCenter(find.text('✓ Gece mavisi')).dy, greaterThan(darkY));
    await tester.tap(find.text('Leylak'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Sohbet'))).brightness,
      Brightness.light,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('neural_chat_theme'), 'lilac');
  });
  testWidgets('Composer stays above keyboard and returns after dismissal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: ChatComposer(onSend: (_, _) async {}),
        ),
      ),
    );
    final resting = tester.getBottomRight(find.byType(TextField)).dy;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(
      tester.getBottomRight(find.byType(TextField)).dy,
      lessThanOrEqualTo(500),
    );
    expect(
      tester.getBottomRight(find.byTooltip('Gönder')).dy,
      lessThanOrEqualTo(500),
    );
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pump();
    expect(tester.getBottomRight(find.byType(TextField)).dy, resting);
  });
  testWidgets('Cancelling attachment returns to chat without sending', (
    tester,
  ) async {
    var sent = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatComposer(
            onSend: (_, _) async {
              sent = true;
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Taslak');
    await tester.tap(find.byTooltip('Ekle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dosya gönder'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Geri dön'), findsOneWidget);
    await tester.tap(find.text('Vazgeç ve geri dön'));
    await tester.pumpAndSettle();
    expect(sent, isFalse);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Taslak',
    );
  });
  testWidgets('Swipe replies without removing the message', (tester) async {
    var replied = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            mine: false,
            text: 'Kaydır',
            time: '12:00',
            onReply: () => replied = true,
          ),
        ),
      ),
    );
    await tester.drag(find.text('Kaydır'), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(replied, isTrue);
    expect(find.text('Kaydır'), findsOneWidget);
  });
  testWidgets(
    'Immediate send delegates its time to the server and clears the draft',
    (tester) async {
      String? sent;
      DateTime? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: ChatComposer(
              onSend: (text, date) async {
                sent = text;
                opened = date;
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Bugün sana bir mektup');
      await tester.tap(find.byTooltip('Gönder'));
      await tester.pump();
      expect(sent, 'Bugün sana bir mektup');
      expect(opened, isNull);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );

  testWidgets('Failed send keeps its text separately for retry', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ChatComposer(
            onSend: (text, date) async {
              attempts++;
              throw Exception('offline');
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Kaybolmasın');
    await tester.tap(find.byTooltip('Gönder'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('Kaybolmasın'), findsOneWidget);
    expect(find.textContaining('Gönderilemedi'), findsOneWidget);
    await tester.tap(find.text('Tekrar gönder'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Kaybolmasın'), findsOneWidget);
  });

  testWidgets('Reply preview can be cancelled without discarding draft', (
    tester,
  ) async {
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ChatComposer(
            replyPreview: 'Önceki mektup',
            onCancelReply: () => cancelled = true,
            onSend: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Yanıtım');
    await tester.tap(find.byTooltip('Yanıtı kaldır'));
    expect(cancelled, isTrue);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Yanıtım',
    );
  });

  testWidgets('Left swipe opens the menu with both delete actions', (
    tester,
  ) async {
    var replied = false;
    var hidden = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            mine: true,
            text: 'Mektup',
            time: '12:00',
            onReply: () => replied = true,
            onDelete: () {},
            onDeleteForMe: () => hidden = true,
          ),
        ),
      ),
    );
    await tester.drag(find.text('Mektup'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Herkesten sil'), findsOneWidget);
    expect(find.text('Yanıtla'), findsNothing);
    await tester.tap(find.text('Kendimden sil'));
    await tester.pumpAndSettle();
    expect(hidden, isTrue);
    expect(replied, isFalse);
  });

  test(
    'Time refresh does not reconnect and stops after cancellation',
    () async {
      var listens = 0;
      var cancels = 0;
      final source = StreamController<int>(
        onListen: () => listens++,
        onCancel: () => cancels++,
      );
      final values = <int>[];
      final second = Completer<void>();
      final subscription =
          refreshStream(
            source.stream,
            interval: const Duration(milliseconds: 10),
          ).listen((value) {
            values.add(value);
            if (values.length == 2 && !second.isCompleted) second.complete();
          });
      source.add(7);
      await second.future.timeout(const Duration(seconds: 2));
      expect(values, [7, 7]);
      expect(listens, 1);
      await subscription.cancel();
      expect(cancels, 1);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(values, [7, 7]);
      unawaited(source.close());
    },
  );
}
