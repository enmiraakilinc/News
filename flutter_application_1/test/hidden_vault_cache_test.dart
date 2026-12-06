// Gizli kasa onbelleginin otomatik sinamasidir.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/pair/hidden_vault_cache.dart';

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('vault');
    HiddenVaultCache.root = () async => temp;
  });
  tearDown(() async {
    await HiddenVaultCache.clearAll();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  VaultEntry entry(String id, {String from = 'me'}) => VaultEntry(
    id: id,
    from: from,
    cipher: 'iv:$id-cipher',
    reactions: {'me': '❤'},
  );

  test('saved first page loads back in the same order', () async {
    await HiddenVaultCache.save('u1', 'c1', [entry('b'), entry('a')]);
    final loaded = await HiddenVaultCache.load('u1', 'c1');
    expect(loaded.map((e) => e.id), ['b', 'a']);
    expect(loaded.first.cipher, 'iv:b-cipher');
    expect(loaded.first.reactions, {'me': '❤'});
  });

  test('cache is separate per account and couple', () async {
    await HiddenVaultCache.save('u1', 'c1', [entry('a')]);
    expect(await HiddenVaultCache.load('u2', 'c1'), isEmpty);
    expect(await HiddenVaultCache.load('u1', 'c2'), isEmpty);
  });

  test(
    'images that left the first page and deleted ones are removed',
    () async {
      await HiddenVaultCache.save('u1', 'c1', [entry('a'), entry('b')]);
      await HiddenVaultCache.save('u1', 'c1', [entry('c'), entry('a')]);
      expect((await HiddenVaultCache.load('u1', 'c1')).map((e) => e.id), [
        'c',
        'a',
      ]);
      await HiddenVaultCache.remove('u1', 'c1', 'a');
      expect((await HiddenVaultCache.load('u1', 'c1')).map((e) => e.id), ['c']);
      final files = await temp
          .list(recursive: true)
          .where((f) => f.path.endsWith('.c'))
          .length;
      expect(files, 1);
    },
  );

  test('unsafe ids are never written to disk', () async {
    await HiddenVaultCache.save('u1', 'c1', [entry('../x'), entry('ok')]);
    expect((await HiddenVaultCache.load('u1', 'c1')).map((e) => e.id), ['ok']);
  });

  test('decoded images are kept in memory per cipher and secret', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    HiddenVaultCache.remember('a', 'cipher', 'secret', bytes);
    expect(HiddenVaultCache.decoded('a', 'cipher', 'secret'), bytes);
    expect(HiddenVaultCache.decoded('a', 'cipher2', 'secret'), isNull);
    expect(HiddenVaultCache.decoded('a', 'cipher', 'other'), isNull);
  });
}
