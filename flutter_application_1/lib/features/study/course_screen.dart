// Defter görünümlü ders notu ekranıdır.
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import 'package:file_picker/file_picker.dart';
import 'package:gal/gal.dart';
import 'course_repository.dart';
import 'course_folder_color.dart';
import 'course_search_screen.dart';
import 'course_note_text.dart';
import 'course_video.dart';
import 'course_expiry.dart';
import 'course_offline.dart';
import 'course_scan.dart';
import '../media/audio_file_types.dart';
import '../media/local_audio_dialog.dart';
import '../../core/widgets/pdf_viewer_screen.dart';
import 'package:open_filex/open_filex.dart';
import '../../core/utils/search_text.dart';
import '../../core/widgets/above_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../pair/couple_service.dart';
import '../pair/paired_gate.dart';
import '../media/image_util.dart';
import '../media/media_names_screen.dart';
import '../media/media_viewer.dart';
import '../reminders/reminder_service.dart';
import '../../core/utils/user_errors.dart';

/// Not metnindeki http/https ve www. baglantilari (sirasiyla, tekrarsiz).
List<String> courseNoteLinks(String text) {
  final links = <String>[];
  for (final match in RegExp(
    r'(https?://[^\s<>"]+|www\.[^\s<>"]+)',
    caseSensitive: false,
  ).allMatches(text)) {
    final link = match.group(0)!.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
    if (link.isNotEmpty && !links.contains(link)) links.add(link);
  }
  return links;
}

class SharedCoursesScreen extends StatelessWidget {
  const SharedCoursesScreen({super.key});
  @override
  Widget build(BuildContext context) => PairedGate(
    title: 'Ortak Ders Notları',
    builder: (cid, secret) =>
        CourseFoldersScreen(repository: SharedCourseRepository(cid, secret)),
  );
}

class PersonalCoursesScreen extends StatefulWidget {
  const PersonalCoursesScreen({super.key});
  @override
  State<PersonalCoursesScreen> createState() => _PersonalCoursesScreenState();
}

class _PersonalCoursesScreenState extends State<PersonalCoursesScreen> {
  late Future<String> _owner = _load();
  Future<String> _load() async {
    // Kayitli hesap kimligiyle hemen acilir; baglanti beklenmez.
    final cached = (await SharedPreferences.getInstance()).getString('my_uid');
    if (cached != null && cached.isNotEmpty) return cached;
    await CoupleService.ensureReady().timeout(const Duration(seconds: 6));
    final uid = CoupleService.uid;
    if (uid == null) throw Exception('Kişisel hesabın henüz hazır değil.');
    return uid;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _owner,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return CourseFoldersScreen(
          repository: LocalCourseRepository(snapshot.data!),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Ders Notlarım')),
        body: Center(
          child: snapshot.hasError
              ? TextButton(
                  onPressed: () => setState(() => _owner = _load()),
                  child: const Text('Kişisel alan açılamadı. Yeniden dene.'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}

class CourseFoldersScreen extends StatefulWidget {
  final CourseRepository repository;
  final LessonFolder? parent;
  const CourseFoldersScreen({super.key, required this.repository, this.parent});
  @override
  State<CourseFoldersScreen> createState() => _CourseFoldersScreenState();
}

class _CourseFoldersScreenState extends State<CourseFoldersScreen> {
  Stream<List<LessonFolder>> _folders() =>
      widget.repository.folders(parent: widget.parent?.id);
  late Stream<List<LessonFolder>> _stream = _folders();
  bool _busy = false;
  final _unseen = <String, Future<bool>>{};
  /// İndirilmiş klasörlerin cihazda kapladığı bayt.
  Map<String, int> _saved = {};

  SharedCourseRepository? get _sharedRepo {
    final repository = widget.repository;
    // İndirme yalnızca ana ders klasörlerinde sunulur.
    return repository is SharedCourseRepository && widget.parent == null
        ? repository
        : null;
  }

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final store = await _sharedRepo?.offline;
    if (store == null) return;
    try {
      await store.purgeExpired();
      final sizes = <String, int>{};
      for (final index in await store.all()) {
        if (index['parent'] != null) continue;
        final id = index['id'] as String;
        sizes[id] = await store.size(id);
      }
      if (mounted) setState(() => _saved = sizes);
    } catch (error) {
      debugPrint('Offline course list failed: $error');
    }
  }

  Future<void> _download(LessonFolder folder) async {
    setState(() => _busy = true);
    try {
      await _sharedRepo!.download(folder.id);
      await _loadSaved();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Klasör internetsiz kullanıma hazır.')),
        );
      }
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeDownload(LessonFolder folder) async {
    setState(() => _busy = true);
    try {
      await (await _sharedRepo!.offline)?.remove(folder.id);
      await _loadSaved();
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFolder(LessonFolder folder) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CourseNotesScreen(
          repository: widget.repository,
          folder: folder,
        ),
      ),
    );
    if (!mounted) return;
    setState(_unseen.clear);
    await _loadSaved();
  }

  Future<void> _rename(LessonFolder folder) async {
    final controller = TextEditingController(text: folder.title);
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.parent == null
              ? 'Ders klasörünü düzenle'
              : 'Konu klasörünü düzenle',
        ),
        content: TextField(
          controller: controller,
          maxLength: 100,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Klasör adı'),
          onSubmitted: (value) => Navigator.pop(ctx, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    if (title == null || title.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.renameFolder(folder.id, title);
      if (mounted) setState(() => _stream = _folders());
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.parent == null ? 'Yeni ders klasörü' : 'Yeni konu klasörü',
        ),
        content: TextField(
          controller: controller,
          maxLength: 100,
          decoration: InputDecoration(
            labelText: widget.parent == null ? 'Ders adı' : 'Konu adı',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Ekle'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    if (title == null || title.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.create(title, parent: widget.parent?.id);
      if (mounted) setState(() => _stream = _folders());
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(LessonFolder folder) async {
    if (!await _confirm(
      context,
      '${folder.title} klasörü, alt klasörleri ve içindeki tüm notlar silinsin mi?',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      if (!widget.repository.shared) {
        await _cancelReminders(folder.id);
      }
      final ids = <String>{folder.id};
      try {
        ids.addAll(
          (await widget.repository.folders(parent: folder.id).first).map(
            (child) => child.id,
          ),
        );
      } catch (_) {}
      await widget.repository.removeCourse(folder.id);
      CourseExpiry.cancelFolders(ids);
      final repository = widget.repository;
      if (repository is SharedCourseRepository) {
        await (await repository.offline)?.remove(folder.id);
      }
      if (mounted) setState(() => _stream = _folders());
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelReminders(String id) async {
    for (final note in await widget.repository.notes(id).first) {
      await ReminderService.cancel(note.id);
    }
    for (final child in await widget.repository.folders(parent: id).first) {
      await _cancelReminders(child.id);
    }
  }

  Future<void> _pin(LessonFolder folder) async {
    setState(() => _busy = true);
    try {
      await widget.repository.pinFolder(folder.id, !folder.pinned);
      if (mounted) setState(() => _stream = _folders());
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backup() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kişisel ders yedeği'),
        content: const Text(
          'Ders klasörlerin, notların, kodların ve görsellerin seçtiğin yere JSON dosyası olarak kaydedilecek. Bu dosya şifreli değildir; özel bir yerde sakla.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Dışa aktar'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await (widget.repository as LocalCourseRepository)
          .exportBackup();
      final path = await FilePicker.saveFile(
        dialogTitle: 'Ders yedeğini kaydet',
        fileName: 'ders-notlarim-${DateTime.now().millisecondsSinceEpoch}.json',
        bytes: bytes,
      );
      if (mounted && path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kişisel ders yedeği kaydedildi.')),
        );
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [
        IconButton(
          tooltip: 'Ders notlarında ara',
          onPressed: _busy
              ? null
              : () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CourseSearchScreen(
                      repository: widget.repository,
                      root: widget.parent,
                    ),
                  ),
                ),
          icon: const Icon(Icons.search),
        ),
        if (!widget.repository.shared && widget.parent == null)
          IconButton(
            tooltip: 'Yedeği dışa aktar',
            onPressed: _busy ? null : _backup,
            icon: const Icon(Icons.download_outlined),
          ),
      ],
      title: Text(
        widget.parent != null
            ? '${widget.parent!.title} • Konular'
            : widget.repository.shared
            ? 'Ortak Ders Notları'
            : 'Ders Notlarım',
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _busy ? null : _create,
      icon: const Icon(Icons.create_new_folder_outlined),
      label: Text(widget.parent == null ? 'Yeni ders' : 'Yeni konu klasörü'),
    ),
    body: Column(
      children: [
        if (_busy) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            widget.repository.shared
                ? 'Yalnızca gizli kelimeyle eşleştiğin kişiyle paylaşılır.'
                : 'Yalnızca bu cihazdaki kişisel alanında saklanır; paylaşılmaz.',
          ),
        ),
        Expanded(
          child: StreamBuilder<List<LessonFolder>>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() => _stream = _folders()),
                    child: const Text('Dersler yüklenemedi. Yeniden dene.'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final folders = [...snapshot.data!]
                ..sort((a, b) {
                  if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
                  return searchText(a.title).compareTo(searchText(b.title));
                });
              if (folders.isEmpty) {
                return Center(
                  child: Text(
                    widget.parent == null
                        ? 'Yeni ders ekleyerek notlarını düzenlemeye başla.'
                        : 'Tokenizer, Parse gibi konular için klasör ekle.',
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                itemCount: folders.length,
                itemBuilder: (context, i) => _NotebookRow(
                  title: folders[i].title,
                  color: courseFolderColors[folders[i].color],
                  // Acilis efekti yok: ders dogrudan acilir.
                  onTap: _busy ? null : () => _openFolder(folders[i]),
                  detail: _saved[folders[i].id] == null
                      ? null
                      : 'İnternetsiz hazır · '
                            '${courseSizeLabel(_saved[folders[i].id]!)}',
                  badge: FutureBuilder<bool>(
                    future: _unseen.putIfAbsent(
                      folders[i].id,
                      () => widget.repository
                          .hasUnseen(folders[i].id)
                          .catchError((_) => false),
                    ),
                    builder: (context, unseen) => unseen.data == true
                        ? const Padding(
                            padding: EdgeInsets.only(right: 4),
                            child: Badge(label: Text('Yeni')),
                          )
                        : const SizedBox.shrink(),
                  ),
                  // Sade gorunum: islemler tek menude toplanir.
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (folders[i].pinned)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(Icons.push_pin, size: 18),
                        ),
                      AboveMenuButton<String>(
                        enabled: !_busy,
                        tooltip: 'Klasör işlemleri',
                        onSelected: (action) {
                          final folder = folders[i];
                          switch (action) {
                            case 'rename':
                              _rename(folder);
                            case 'color':
                              CourseFolderColorButton.pick(
                                context,
                                widget.repository,
                                folder,
                                () => setState(() => _stream = _folders()),
                              );
                            case 'pin':
                              _pin(folder);
                            case 'remove':
                              _remove(folder);
                            case 'download':
                              _download(folder);
                            case 'undownload':
                              _removeDownload(folder);
                          }
                        },
                        itemBuilder: (_) => [
                          if (_sharedRepo != null)
                            PopupMenuItem(
                              value: 'download',
                              child: Text(
                                _saved.containsKey(folders[i].id)
                                    ? 'İndirmeyi güncelle'
                                    : 'İnternetsiz kullan',
                              ),
                            ),
                          if (_saved.containsKey(folders[i].id))
                            const PopupMenuItem(
                              value: 'undownload',
                              child: Text('İndirmeyi kaldır'),
                            ),
                          PopupMenuItem(
                            value: 'rename',
                            child: Text(
                              widget.parent == null
                                  ? 'Ders adını düzenle'
                                  : 'Konu adını düzenle',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'color',
                            child: Text('Rengini değiştir'),
                          ),
                          PopupMenuItem(
                            value: 'pin',
                            child: Text(
                              folders[i].pinned
                                  ? 'Sabitlemeyi kaldır'
                                  : 'En üste sabitle',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'remove',
                            child: Text('Sil'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class CourseNotesScreen extends StatefulWidget {
  final CourseRepository repository;
  final LessonFolder folder;
  final String initialQuery;
  const CourseNotesScreen({
    super.key,
    required this.repository,
    required this.folder,
    this.initialQuery = '',
  });
  @override
  State<CourseNotesScreen> createState() => _CourseNotesScreenState();
}

class _CourseNotesScreenState extends State<CourseNotesScreen> {
  final _text = TextEditingController();
  final _link = TextEditingController();
  late final _query = TextEditingController(text: widget.initialQuery);
  late Stream<List<LessonNote>> _stream = widget.repository.notes(
    widget.folder.id,
  );
  bool _busy = false;
  String _kind = 'text';
  bool _showSearch = false;
  final _cleanedVideos = <String>{};
  final _pages = PageController();
  late final Stream<List<LessonFolder>> _topics = widget.repository.folders(
    parent: widget.folder.id,
  );
  final _unseenTopics = <String, Future<bool>>{};

  /// Ekran açılmadan önceki son görülme; bu ziyaret boyunca değişmez.
  DateTime? _mark;
  DateTime? _marked;
  String _expiryKey = '';

  @override
  void initState() {
    super.initState();
    widget.repository
        .seenMark(widget.folder.id)
        .then((mark) {
          if (mounted) setState(() => _mark = mark);
        })
        .catchError((_) {});
  }

  /// Gelen notları görüldü sayar ve dosya hatırlatıcılarını günceller.
  void _track(List<LessonNote> notes) {
    if (_mark != null) {
      DateTime? latest;
      for (final note in notes) {
        final added = note.added;
        if (added != null && (latest == null || added.isAfter(latest))) {
          latest = added;
        }
      }
      if (latest != null && latest != _marked) {
        _marked = latest;
        widget.repository
            .markSeen(widget.folder.id, latest)
            .catchError((_) {});
      }
    }
    final key = [
      for (final note in notes)
        if (courseFileKinds.contains(note.kind))
          '${note.id}:${note.videoChunks}:${note.keepDays}',
    ].join();
    if (key == _expiryKey) return;
    _expiryKey = key;
    CourseExpiry.sync(
      widget.folder.id,
      notes,
      shared: widget.repository.shared,
    );
  }

  Future<void> _scan() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CourseScanScreen(
          onSave: (file, name) =>
              _sendFile(document: true, scanned: (file: file, name: name)),
        ),
      ),
    );
  }

  /// Sayfayı kenarından çevirir; dönüş 90 dereceyi geçmez, yaprak kaybolmaz.
  Widget _turn(int index, Widget page) => AnimatedBuilder(
    animation: _pages,
    child: page,
    builder: (context, child) {
      var delta = 0.0;
      if (_pages.hasClients && _pages.position.haveDimensions) {
        delta = ((_pages.page ?? index.toDouble()) - index).clamp(-1.0, 1.0);
      }
      return Transform(
        alignment: delta >= 0 ? Alignment.centerLeft : Alignment.centerRight,
        filterQuality: FilterQuality.medium,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateY(-delta * 0.85),
        child: DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22 * delta.abs()),
                blurRadius: 16,
                offset: Offset(-12 * delta, 0),
              ),
            ],
          ),
          child: child,
        ),
      );
    },
  );

  Future<void> _goToPage(int index) async {
    if (!_pages.hasClients) return;
    await _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 480),
      curve: Curves.easeInOutCubic,
    );
  }

  Future<void> _sendAudio() => _sendFile(document: false);
  Future<void> _sendDocument() => _sendFile(document: true);

  /// Ses dosyasi veya belge (PDF, Word, Excel, PowerPoint, metin) ekler.
  /// [scanned] verilirse dosya seçtirmeden taranan PDF eklenir.
  Future<bool> _sendFile({
    required bool document,
    ({File file, String name})? scanned,
  }) async {
    if (_busy) return false;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    LessonNote? pending;
    File? pickedCopy;
    try {
      final selected = scanned != null
          ? null
          : await FilePicker.pickFile(
              type: FileType.custom,
              allowedExtensions: document
                  ? courseDocumentTypes.keys.toList()
                  : AudioFileTypes.mimeTypes.keys.toList(),
            );
      if ((selected == null && scanned == null) || !mounted) return false;
      final selectedName = scanned?.name ?? selected!.name;
      final tooBig = document
          ? 'Belge en fazla 100 MB olabilir.'
          : 'Ses dosyası en fazla 100 MB olabilir.';
      final documentExtension = courseDocumentExtension(selectedName);
      if (document && documentExtension == null) {
        throw Exception(
          'Bu belge türü eklenemiyor. PDF, Word, Excel, PowerPoint veya metin dosyası seç.',
        );
      }
      final size = scanned != null
          ? await scanned.file.length()
          : await selected!.length();
      if (size != null && (size < 1 || size > 100 * 1024 * 1024)) {
        throw Exception(tooBig);
      }
      var keepDays = 7;
      if (document && widget.repository.shared) {
        if (!mounted) return false;
        final choice = await showDialog<int>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Belge ne kadar saklansın?'),
            children: [
              for (final (days, label) in const [
                (7, '1 hafta'),
                (30, '1 ay'),
                (0, 'Süresiz'),
              ])
                SimpleDialogOption(
                  key: Key('course-keep-$days'),
                  onPressed: () => Navigator.pop(context, days),
                  child: Text(label),
                ),
            ],
          ),
        );
        if (choice == null || !mounted) return false;
        keepDays = choice;
      }
      final cache = await getTemporaryDirectory();
      pickedCopy = File(
        '${cache.path}/course_audio_import_${const Uuid().v4()}',
      );
      final sink = pickedCopy.openWrite();
      var received = 0;
      try {
        final Stream<List<int>> source = scanned != null
            ? scanned.file.openRead()
            : selected!.readAsByteStream();
        await for (final bytes in source) {
          received += bytes.length;
          if (received > 100 * 1024 * 1024) {
            throw Exception(tooBig);
          }
          sink.add(bytes);
        }
      } finally {
        await sink.close();
      }
      if (received == 0) {
        throw Exception(
          document
              ? 'Belge boş veya Drive üzerinden indirilemedi.'
              : 'Ses dosyası boş veya Drive üzerinden indirilemedi.',
        );
      }
      final kind = document ? 'document' : 'audio';
      final ext = document
          ? documentExtension!
          : AudioFileTypes.extension(selectedName);
      final fileName = document ? _documentName(selectedName) : null;
      final noteText = _textWithLink(
        _text.text.trim().isEmpty ? selectedName : _text.text.trim(),
        _link.text,
      );
      pending = LessonNote(
        id: const Uuid().v4(),
        kind: kind,
        text: noteText,
        audioExtension: document ? 'm4a' : ext,
        fileName: fileName,
        created: DateTime.now(),
        keepDays: keepDays,
      );
      final chunks = await CourseVideo.save(
        widget.repository,
        widget.folder.id,
        pending.id,
        XFile(pickedCopy.path, name: selectedName),
        kind: kind,
        extension: ext,
        fileName: fileName,
        keepDays: keepDays,
      );
      await widget.repository.add(
        widget.folder.id,
        LessonNote.fromJson({...pending.toJson(), 'videoChunks': chunks}),
      );
      pending = null;
      if (mounted) {
        setState(() {
          _text.clear();
          _link.clear();
          _stream = widget.repository.notes(widget.folder.id);
        });
      }
      return true;
    } catch (error) {
      if (pending != null) {
        await CourseVideo.remove(
          widget.repository,
          widget.folder.id,
          pending,
        ).catchError((_) {});
        await widget.repository
            .removeNote(widget.folder.id, pending.id)
            .catchError((_) {});
      }
      if (mounted) {
        showUserError(context, error);
      }
      return false;
    } finally {
      if (pickedCopy != null && await pickedCopy.exists()) {
        await pickedCopy.delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Belge adini guvenli ve kisa tutar (uzanti korunur).
  static String _documentName(String name) {
    final clean = name.trim().replaceAll(
      RegExp(r'[\\/:*?"<>|\u0000-\u001f]'),
      '_',
    );
    return clean.length <= 120 ? clean : clean.substring(clean.length - 120);
  }

  /// PDF uygulama icindeki goruntuleyicide acilir (baska uygulamaya verilmez);
  /// Word, Excel vb. telefondaki uygun uygulamayla acilir.
  Future<void> _openDocument(LessonNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    File? temporary;
    try {
      final extension = courseMediaExtension(note.toJson());
      final pdf = extension == 'pdf';
      // PDF goruntuleyici guvenlik geregi yalnizca bu klasordeki dosyalari acar.
      final directory = await Directory(
        pdf
            ? '${(await getApplicationSupportDirectory()).path}/browser_downloads/course_view'
            : '${(await getTemporaryDirectory()).path}/course_documents',
      ).create(recursive: true);
      final base = (note.fileName ?? 'belge.$extension').replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      temporary = File(
        '${directory.path}/${DateTime.now().millisecondsSinceEpoch}_$base',
      );
      final loaded = await CourseVideo.load(
        widget.repository,
        widget.folder.id,
        note,
        temporary,
      );
      // Kisisel derste kaynak dosya dogrudan gelir; goruntuleme icin kopyalanir,
      // asil dosya silinmez.
      final file = loaded.path == temporary.path
          ? loaded
          : await loaded.copy(temporary.path);
      if (!mounted) return;
      if (pdf) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => PdfViewerScreen(file: file)),
        );
      } else {
        final result = await OpenFilex.open(
          file.path,
          type: courseDocumentTypes[extension],
        );
        if (result.type != ResultType.done) {
          throw Exception(
            'Bu belgeyi açabilecek bir uygulama bulunamadı. PDF dosyaları uygulama içinde açılır.',
          );
        }
        // Dis uygulama dosyayi okurken silinmesin; gecici klasor sistemce temizlenir.
        temporary = null;
      }
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _copyLinks(LessonNote note) async {
    final links = courseNoteLinks(note.text);
    await Clipboard.setData(ClipboardData(text: links.join('\n')));
    _notice(
      links.length == 1
          ? 'Bağlantı kopyalandı.'
          : '${links.length} bağlantı kopyalandı.',
    );
  }

  /// Not gorselini telefonun galerisine kaydeder.
  Future<void> _saveImage(LessonNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = widget.repository.shared
          ? base64Decode(note.image!)
          : await (await (widget.repository as LocalCourseRepository).imageFile(
              note.image!,
            )).readAsBytes();
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      if (!await Gal.hasAccess()) {
        throw Exception('Galeriye kaydetme izni verilmedi.');
      }
      await Gal.putImageBytes(bytes);
      _notice('Görsel galeriye kaydedildi.');
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Belgeyi telefonun klasorune (varsayilan Indirilenler) kaydeder; yeri
  /// kullanici secer.
  Future<void> _saveDocument(LessonNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    File? temporary;
    try {
      final extension = courseMediaExtension(note.toJson());
      final directory = await Directory(
        '${(await getTemporaryDirectory()).path}/course_documents',
      ).create(recursive: true);
      temporary = File(
        '${directory.path}/${DateTime.now().microsecondsSinceEpoch}.$extension',
      );
      final file = await CourseVideo.load(
        widget.repository,
        widget.folder.id,
        note,
        temporary,
      );
      final path = await FilePicker.saveFile(
        dialogTitle: 'Belgeyi kaydet',
        fileName: note.fileName ?? 'belge.$extension',
        bytes: await file.readAsBytes(),
      );
      if (path != null) _notice('Belge kaydedildi.');
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _documentButton(LessonNote note) {
    final shared = widget.repository.shared;
    final expired = courseVideoExpired(note, shared: shared);
    final uploading = shared && note.videoChunks == 0;
    final pdf = courseMediaExtension(note.toJson()) == 'pdf';
    return TextButton.icon(
      key: Key('course-document-${note.id}'),
      onPressed: _busy || expired || uploading
          ? null
          : () => _openDocument(note),
      icon: Icon(pdf ? Icons.picture_as_pdf : Icons.description_outlined),
      label: Text(
        expired
            ? 'Belgenin saklama süresi doldu'
            : uploading
            ? 'Belge yükleniyor…'
            : '${note.fileName ?? 'Belgeyi aç'}'
                  '${shared ? ' · ${courseKeepLabel(note.keepDays)}' : ''}',
      ),
    );
  }

  Future<void> _openAudio(LessonNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    File? temporary;
    try {
      final directory = await Directory(
        '${(await getTemporaryDirectory()).path}/course_audio',
      ).create(recursive: true);
      temporary = File(
        '${directory.path}/${const Uuid().v4()}.${AudioFileTypes.extension('file.${note.audioExtension}')}',
      );
      final file = await CourseVideo.load(
        widget.repository,
        widget.folder.id,
        note,
        temporary,
      );
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => LocalAudioDialog(
            file: file,
            title: note.text,
            allowExternal: true,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendVideo() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    LessonNote? pending;
    try {
      final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final id = const Uuid().v4();
      final noteText = _textWithLink(
        _text.text.trim().isEmpty ? picked.name : _text.text,
        _link.text,
      );
      pending = LessonNote(
        id: id,
        kind: 'video',
        text: noteText,
        created: DateTime.now(),
      );
      final chunks = await CourseVideo.save(
        widget.repository,
        widget.folder.id,
        id,
        picked,
      );
      await widget.repository.add(
        widget.folder.id,
        LessonNote(
          id: id,
          kind: 'video',
          text: pending.text,
          created: pending.created,
          videoChunks: chunks,
        ),
      );
      pending = null;
      if (mounted) {
        setState(() {
          _text.clear();
          _link.clear();
          _stream = widget.repository.notes(widget.folder.id);
        });
      }
    } catch (error) {
      if (pending != null) {
        await CourseVideo.remove(
          widget.repository,
          widget.folder.id,
          pending,
        ).catchError((_) {});
      }
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openVideo(LessonNote note) async {
    if (_busy) return;
    setState(() => _busy = true);
    File? temporary;
    try {
      final directory = await Directory(
        '${(await getTemporaryDirectory()).path}/course_video',
      ).create(recursive: true);
      temporary = File('${directory.path}/${const Uuid().v4()}.mp4');
      final file = await CourseVideo.load(
        widget.repository,
        widget.folder.id,
        note,
        temporary,
      );
      if (mounted) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => PrivateVideoScreen(file: file)),
        );
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _text.dispose();
    _link.dispose();
    _query.dispose();
    super.dispose();
  }

  String _textWithLink(String text, String link) {
    final value = link.trim();
    if (value.isEmpty) return text;
    final normalized = value.toLowerCase().startsWith('www.')
        ? 'https://$value'
        : value;
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty) {
      throw const FormatException('http:// veya https:// bağlantısı yaz.');
    }
    final body = text.trimRight();
    final result = body.isEmpty ? normalized : '$body\n$normalized';
    if (result.length > 50000) {
      throw Exception('Not en fazla 50.000 karakter olabilir.');
    }
    return result;
  }

  Future<void> _send({bool image = false}) async {
    if (_busy ||
        (!image && _text.text.trim().isEmpty && _link.text.trim().isEmpty)) {
      return;
    }
    setState(() => _busy = true);
    try {
      final body = _textWithLink(_text.text, _link.text);
      if (body.length > 50000) {
        throw Exception('Bir not en fazla 50.000 karakter olabilir.');
      }
      List<XFile> photos = [];
      if (image) {
        FocusScope.of(context).unfocus();
        photos = await ImagePicker().pickMultiImage(requestFullMetadata: false);
        if (photos.isEmpty) return;
        for (final picked in photos) {
          if (await picked.length() > 100 * 1024 * 1024) {
            throw Exception('Görsel en fazla 100 MB olabilir.');
          }
        }
      }
      var saved = 0;
      final albumId = photos.length > 1 ? const Uuid().v4() : null;
      try {
        for (var index = 0; index < (image ? photos.length : 1); index++) {
          String? photo;
          final id = const Uuid().v4();
          if (image) {
            final picked = photos[index];
            var bytes = await picked.readAsBytes();
            if (widget.repository.shared) {
              bytes = await compressToFit(bytes);
              photo = base64Encode(bytes);
            } else {
              final file = await (widget.repository as LocalCourseRepository)
                  .imageFile(id);
              await file.writeAsBytes(bytes, flush: true);
              photo = id;
            }
          }
          final note = LessonNote(
            id: id,
            kind: image ? 'image' : _kind,
            text: index != 0
                ? ''
                : image && body.trim().isEmpty
                ? datedNoteName()
                : body,
            image: photo,
            albumId: albumId,
            created: DateTime.now(),
          );
          try {
            await widget.repository.add(widget.folder.id, note);
          } catch (_) {
            if (photo != null && !widget.repository.shared) {
              final file = await (widget.repository as LocalCourseRepository)
                  .imageFile(id);
              if (await file.exists()) await file.delete();
            }
            rethrow;
          }
          saved++;
        }
      } finally {
        if (mounted && saved > 0) {
          _text.clear();
          _link.clear();
          setState(() => _stream = widget.repository.notes(widget.folder.id));
        }
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(LessonNote note) async {
    final controller = TextEditingController(text: note.text);
    final linkController = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Notu düzenle'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                minLines: 4,
                maxLines: 12,
                maxLength: 50000,
                style: note.kind == 'code'
                    ? const TextStyle(fontFamily: 'monospace')
                    : null,
              ),
              TextField(
                controller: linkController,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.link),
                  labelText: 'Bağlantı ekle (isteğe bağlı)',
                  hintText: 'https://…',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () {
              try {
                Navigator.pop(
                  ctx,
                  _textWithLink(controller.text, linkController.text),
                );
              } on FormatException catch (error) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(error.message)));
              }
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    Future<void>.delayed(
      const Duration(milliseconds: 350),
      linkController.dispose,
    );
    if (text == null || text == note.text || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.repository.editText(widget.folder.id, note.id, text);
      if (mounted) {
        setState(() => _stream = widget.repository.notes(widget.folder.id));
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(LessonNote note) async {
    if (!await _confirm(context, 'Bu not silinsin mi?') || !mounted) return;
    setState(() => _busy = true);
    try {
      if (!widget.repository.shared) {
        await ReminderService.cancel(note.id);
      }
      await widget.repository.removeNote(widget.folder.id, note.id);
      CourseExpiry.cancel(note.id);
      if (mounted) {
        setState(() => _stream = widget.repository.notes(widget.folder.id));
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pin(LessonNote note) async {
    setState(() => _busy = true);
    try {
      await widget.repository.pinNote(widget.folder.id, note.id, !note.pinned);
      if (mounted) {
        setState(() => _stream = widget.repository.notes(widget.folder.id));
      }
    } catch (error) {
      if (mounted) {
        showUserError(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _image(LessonNote note) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    if (widget.repository.shared) {
      final bytes = base64Decode(note.image!);
      return InkWell(
        onTap: () => showPrivatePhoto(context, bytes),
        child: Image.memory(
          bytes,
          width: double.infinity,
          height: height,
          fit: BoxFit.contain,
        ),
      );
    }
    return FutureBuilder(
      future: (widget.repository as LocalCourseRepository).imageFile(
        note.image!,
      ),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return SizedBox(height: height);
        final file = snapshot.data!;
        return InkWell(
          onTap: () async {
            final bytes = await file.readAsBytes();
            if (context.mounted) await showPrivatePhoto(context, bytes);
          },
          child: Image.file(
            file,
            width: double.infinity,
            height: height,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text('Görsel bulunamadı.'),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.folder.title),
      actions: [
        IconButton(
          tooltip: 'Konu klasörlerini yönet',
          icon: const Icon(Icons.folder_copy_outlined),
          onPressed: () async {
            await Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => CourseFoldersScreen(
                  repository: widget.repository,
                  parent: widget.folder,
                ),
              ),
            );
            if (mounted) setState(() {});
          },
        ),
        IconButton(
          tooltip: 'Notlarda ara',
          icon: const Icon(Icons.search),
          onPressed: () => setState(() {
            _showSearch = !_showSearch;
            if (!_showSearch) _query.clear();
          }),
        ),
      ],
    ),
    body: Column(
      children: [
        if (_showSearch || _query.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _query,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Bu klasördeki notlarda ara',
              ),
            ),
          ),
        StreamBuilder<List<LessonFolder>>(
          stream: _topics,
          builder: (context, snapshot) {
            final topics = snapshot.data ?? const <LessonFolder>[];
            if (topics.isEmpty) return const SizedBox.shrink();
            return SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                itemCount: topics.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => ActionChip(
                  avatar: const Icon(Icons.bookmark_outline, size: 18),
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(topics[index].title),
                      FutureBuilder<bool>(
                        future: _unseenTopics.putIfAbsent(
                          topics[index].id,
                          () => widget.repository
                              .hasUnseen(topics[index].id)
                              .catchError((_) => false),
                        ),
                        builder: (context, unseen) => unseen.data == true
                            ? const Padding(
                                padding: EdgeInsets.only(left: 6),
                                child: Badge(label: Text('Yeni')),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                  onPressed: () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CourseNotesScreen(
                          repository: widget.repository,
                          folder: topics[index],
                        ),
                      ),
                    );
                    if (mounted) setState(_unseenTopics.clear);
                  },
                ),
              ),
            );
          },
        ),
        Expanded(
          child: StreamBuilder<List<LessonNote>>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(
                      () => _stream = widget.repository.notes(widget.folder.id),
                    ),
                    child: const Text('Notlar yüklenemedi. Yeniden dene.'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final notes =
                  snapshot.data!
                      .where(
                        (note) => searchText(
                          note.text,
                        ).contains(searchText(_query.text.trim())),
                      )
                      .toList()
                    ..sort((a, b) {
                      final order = a.created.compareTo(b.created);
                      return order != 0 ? order : a.id.compareTo(b.id);
                    });
              for (final note in snapshot.data!) {
                if (courseFileKinds.contains(note.kind) &&
                    courseVideoExpired(
                      note,
                      shared: widget.repository.shared,
                    ) &&
                    _cleanedVideos.add(note.id)) {
                  CourseVideo.remove(
                    widget.repository,
                    widget.folder.id,
                    note,
                  ).catchError((_) {
                    _cleanedVideos.remove(note.id);
                  });
                }
              }
              _track(snapshot.data!);
              if (notes.isEmpty) {
                return const Center(
                  child: Text('Bu defter boş. Aşağıdan ilk sayfayı ekle.'),
                );
              }
              final fresh = [
                for (var i = 0; i < notes.length; i++)
                  if (widget.repository.isNew(notes[i], _mark)) i,
              ];
              final pageView = PageView.builder(
                controller: _pages,
                allowImplicitScrolling: true,
                itemCount: notes.length,
                itemBuilder: (context, index) {
                  final note = notes[index];
                  final shown = note.text;
                  final dark = Theme.of(context).brightness == Brightness.dark;
                  final paper = dark ? const Color(0xff121212) : Colors.white;
                  final ink = dark ? Colors.white : const Color(0xff111111);
                  final page = ColoredBox(
                    color: paper,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Önceki sayfa',
                                onPressed: index == 0
                                    ? null
                                    : () => _goToPage(index - 1),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              Expanded(
                                child: Text(
                                  'Sayfa ${index + 1} / ${notes.length}',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: ink),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Sonraki sayfa',
                                onPressed: index == notes.length - 1
                                    ? null
                                    : () => _goToPage(index + 1),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: DefaultTextStyle.merge(
                              style: TextStyle(color: ink, height: 1.5),
                              child: IconTheme.merge(
                                data: IconThemeData(color: ink),
                                child: Column(
                                  key: ValueKey(note.id),
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (note.kind == 'announcement')
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.campaign,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.tertiary,
                                            ),
                                            const SizedBox(width: 8),
                                            const Text(
                                              'Önemli duyuru!',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (fresh.contains(index))
                                      const Padding(
                                        padding: EdgeInsets.only(bottom: 6),
                                        child: Badge(label: Text('Yeni')),
                                      ),
                                    Text(
                                      note.kind == 'code'
                                          ? 'Kod'
                                          : note.kind == 'announcement'
                                          ? 'Ders duyurusu'
                                          : note.kind == 'image'
                                          ? 'Görsel not'
                                          : note.kind == 'document'
                                          ? 'Belge'
                                          : 'Not',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(color: ink),
                                    ),
                                    const SizedBox(height: 12),
                                    if (note.kind == 'audio')
                                      TextButton.icon(
                                        onPressed:
                                            _busy ||
                                                courseVideoExpired(note) ||
                                                (widget.repository.shared &&
                                                    note.videoChunks == 0)
                                            ? null
                                            : () => _openAudio(note),
                                        icon: const Icon(Icons.headphones),
                                        label: Text(
                                          courseVideoExpired(note)
                                              ? 'Ses dosyasının bir haftalık süresi doldu'
                                              : widget.repository.shared &&
                                                    note.videoChunks == 0
                                              ? 'Ses yükleniyor…'
                                              : 'Sesi dinle · 1 hafta saklanır',
                                        ),
                                      ),
                                    if (note.kind == 'document')
                                      _documentButton(note),
                                    if (note.kind == 'video')
                                      TextButton.icon(
                                        onPressed:
                                            _busy ||
                                                courseVideoExpired(note) ||
                                                (widget.repository.shared &&
                                                    note.videoChunks == 0)
                                            ? null
                                            : () => _openVideo(note),
                                        icon: const Icon(
                                          Icons.play_circle_outline,
                                        ),
                                        label: Text(
                                          courseVideoExpired(note)
                                              ? 'Videonun bir haftalık süresi doldu'
                                              : widget.repository.shared &&
                                                    note.videoChunks == 0
                                              ? 'Video yükleniyor…'
                                              : 'Videoyu izle · 1 hafta saklanır',
                                        ),
                                      ),
                                    if (note.image != null) _image(note),
                                    if (note.image != null)
                                      const SizedBox(height: 12),
                                    if (note.text.isNotEmpty)
                                      note.kind == 'code'
                                          ? SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: SelectableText(
                                                shown,
                                                style: const TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 14,
                                                  height: 1.5,
                                                ),
                                              ),
                                            )
                                          : CourseNoteText(shown),
                                    const SizedBox(height: 12),
                                    const Divider(height: 1),
                                    Wrap(
                                      children: [
                                        TextButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () => _edit(note),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 16,
                                          ),
                                          label: const Text('Düzenle'),
                                        ),
                                        IconButton(
                                          tooltip: note.pinned
                                              ? 'Sabitlemeyi kaldır'
                                              : 'Notu sabitle',
                                          onPressed: _busy
                                              ? null
                                              : () => _pin(note),
                                          icon: Icon(
                                            note.pinned
                                                ? Icons.push_pin
                                                : Icons.push_pin_outlined,
                                          ),
                                        ),
                                        if (note.text.isNotEmpty)
                                          TextButton.icon(
                                            onPressed: () async {
                                              await Clipboard.setData(
                                                ClipboardData(text: note.text),
                                              );
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Kopyalandı.',
                                                    ),
                                                  ),
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.copy,
                                              size: 16,
                                            ),
                                            label: const Text('Kopyala'),
                                          ),
                                        if (courseNoteLinks(
                                          note.text,
                                        ).isNotEmpty)
                                          IconButton(
                                            key: Key(
                                              'course-copy-link-${note.id}',
                                            ),
                                            tooltip: 'Bağlantıyı kopyala',
                                            onPressed: () => _copyLinks(note),
                                            icon: const Icon(Icons.link),
                                          ),
                                        if (note.image != null)
                                          IconButton(
                                            key: Key(
                                              'course-save-image-${note.id}',
                                            ),
                                            tooltip: 'Galeriye kaydet',
                                            onPressed: _busy
                                                ? null
                                                : () => _saveImage(note),
                                            icon: const Icon(
                                              Icons.download_outlined,
                                            ),
                                          ),
                                        if (note.kind == 'document')
                                          IconButton(
                                            key: Key(
                                              'course-save-document-${note.id}',
                                            ),
                                            tooltip: 'Belgeyi indir',
                                            onPressed:
                                                _busy ||
                                                    courseVideoExpired(
                                                      note,
                                                      shared: widget
                                                          .repository
                                                          .shared,
                                                    )
                                                ? null
                                                : () => _saveDocument(note),
                                            icon: const Icon(
                                              Icons.download_outlined,
                                            ),
                                          ),
                                        if (!widget.repository.shared)
                                          IconButton(
                                            tooltip: 'Hatırlatıcı kur',
                                            onPressed: _busy
                                                ? null
                                                : () => ReminderService.pick(
                                                    context,
                                                    note.id,
                                                  ),
                                            icon: const Icon(Icons.alarm_add),
                                          ),
                                        IconButton(
                                          tooltip: 'Notu sil',
                                          onPressed: _busy
                                              ? null
                                              : () => _delete(note),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                  return _turn(index, page);
                },
              );
              return Column(
                children: [
                  if (fresh.isNotEmpty)
                    ActionChip(
                      key: const Key('course-new-pages'),
                      avatar: const Icon(Icons.fiber_new_outlined, size: 18),
                      label: Text('Yeni: ${fresh.length} sayfa'),
                      onPressed: () => _goToPage(fresh.first),
                    ),
                  Expanded(child: pageView),
                ],
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<String>(
                      isDense: true,
                      value: _kind,
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _kind = v!),
                      items: const [
                        DropdownMenuItem(value: 'text', child: Text('Not')),
                        DropdownMenuItem(value: 'code', child: Text('Kod')),
                        DropdownMenuItem(
                          value: 'announcement',
                          child: Text('Duyuru'),
                        ),
                      ],
                    ),
                    IconButton(
                      key: const Key('course-scan'),
                      tooltip: 'Kamerayla not tara (PDF)',
                      onPressed: _busy ? null : _scan,
                      icon: const Icon(Icons.document_scanner_outlined),
                    ),
                    IconButton(
                      tooltip: 'Fotoğraflar ekle',
                      onPressed: _busy ? null : () => _send(image: true),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    IconButton(
                      tooltip: 'Ses dosyası ekle (Drive / cihaz)',
                      onPressed: _busy ? null : _sendAudio,
                      icon: const Icon(Icons.audio_file_outlined),
                    ),
                    IconButton(
                      key: const Key('course-add-document'),
                      tooltip: 'Belge ekle (PDF, Word, Excel…)',
                      onPressed: _busy ? null : _sendDocument,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                    ),
                    IconButton(
                      tooltip: 'Ders videosu ekle',
                      onPressed: _busy ? null : _sendVideo,
                      icon: const Icon(Icons.video_library_outlined),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        enabled: !_busy,
                        controller: _text,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 50000,
                        decoration: const InputDecoration(
                          hintText: 'Notunu yaz…',
                          counterText: '',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Notu ekle',
                      onPressed: _busy ? null : () => _send(),
                      icon: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                    ),
                  ],
                ),
                TextField(
                  enabled: !_busy,
                  controller: _link,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.link),
                    hintText: 'Bağlantı ekle (isteğe bağlı)',
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Silme onayı'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    ) ==
    true;

class _NotebookRow extends StatelessWidget {
  final String title;
  final Color? color;
  final VoidCallback? onTap;
  final Widget trailing, badge;
  final String? detail;
  const _NotebookRow({
    required this.title,
    required this.color,
    required this.onTap,
    required this.trailing,
    required this.badge,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cover = dark ? const Color(0xff1a1a1a) : Colors.white;
    final ink = dark ? Colors.white : const Color(0xff161616);
    final page = dark ? const Color(0xff2a2a2a) : const Color(0xffececec);
    final spine = color ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 92,
        child: Material(
          color: cover,
          elevation: 1,
          shadowColor: Colors.black26,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.horizontal(
              left: Radius.circular(4),
              right: Radius.circular(10),
            ),
            side: BorderSide(color: ink.withValues(alpha: 0.18)),
          ),
          child: InkWell(
            onTap: onTap,
            child: Row(
              children: [
                Container(
                  width: 14,
                  decoration: BoxDecoration(
                    color: spine,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(4),
                    ),
                  ),
                ),
                Container(width: 3, color: page),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: detail == null ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      if (detail != null)
                        Text(
                          detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: ink, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                badge,
                IconTheme(
                  data: IconThemeData(color: ink),
                  child: trailing,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
