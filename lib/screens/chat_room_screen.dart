import 'dart:io';
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, Clipboard, ClipboardData;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart' as photo;
import 'package:path_provider/path_provider.dart';

import 'chat_search.dart';
import 'call_screen.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/api/api_service.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/theme/app_theme.dart';
import 'package:login_firebase/utils/chat_format.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';
import 'package:login_firebase/widgets/voice_waveform.dart';
import 'package:login_firebase/widgets/message_context_menu.dart';

/// Ruang chat dengan optimistic UI, centang status, pagination, polling 5s,
/// dan sinkronisasi real-time lewat FCM foreground push.
class ChatRoomScreen extends StatefulWidget {
  final int chatId;
  final String title;
  final ChatUser? peer;
  final bool isGroup;
  final int memberCount;

  const ChatRoomScreen({
    super.key,
    required this.chatId,
    required this.title,
    this.peer,
    this.isGroup = false,
    this.memberCount = 2,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _focus = FocusNode();
  final _recorder = AudioRecorder();
  final _uploads = <String, Uint8List>{};
  ChatMessage? _reply;
  bool _recording = false, _busy = false, _typing = false, _polling = false;
  int _syncedId = 0;
  bool _paused = false;
  Timer? _recordLimit;
  Timer? _recordClock;
  StreamSubscription<Amplitude>? _recordAmplitude;
  final Stopwatch _recordWatch = Stopwatch();
  final List<double> _recordSamples = [];
  String? _cursor;
  DateTime? _lastTyping;

  void _notice(Object error) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException
                ? error.message
                : 'Gagal memproses pesan. Coba lagi.',
          ),
        ),
      );
    }
  }

  void _typingChanged(String value) {
    final now = DateTime.now();
    final active = value.trim().isNotEmpty;
    if (_lastTyping == null && !active) return;
    if (active &&
        _lastTyping != null &&
        now.difference(_lastTyping!).inSeconds < 2) {
      return;
    }
    _lastTyping = active ? now : null;
    ApiService.typing(widget.chatId, active).catchError((Object _) {});
  }

  void _startReply(ChatMessage m) {
    setState(() => _reply = m);
    _focus.requestFocus();
  }

  Future<void> _actions(ChatMessage m) async {
    await HapticFeedback.mediumImpact();
    if (!mounted) return;
    final action = await showMessageContextMenu(context, m);
    if (!mounted || action == null) return;
    if (action == 'reply') {
      _startReply(m);
      return;
    }
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: m.body));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Pesan disalin')));
      }
      return;
    }
    if (action == 'save-audio') {
      try {
        final bytes = await ApiService.download(m);
        if (!mounted) return;
        final uri = await FilePicker.saveFile(
          fileName: 'Pesan-suara-${m.id}.m4a',
          bytes: bytes,
          mimeType: 'audio/mp4',
          dialogTitle: 'Simpan pesan suara',
        );
        if (uri != null && mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Pesan suara disimpan')));
        }
      } catch (e) {
        _notice(e);
      }
      return;
    }
    Map<String, dynamic>? data;
    if (action == 'delete') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus untuk semua?'),
          content: Text(m.body, maxLines: 3, overflow: TextOverflow.ellipsis),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (yes != true) return;
    } else if (action == 'edit') {
      var value = m.body;
      final body = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Edit pesan'),
          content: TextFormField(
            initialValue: m.body,
            autofocus: true,
            maxLines: 4,
            maxLength: 2000,
            onChanged: (v) => value = v,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      if (body == null || body == m.body) return;
      data = {'body': body};
    } else {
      data = {'reaction': action == m.myReaction ? null : action};
    }
    try {
      final updated = await ApiService.change(m, data);
      if (mounted) setState(() => _replace(updated));
      _fetchNew();
    } catch (e) {
      _notice(e);
    }
  }

  void _replace(ChatMessage m) {
    final i = _messages.indexWhere((item) => item.id == m.id);
    if (i >= 0) _messages[i] = m;
    if (_reply?.id == m.id) _reply = m.deleted ? null : m;
  }

  Future<void> _pick() async {
    if (_busy) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Kamera'),
              subtitle: const Text('Ambil foto langsung'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeri'),
              subtitle: const Text('Pilih foto'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Dokumen dan file'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      if (choice != 'file') {
        final image = await photo.ImagePicker().pickImage(
          source: choice == 'camera'
              ? photo.ImageSource.camera
              : photo.ImageSource.gallery,
          maxWidth: 1800,
          maxHeight: 1800,
          imageQuality: 85,
          requestFullMetadata: false,
        );
        if (image == null || !mounted) return;
        if (await image.length() > 5 * 1024 * 1024) {
          throw ApiException('Ukuran foto maksimal 5 MB');
        }
        final bytes = await image.readAsBytes();
        final ext = ChatFormat.imageExtension(bytes);
        if (ext == null) {
          throw ApiException(
            'Format foto tidak didukung. Pilih JPG, PNG, atau WebP.',
          );
        }
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Kirim foto?'),
            content: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Kirim'),
              ),
            ],
          ),
        );
        if (confirmed == true && mounted) {
          await _sendText(
            filename: 'Foto-${DateTime.now().millisecondsSinceEpoch}.$ext',
            bytes: bytes,
          );
        }
        return;
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'jpg',
          'jpeg',
          'png',
          'webp',
          'pdf',
          'doc',
          'docx',
          'xls',
          'xlsx',
          'ppt',
          'pptx',
          'txt',
        ],
      );
      if (files.isEmpty || !mounted) return;
      final f = files.first;
      if ((await f.length() ?? 0) > 5 * 1024 * 1024) {
        throw ApiException('Ukuran maksimal 5 MB');
      }
      final name = f.name.replaceAll(RegExp(r'[^a-zA-Z0-9 .()-]'), '_');
      final bytes = await f.readAsBytes();
      if (mounted) await _sendText(filename: name, bytes: bytes);
    } catch (e) {
      _notice(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _voice({bool cancel = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!_recording) {
        if (!await _recorder.hasPermission()) {
          throw ApiException('Izinkan akses mikrofon untuk merekam.');
        }
        final dir = await getTemporaryDirectory();
        if (!mounted) return;
        await _recorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
          path:
              '${dir.path}/voice-${DateTime.now().microsecondsSinceEpoch}.m4a',
        );
        if (!mounted) return;
        _recording = true;
        _paused = false;
        _recordSamples.clear();
        _recordWatch
          ..reset()
          ..start();
        _recordAmplitude?.cancel();
        _recordAmplitude = _recorder
            .onAmplitudeChanged(const Duration(milliseconds: 100))
            .listen((amplitude) {
              if (!mounted || !_recording || _paused) return;
              setState(() {
                _recordSamples.add(voiceDbLevel(amplitude.current));
                if (_recordSamples.length > 100) _recordSamples.removeAt(0);
              });
            }, onError: (_) {});
        _recordClock?.cancel();
        _recordClock = Timer.periodic(const Duration(milliseconds: 250), (_) {
          if (mounted && _recording) setState(() {});
        });
        _recordLimit = Timer(const Duration(minutes: 5), () async {
          if (!mounted || !_recording) return;
          try {
            await _recorder.pause();
            _recordWatch.stop();
            _recordClock?.cancel();
            if (mounted) setState(() => _paused = true);
          } catch (e) {
            _notice(e);
          }
        });
      } else {
        _recordLimit?.cancel();
        _recordClock?.cancel();
        await _recordAmplitude?.cancel();
        _recordAmplitude = null;
        _recordWatch.stop();
        _recording = false;
        if (cancel) {
          await _recorder.cancel();
          return;
        }
        final path = await _recorder.stop();
        if (path == null) throw ApiException('Rekaman tidak tersedia');
        final file = File(path);
        final bytes = await file.readAsBytes();
        await file.delete();
        if (mounted) await _sendText(filename: 'Pesan suara.m4a', bytes: bytes);
      }
    } catch (e) {
      _notice(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  final _textCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  final List<ChatMessage> _messages = [];
  int _deliveredUpTo = 0;
  int _readUpTo = 0;
  bool _hasMore = false;
  bool _loading = true;
  ChatUser? _livePeer;
  bool _presenceAvailable = true;
  bool _loadingOlder = false;
  String? _error;

  Timer? _pollTimer;
  StreamSubscription? _msgSub;
  int _localCounter = 0;

  @override
  void initState() {
    super.initState();
    NotificationService.activeChatId = widget.chatId;
    _livePeer = widget.peer;
    _scrollCtrl.addListener(_onScroll);
    _loadInitial();

    // Cadangan real-time: polling setiap 2 detik
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _fetchNew());

    // Push FCM foreground: langsung ambil pesan baru / perbarui centang biru
    _msgSub = NotificationService.onForegroundMessage.listen((msg) {
      final type = msg.data['type'];
      final cid = int.tryParse(msg.data['chat_id']?.toString() ?? '');
      if (cid != widget.chatId) return;

      if (type == 'chat') {
        _fetchNew();
      } else if (type == 'chat_read') {
        // In group chat the least-read member determines the receipt.
        _fetchNew();
      }
    });
  }

  @override
  void dispose() {
    if (NotificationService.activeChatId == widget.chatId) {
      NotificationService.activeChatId = null;
    }
    _pollTimer?.cancel();
    _msgSub?.cancel();
    _typingChanged('');
    _focus.dispose();
    _recordLimit?.cancel();
    _recordClock?.cancel();
    _recordAmplitude?.cancel();
    _recordWatch.stop();
    _recorder.dispose();
    _scrollCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  int? get _lastServerId {
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].id != null) return _messages[i].id;
    }
    return null;
  }

  int? get _firstServerId {
    for (int i = 0; i < _messages.length; i++) {
      if (_messages[i].id != null) return _messages[i].id;
    }
    return null;
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ApiService.getMessages(widget.chatId);
      if (!mounted) return;
      setState(() {
        _syncedId = page.messages.lastOrNull?.id ?? 0;
        _cursor = page.cursor;
        _typing = page.typing;
        _livePeer = page.peer ?? _livePeer;
        _presenceAvailable = true;
        _messages
          ..clear()
          ..addAll(page.messages);
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        _hasMore = page.hasMore;
        _loading = false;
      });
      _markRead();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _sortMessages() {
    _messages.sort((a, b) {
      if (a.id == null && b.id == null) {
        return a.createdAt.compareTo(b.createdAt);
      }
      if (a.id == null) return 1;
      if (b.id == null) return -1;
      return a.id!.compareTo(b.id!);
    });
  }

  Future<void> _fetchNew() async {
    if (_loading || _polling || !mounted || _error != null) return;
    _polling = true;
    try {
      final afterId = _syncedId;
      final page = await ApiService.getMessages(
        widget.chatId,
        afterId: afterId,
        since: _cursor,
      );
      if (!mounted) return;
      bool changed = _typing != page.typing || page.changes.isNotEmpty;
      if (page.peer != null) {
        changed =
            changed ||
            !_presenceAvailable ||
            _livePeer?.isOnline != page.peer!.isOnline ||
            _livePeer?.lastSeenAt != page.peer!.lastSeenAt ||
            _livePeer?.photoUrl != page.peer!.photoUrl;
        _livePeer = page.peer;
      }
      _presenceAvailable = true;
      _typing = page.typing;
      _cursor = page.cursor;
      for (final m in page.changes) {
        _replace(m);
      }
      if (page.deliveredUpTo > _deliveredUpTo || page.readUpTo > _readUpTo) {
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        changed = true;
      }
      if (page.messages.isNotEmpty) {
        _syncedId = page.messages.last.id!;
        for (final msg in page.messages) {
          final idx = _messages.indexWhere(
            (m) =>
                m.id == msg.id ||
                (msg.isMine &&
                    m.isMine &&
                    msg.clientId != null &&
                    m.clientId == msg.clientId),
          );
          if (idx >= 0) {
            _messages[idx] = msg;
          } else {
            _messages.add(msg);
          }
          if (msg.isMine) _uploads.remove(msg.clientId);
        }
        _sortMessages();
        changed = true;
        _markRead();
      }
      if (changed) setState(() {});
    } catch (e) {
      // Polling gagal → diam-diam, dicoba lagi 2 detik kemudian
      debugPrint('[CHAT] Polling error: $e');
      if (mounted && (_typing || _presenceAvailable)) {
        setState(() {
          _typing = false;
          _presenceAvailable = false;
        });
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMore) return;
    final beforeId = _firstServerId;
    if (beforeId == null) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await ApiService.getMessages(
        widget.chatId,
        beforeId: beforeId,
      );
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, page.messages);
        _hasMore = page.hasMore;
      });
    } catch (e) {
      debugPrint('[CHAT] Load older error: $e');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    // ListView terbalik: maxScrollExtent adalah bagian paling atas (pesan lama)
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 120) {
      _loadOlder();
    }
  }

  Future<void> _markRead() async {
    final lastId = _lastServerId;
    if (lastId == null) return;
    try {
      await ApiService.markChatRead(widget.chatId, lastMessageId: lastId);
    } catch (e) {
      debugPrint('[CHAT] markRead error: $e');
    }
  }

  Future<void> _sendText({String? filename, Uint8List? bytes}) async {
    if (_loading || _error != null) return;
    final body = filename ?? _textCtrl.text.trim();
    if (bytes != null &&
        (bytes.isEmpty ||
            bytes.length > 5 * 1024 * 1024 ||
            body.length > 165)) {
      throw ApiException('Maksimal 5 MB, nama file hingga 165 karakter.');
    }
    if (body.runes.length > 2000) {
      _notice(ApiException('Maksimal 2000 karakter'));
      return;
    }
    if (body.isEmpty) return;
    if (filename == null) {
      _textCtrl.clear();
      _typingChanged('');
    }

    final clientId =
        '${DateTime.now().millisecondsSinceEpoch}-${++_localCounter}';
    if (bytes != null) _uploads[clientId] = bytes;
    final temp = ChatMessage(
      filename: filename,
      replyId: _reply?.id,
      quote: _reply?.body,
      conversationId: widget.chatId,
      senderId: -1,
      senderName: FirebaseAuth.instance.currentUser?.displayName,
      senderPhotoUrl: FirebaseAuth.instance.currentUser?.photoURL,
      body: body,
      clientId: clientId,
      createdAt: DateTime.now(),
      isMine: true,
      localStatus: MessageStatus.sending,
    );

    setState(() {
      _messages.add(temp);
      _reply = null;
    });
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    await _deliverMessage(temp);
  }

  Future<void> _deliverMessage(ChatMessage temp) async {
    try {
      final sent = await ApiService.sendMessage(
        widget.chatId,
        temp.body,
        clientId: temp.clientId!,
        replyId: temp.replyId,
        filename: temp.filename,
        bytes: _uploads[temp.clientId],
      );
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere(
          (m) => m.isMine && m.clientId == temp.clientId,
        );
        _uploads.remove(temp.clientId);
        if (idx != -1 && _messages[idx].id == null) _messages[idx] = sent;
        _sortMessages();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final idx = _messages.indexWhere(
          (m) => m.isMine && m.clientId == temp.clientId,
        );
        if (idx != -1 && _messages[idx].id == null) {
          _notice(e);
          _messages[idx] = temp.copyWith(localStatus: MessageStatus.failed);
        }
      });
    }
  }

  Future<void> _retryMessage(ChatMessage msg) async {
    setState(() {
      final idx = _messages.indexWhere(
        (m) => m.isMine && m.clientId == msg.clientId,
      );
      if (idx != -1) {
        _messages[idx] = msg.copyWith(localStatus: MessageStatus.sending);
      }
    });
    await _deliverMessage(msg);
  }

  void _showMembers() {
    final future = ApiService.getChatMembers(widget.chatId);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: FutureBuilder<List<ChatUser>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Gagal memuat anggota'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final members = snapshot.data!;
            return ListView.builder(
              itemCount: members.length + 1,
              itemBuilder: (_, i) => i == 0
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Anggota grup · ${members.length}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : ListTile(
                      leading: ChatAvatar(
                        name: members[i - 1].displayName,
                        photoUrl: members[i - 1].photoUrl,
                      ),
                      title: Text(members[i - 1].displayName),
                    ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dc;
    final statusText = _typing
        ? "sedang mengetik..."
        : widget.isGroup
        ? '${widget.memberCount} anggota'
        : !_presenceAvailable
        ? 'Status tidak tersedia'
        : _livePeer != null
        ? ChatFormat.lastSeen(
            _livePeer!.lastSeenAt,
            isOnline: _livePeer!.isOnline,
          )
        : null;

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        toolbarHeight: 62,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: c.border, height: 1),
        ),
        actions: [
          IconButton(
            tooltip: 'Panggilan suara',
            icon: const Icon(Icons.call_outlined),
            onPressed: () => CallScreen.present(
              Navigator.of(context),
              chatId: widget.chatId,
              title: widget.title,
              video: false,
            ),
          ),
          IconButton(
            tooltip: 'Panggilan video',
            icon: const Icon(Icons.videocam_outlined),
            onPressed: () => CallScreen.present(
              Navigator.of(context),
              chatId: widget.chatId,
              title: widget.title,
              video: true,
            ),
          ),
          IconButton(
            tooltip: 'Cari pesan',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ChatSearch(widget.chatId)),
            ),
          ),
        ],
        titleSpacing: 0,
        title: InkWell(
          onTap: widget.isGroup ? _showMembers : null,
          child: Row(
            children: [
              if (widget.isGroup)
                CircleAvatar(
                  radius: 19,
                  backgroundColor: c.accentSoft,
                  child: Icon(Icons.group, color: c.accent),
                )
              else
                ChatAvatar(
                  name: widget.title,
                  photoUrl: _livePeer?.photoUrl,
                  radius: 19,
                  showOnlineDot: _livePeer != null,
                  isOnline:
                      _presenceAvailable && (_livePeer?.isOnline ?? false),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (statusText != null)
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color:
                              (_typing ||
                                  (_presenceAvailable &&
                                      (_livePeer?.isOnline ?? false)))
                              ? c.success
                              : c.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(child: _buildBody()),
          if (_reply != null)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 5, 12, 0),
              decoration: BoxDecoration(
                color: c.surfaceAlt,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
              ),
              child: ListTile(
                dense: true,
                leading: Icon(Icons.reply, color: c.accent),
                title: Text(
                  _reply!.isMine
                      ? 'Membalas diri sendiri'
                      : 'Membalas ${_reply!.senderName ?? widget.title}',
                ),
                subtitle: Text(
                  _reply!.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _reply = null),
                ),
              ),
            ),
          if (_typing && !_loading && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.isGroup
                      ? 'Seseorang sedang mengetik…'
                      : '${widget.title} sedang mengetik…',
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ),
            ),
          if (!_loading && _error == null) _buildInputBar(),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final c = context.dc;
    if (_loading) {
      return Center(
        child: CupertinoActivityIndicator(radius: 13, color: c.faint),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: 42, color: c.danger),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _loadInitial,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return Center(
        child: Text(
          'Belum ada pesan. Mulai obrolan!',
          style: TextStyle(color: c.muted),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: _messages.length + (_loadingOlder ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: CupertinoActivityIndicator(radius: 10, color: c.faint),
            ),
          );
        }
        // Index 0 = pesan terbaru (karena reverse: true)
        final msgIdx = _messages.length - 1 - index;
        final msg = _messages[msgIdx];
        final showDate =
            msgIdx == 0 ||
            !ChatFormat.isSameDay(
              _messages[msgIdx - 1].createdAt,
              msg.createdAt,
            );
        final status = msg.isMine
            ? msg.statusWith(deliveredUpTo: _deliveredUpTo, readUpTo: _readUpTo)
            : null;

        final bubble = MessageBubble(
          message: msg,
          showHeader: startsMessageGroup(
            msg,
            msgIdx > 0 ? _messages[msgIdx - 1] : null,
          ),
          authorName: msg.senderName ?? (msg.isMine ? 'Kamu' : widget.title),
          authorPhoto:
              msg.senderPhotoUrl ??
              (msg.isMine
                  ? FirebaseAuth.instance.currentUser?.photoURL
                  : _livePeer?.photoUrl),
          onReactionTap: msg.deleted || msg.id == null
              ? null
              : () => _actions(msg),
          status: status,
          onRetry: status == MessageStatus.failed
              ? () => _retryMessage(msg)
              : null,
        );
        return Column(
          key: ValueKey(msg.id ?? msg.clientId),
          children: [
            if (showDate) DateChip(date: msg.createdAt),
            if (msg.deleted || msg.id == null)
              bubble
            else
              Dismissible(
                key: ValueKey(msg.id),
                direction: DismissDirection.startToEnd,
                dismissThresholds: const {DismissDirection.startToEnd: 0.18},
                background: const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Icon(Icons.reply),
                  ),
                ),
                confirmDismiss: (_) async {
                  HapticFeedback.selectionClick();
                  _startReply(msg);
                  return false;
                },
                child: GestureDetector(
                  onLongPress: () => _actions(msg),
                  child: bubble,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildInputBar() {
    final c = context.dc;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        color: c.surface,
        child: _recording
            ? Row(
                children: [
                  IconButton(
                    onPressed: _busy ? null : () => _voice(cancel: true),
                    icon: Icon(Icons.delete_outline, color: c.danger),
                    tooltip: 'Batalkan',
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceAlt,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.fiber_manual_record,
                                size: 11,
                                color: c.danger,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _paused ? 'Batas 5 menit' : 'Merekam',
                                style: TextStyle(color: c.muted, fontSize: 11),
                              ),
                              const Spacer(),
                              Text(
                                voiceDuration(_recordWatch.elapsed),
                                style: TextStyle(
                                  color: c.ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          VoiceWaveform(
                            samples: List.of(_recordSamples),
                            live: true,
                            activeColor: c.danger,
                            idleColor: c.muted.withValues(alpha: .3),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _busy ? null : () => _voice(),
                    icon: Icon(Icons.send, color: c.accent),
                    tooltip: 'Kirim rekaman',
                  ),
                ],
              )
            : Row(
                children: [
                  IconButton(
                    onPressed: _busy ? null : _pick,
                    tooltip: 'Foto atau dokumen',
                    style: IconButton.styleFrom(backgroundColor: c.surfaceAlt),
                    icon: const Icon(Icons.add_rounded, size: 26),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      focusNode: _focus,
                      onChanged: _typingChanged,
                      controller: _textCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      minLines: 1,
                      maxLines: 4,
                      onSubmitted: (_) => _sendText(),
                      decoration: InputDecoration(
                        hintText: widget.isGroup
                            ? 'Pesan ${widget.title}'
                            : 'Pesan @${widget.title}',
                        filled: true,
                        fillColor: c.surfaceAlt,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _busy ? null : () => _voice(),
                    tooltip: 'Rekam pesan suara',
                    icon: const Icon(Icons.mic_none_rounded, size: 23),
                  ),
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      onPressed: _sendText,
                      style: IconButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: Colors.white,
                        shape: const CircleBorder(),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 20),
                      tooltip: 'Kirim',
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
