// Sohbet içinde mesaj arar.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../pair/couple_service.dart';
import '../../media/message_content.dart';
import '../../../core/theme/chat_theme.dart';
import '../../../core/utils/search_text.dart';
import '../chat_widgets.dart';

class SearchMessage {
  final String id, text;
  final DateTime date;
  final bool mine;

  /// En yeniden sayınca kaçıncı kayıt (1'den başlar, bilinmiyorsa 0).
  final int depth;
  late final String preview = messagePreview(text);
  late final String searchable = searchText(preview);
  SearchMessage(this.id, this.text, this.date, this.mine, {this.depth = 0});
}

bool searchableMessageOpen(
  Map<String, dynamic> data,
  String dateKey,
  DateTime now,
) {
  if (data['scheduled'] == false) return true;
  final date = data[dateKey];
  return date is Timestamp && !date.toDate().isAfter(now);
}

bool hiddenForUser(Map<String, dynamic> data, String userId) {
  final hiddenFor = data['hiddenFor'];
  return hiddenFor is List && hiddenFor.whereType<String>().contains(userId);
}

class MessageSearchPager {
  final String source;
  final String? secret;
  MessageSearchPager(this.source, {this.secret});
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool done = false;
  int scanned = 0;
  final messages = <SearchMessage>[];
  final _decoder = LetterDecodeCache();

  Future<void> next() async {
    if (done) return;
    await CoupleService.ensureReady();
    final pair = source.startsWith('couple/');
    final id = source.substring(source.indexOf('/') + 1);
    var query = FirebaseFirestore.instance
        .collection(pair ? 'couples' : 'chats')
        .doc(id)
        .collection(pair ? 'letters' : 'messages')
        .orderBy(pair ? 'createdAt' : 'sentAt', descending: true)
        .limit(100);
    if (_cursor != null) query = query.startAfterDocument(_cursor!);
    final page = await query.get();
    final visible = page.docs
        .where(
          (d) =>
              (pair || !hiddenForUser(d.data(), CoupleService.uid!)) &&
              searchableMessageOpen(
                d.data(),
                pair ? 'openDate' : 'openAt',
                DateTime.now(),
              ),
        )
        .toList();
    final decoded = pair
        ? await _decoder.decode(secret!, {
            for (final d in visible) d.id: d.data()['cipher'] as String,
          })
        : <String, String?>{};
    final added = <SearchMessage>[];
    for (final document in visible) {
      final data = document.data();
      final text = pair ? decoded[document.id] : data['text'] as String?;
      if (text == null) continue;
      final date = data[pair ? 'createdAt' : 'sentAt'];
      added.add(
        SearchMessage(
          document.id,
          text,
          date is Timestamp ? date.toDate() : DateTime.now(),
          data[pair ? 'from' : 'sender'] == CoupleService.uid,
          depth: scanned + page.docs.indexOf(document) + 1,
        ),
      );
    }
    messages.addAll(added);
    scanned += page.docs.length;
    if (page.docs.isNotEmpty) _cursor = page.docs.last;
    done = page.docs.length < 100;
  }
}

/// Sohbet içi aramanın durumu. Sorgu yazılıyken eski sayfalar sonuna kadar
/// kendiliğinden taranır. Sonuçlar yeniden eskiye sıralıdır.
class ChatSearch extends ChangeNotifier {
  ChatSearch(this._createPager);
  final MessageSearchPager Function() _createPager;
  final input = TextEditingController();
  MessageSearchPager? _pager;
  String query = '';
  List<SearchMessage> matches = const [];
  int index = 0;
  bool listOpen = true;
  bool busy = false;
  bool failed = false;

  /// Her yeni atlamada artar; yarıda kalan eski kaydırma bırakılır.
  int jump = 0;

  bool get isOpen => _pager != null;
  List<SearchMessage> get loaded => _pager?.messages ?? const [];

  void open() {
    _pager = _createPager();
    input.clear();
    query = '';
    matches = const [];
    index = 0;
    listOpen = true;
    busy = failed = false;
    notifyListeners();
    load();
  }

  void close() {
    _pager = null;
    jump++;
    query = '';
    notifyListeners();
  }

  void type(String value) {
    query = searchText(value.trim());
    index = 0;
    listOpen = true;
    jump++;
    _filter();
    notifyListeners();
    load();
  }

  void showList() {
    listOpen = true;
    jump++;
    notifyListeners();
  }

  SearchMessage select(int i) {
    index = i;
    listOpen = false;
    notifyListeners();
    return matches[i];
  }

  /// [older] yönünde bir sonuç ilerler; liste açıkken önce seçili olana gider.
  SearchMessage? step({required bool older}) {
    if (matches.isEmpty) return null;
    final next = listOpen ? index : index + (older ? 1 : -1);
    return select(next.clamp(0, matches.length - 1));
  }

  void _filter() {
    matches = query.isEmpty
        ? const []
        : loaded.where((m) => m.searchable.contains(query)).toList();
  }

  Future<void> load() async {
    final pager = _pager;
    if (pager == null || busy || pager.done) return;
    busy = true;
    failed = false;
    notifyListeners();
    try {
      do {
        await pager.next();
        if (_pager != pager) return;
        _filter();
        notifyListeners();
      } while (!pager.done && query.isNotEmpty);
    } catch (_) {
      if (_pager != pager) return;
      failed = true;
    }
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _pager = null;
    input.dispose();
    super.dispose();
  }
}

String _stamp(DateTime date) =>
    '${date.day}.${date.month}.${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

/// Arama açıkken uygulama çubuğunun yerine geçer.
class ChatSearchBar extends StatelessWidget implements PreferredSizeWidget {
  final ChatSearch search;
  final void Function(SearchMessage) onSelect;
  const ChatSearchBar({
    super.key,
    required this.search,
    required this.onSelect,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  void _go(SearchMessage? message) {
    if (message == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    onSelect(message);
  }

  @override
  Widget build(BuildContext context) {
    final count = search.matches.length;
    return AppBar(
      titleSpacing: 0,
      leading: IconButton(
        tooltip: 'Aramayı kapat',
        icon: const Icon(Icons.arrow_back),
        onPressed: search.close,
      ),
      title: TextField(
        controller: search.input,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: search.type,
        onTap: search.showList,
        onSubmitted: (_) => _go(search.step(older: true)),
        decoration: const InputDecoration(
          hintText: 'Mesajlarda ara',
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
        ),
      ),
      actions: [
        if (search.query.isNotEmpty)
          Center(
            child: Text(
              '${count == 0 ? 0 : search.index + 1}/$count',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        IconButton(
          tooltip: 'Daha eski sonuç',
          icon: const Icon(Icons.keyboard_arrow_up),
          onPressed: count == 0 ? null : () => _go(search.step(older: true)),
        ),
        IconButton(
          tooltip: 'Daha yeni sonuç',
          icon: const Icon(Icons.keyboard_arrow_down),
          onPressed: count == 0 ? null : () => _go(search.step(older: false)),
        ),
      ],
    );
  }
}

/// Sohbet gövdesini sarar: kelimeyi vurgulatır, sonuç listesini üstüne açar.
class ChatSearchBody extends StatelessWidget {
  final ChatSearch search;
  final void Function(SearchMessage) onSelect;
  final Widget child;
  const ChatSearchBody({
    super.key,
    required this.search,
    required this.onSelect,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      SearchHighlight(query: search.query, child: child),
      if (search.isOpen && search.listOpen && search.query.isNotEmpty)
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: SearchHighlight(query: search.query, child: _results()),
        ),
    ],
  );

  Widget _results() => Column(
    children: [
      if (search.busy) const LinearProgressIndicator(),
      if (search.failed)
        TextButton.icon(
          onPressed: search.load,
          icon: const Icon(Icons.refresh),
          label: const Text('Mesajlar yüklenemedi. Yeniden dene.'),
        ),
      Expanded(
        child: search.matches.isEmpty
            ? Center(
                child: Text(
                  search.busy
                      ? 'Mesajlar taranıyor…'
                      : search.failed
                      ? 'Taranan mesajlarda sonuç yok.'
                      : 'Sonuç bulunamadı.',
                ),
              )
            : ListView.builder(
                itemCount: search.matches.length,
                itemBuilder: (context, index) {
                  final message = search.matches[index];
                  // Eşleşme uzun metnin sonundaysa da satırda görünsün.
                  final ranges = searchRanges(message.preview, search.query);
                  final from = ranges.isEmpty || ranges.first.$1 < 40
                      ? 0
                      : ranges.first.$1 - 20;
                  return ListTile(
                    selected: index == search.index,
                    title: HighlightedText(
                      '${from > 0 ? '…' : ''}${message.preview.substring(from).replaceAll('\n', ' ')}',
                    ),
                    subtitle: Text(
                      '${message.mine ? 'Sen' : 'Karşı taraf'} • ${_stamp(message.date)}',
                    ),
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      onSelect(search.select(index));
                    },
                  );
                },
              ),
      ),
    ],
  );
}

/// Listede kurulmamış bir mesaja ekran ekran kaydırarak ulaşır.
Future<void> scrollToMessage(
  ScrollController scroll,
  GlobalKey key, {
  required bool Function() stale,
}) async {
  if (key.currentContext == null && scroll.hasClients) scroll.jumpTo(0);
  await WidgetsBinding.instance.endOfFrame;
  while (!stale() &&
      key.currentContext == null &&
      scroll.hasClients &&
      scroll.position.pixels < scroll.position.maxScrollExtent) {
    final position = scroll.position;
    scroll.jumpTo(
      (position.pixels + position.viewportDimension * .8).clamp(
        0,
        position.maxScrollExtent,
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
  }
  final target = key.currentContext;
  if (stale() || target == null || !target.mounted) return;
  await Scrollable.ensureVisible(
    target,
    duration: const Duration(milliseconds: 280),
    alignment: 0.35,
  );
}

/// Sunucunun tek listede verdiği en fazla kayıt (server/src/access.mjs).
const _maxListLimit = 500;

/// Sonucu sohbette gösterir. Mesaj canlı listeye sığmayacak kadar eskiyse
/// çevresiyle birlikte ayrı bir sayfada açar.
Future<void> revealSearchResult(
  BuildContext context,
  ChatSearch search,
  SearchMessage message, {
  required String source,
  required bool Function() loaded,
  required void Function(int limit) loadUpTo,
  required ScrollController scroll,
  required GlobalKey key,
  required VoidCallback highlight,
}) async {
  final ticket = ++search.jump;
  bool stale() => !context.mounted || ticket != search.jump;
  if (!loaded() && message.depth <= _maxListLimit) {
    // Pay: aramadan sonra gelen yeni mesajlar pencereyi kaydırır.
    loadUpTo((message.depth + 50).clamp(1, _maxListLimit));
    for (var i = 0; i < 80 && !loaded() && !stale(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
  if (!context.mounted || stale()) return;
  if (!loaded()) {
    final all = search.loaded;
    final at = all.indexWhere((m) => m.id == message.id);
    if (at < 0) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _SearchContextScreen(
          source: source,
          query: search.query,
          targetId: message.id,
          messages: all.sublist(
            (at - 15).clamp(0, all.length),
            (at + 16).clamp(0, all.length),
          ),
        ),
      ),
    );
    return;
  }
  await scrollToMessage(scroll, key, stale: stale);
  if (!stale()) highlight();
}

/// Eski bir sonucun çevresindeki mesajlar, salt okunur.
class _SearchContextScreen extends StatefulWidget {
  final String source, query, targetId;
  final List<SearchMessage> messages;
  const _SearchContextScreen({
    required this.source,
    required this.query,
    required this.targetId,
    required this.messages,
  });
  @override
  State<_SearchContextScreen> createState() => _SearchContextScreenState();
}

class _SearchContextScreenState extends State<_SearchContextScreen> {
  final _target = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _target.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.35);
    });
  }

  @override
  Widget build(BuildContext context) => ChatScaffold(
    starsSource: widget.source,
    appBar: AppBar(title: const Text('Eski mesajlar')),
    body: SearchHighlight(
      query: widget.query,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            for (final message in widget.messages.reversed)
              MessageBubble(
                key: message.id == widget.targetId ? _target : null,
                messageId: message.id,
                highlighted: message.id == widget.targetId,
                mine: message.mine,
                text: message.text,
                sentAt: message.date,
                time: _stamp(message.date),
              ),
          ],
        ),
      ),
    ),
  );
}
