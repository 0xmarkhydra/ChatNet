import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'core/theme/soco_tokens.dart';
import 'features/story/story.dart';
import 'localization.dart';
import 'models/feed_models.dart';
import 'core/widgets/app_icon.dart';

const storyBackgrounds = <String, List<Color>>{
  'berry': [Color(0xFFB82C78), Color(0xFF702F9D)],
  'indigo': [Color(0xFF3949AB), Color(0xFF6C4DC5)],
  'teal': [Color(0xFF087F8C), Color(0xFF22A88A)],
  'sunset': [Color(0xFFF17A41), Color(0xFFD94E86)],
};
const storyBackgroundNames = <String, String>{
  'berry': 'Tím hồng',
  'indigo': 'Xanh tím',
  'teal': 'Xanh ngọc',
  'sunset': 'Cam hoàng hôn',
};

String? validateStoryMedia(String name, int? size) {
  const images = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif'};
  const videos = {'mp4', 'mov', 'm4v', 'webm'};
  final extension = name.split('.').last.toLowerCase();
  if (!images.contains(extension) && !videos.contains(extension)) {
    return 'Chỉ hỗ trợ ảnh JPG, PNG, WebP, GIF, HEIC hoặc video MP4, MOV, M4V, WebM.';
  }
  final maxMB = videos.contains(extension) ? 150 : 20;
  if (size == null || size <= 0 || size > maxMB * 1024 * 1024) {
    return 'Dung lượng tối đa cho ${videos.contains(extension) ? 'video' : 'ảnh'} là $maxMB MB.';
  }
  return null;
}

class FeedStoryCreateSheet extends StatefulWidget {
  const FeedStoryCreateSheet({
    super.key,
    required this.onCreateMedia,
    required this.onCreateText,
    this.onCreateEditedImage,
    this.onCreateMediaWithMusic,
    this.onCreateEditedImageWithMusic,
    this.textDraftStore,
    this.queuedTextPublishing = false,
  });

  final Future<bool> Function(PlatformFile file) onCreateMedia;
  final Future<bool> Function(Uint8List bytes)? onCreateEditedImage;
  final Future<bool> Function(PlatformFile file, StoryMusic music)?
  onCreateMediaWithMusic;
  final Future<bool> Function(Uint8List bytes, StoryMusic music)?
  onCreateEditedImageWithMusic;
  final Future<bool> Function(String text, String background) onCreateText;
  final StoryTextDraftStore? textDraftStore;
  final bool queuedTextPublishing;

  @override
  State<FeedStoryCreateSheet> createState() => _FeedStoryCreateSheetState();
}

class _FeedStoryCreateSheetState extends State<FeedStoryCreateSheet> {
  final textController = TextEditingController();
  bool editingText = false;
  bool busy = false;
  bool picking = false;
  bool allowPop = false;
  bool confirmingDiscard = false;
  String background = 'berry';
  String error = '';
  PlatformFile? selectedMedia;
  EditedStoryPhoto? _editedPhoto;
  StoryMusic? _music;
  bool _unconfirmedText = false;
  bool _hasSavedText = false;
  bool _checkingDraft = false;

  @override
  void initState() {
    super.initState();
    if (widget.textDraftStore != null) {
      _checkingDraft = true;
      _checkDraft();
    }
  }

  Future<void> _checkDraft() async {
    try {
      final draft = await widget.textDraftStore?.load();
      if (mounted && draft != null) {
        setState(() {
          _hasSavedText = true;
          _unconfirmedText = draft.unconfirmed;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'story.draftFailed'));
    } finally {
      if (mounted) setState(() => _checkingDraft = false);
    }
  }

  Future<void> _resumeDraft() async {
    try {
      final draft = await widget.textDraftStore?.load();
      if (!mounted || draft == null) return;
      setState(() {
        textController.text = draft.text;
        background = draft.background;
        editingText = true;
        _unconfirmedText = draft.unconfirmed;
      });
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'story.draftFailed'));
    }
  }

  Future<void> _saveTextDraft() async {
    final store = widget.textDraftStore;
    if (store == null || busy || !editingText) return;
    final draft = StoryTextDraft(
      text: textController.text,
      background: background,
      unconfirmed: _unconfirmedText,
    );
    if (!draft.valid) return;
    setState(() => busy = true);
    try {
      await store.save(draft);
      if (!mounted) return;
      setState(() => allowPop = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'story.draftFailed'));
    } finally {
      if (mounted && !allowPop) setState(() => busy = false);
    }
  }

  Future<void> _discardTextDraft() async {
    final store = widget.textDraftStore;
    if (store == null) return;
    try {
      await store.clear();
      if (mounted) {
        setState(() {
          _hasSavedText = false;
          _unconfirmedText = false;
          textController.clear();
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'story.draftFailed'));
    }
  }

  Future<void> _chooseMusic() async {
    if (busy || picking || selectedMedia == null) return;
    await videoController?.pause();
    if (!mounted) return;
    final result = await Navigator.of(context).push<StoryMusic>(
      MaterialPageRoute(builder: (_) => const StoryMusicPickerScreen()),
    );
    if (mounted && result != null) setState(() => _music = result);
  }

  bool get _canEditPhoto =>
      widget.onCreateEditedImage != null &&
      selectedMedia != null &&
      !{
        'mp4',
        'mov',
        'm4v',
        'webm',
        'gif',
      }.contains(selectedMedia!.name.split('.').last.toLowerCase());

  Future<void> _editPhoto() async {
    final file = selectedMedia;
    if (file == null || busy || picking || !_canEditPhoto) return;
    setState(() => picking = true);
    try {
      final bytes = await file.readAsBytes();
      if (!mounted || selectedMedia != file) return;
      final result = await Navigator.of(context).push<EditedStoryPhoto>(
        MaterialPageRoute(
          builder: (_) => StoryPhotoEditorScreen(
            original: bytes,
            initialLayers: _editedPhoto?.layers ?? const [],
            initialStrokes: _editedPhoto?.strokes ?? const [],
            initialFilter: _editedPhoto?.filter ?? StoryPhotoFilter.none,
          ),
        ),
      );
      if (mounted && selectedMedia == file && result != null) {
        setState(() {
          _editedPhoto = result;
          error = '';
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'story.exportFailed'));
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  int? selectedSize;
  Future<Uint8List>? previewImageBytes;
  VideoPlayerController? videoController;
  Future<void>? initializingVideo;

  @override
  void dispose() {
    videoController?.dispose();
    textController.dispose();
    super.dispose();
  }

  Future<void> _chooseMedia() async {
    if (busy || picking) return;
    setState(() => picking = true);
    try {
      final file = await FilePicker.pickFile(type: FileType.media);
      if (!mounted || file == null) return;
      int? size;
      try {
        size = file.lengthSync();
      } catch (_) {
        // Some file picker backends only support asynchronous size lookup.
      }
      size ??= await file.length();
      if (!mounted) return;
      final issue = validateStoryMedia(file.name, size);
      if (issue != null) {
        setState(() => error = issue);
        return;
      }
      final previous = videoController;
      final ext = file.name.split('.').last.toLowerCase();
      final isVideo = {'mp4', 'mov', 'm4v', 'webm'}.contains(ext);
      final path = file.path;
      final video = isVideo && path != null
          ? (kIsWeb
                ? VideoPlayerController.networkUrl(Uri.parse(path))
                : VideoPlayerController.file(File(path)))
          : null;
      setState(() {
        selectedMedia = file;
        _editedPhoto = null;
        _music = null;
        selectedSize = size;
        previewImageBytes = !isVideo && (kIsWeb || path == null)
            ? file.readAsBytes()
            : null;
        videoController = video;
        initializingVideo = video?.initialize();
        error = '';
      });
      await previous?.dispose();
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Không thể đọc tệp. Hãy chọn lại ảnh hoặc video.',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void _backToChoice() {
    if (busy || picking) return;
    FocusScope.of(context).unfocus();
    videoController?.dispose();
    setState(() {
      editingText = false;
      selectedMedia = null;
      _editedPhoto = null;
      _music = null;
      selectedSize = null;
      previewImageBytes = null;
      videoController = null;
      initializingVideo = null;
      error = '';
    });
  }

  Widget _mediaPreview(PlatformFile file) {
    final extension = file.name.split('.').last.toLowerCase();
    final isVideo = {'mp4', 'mov', 'm4v', 'webm'}.contains(extension);
    final controller = videoController;
    final Widget content;
    if (_editedPhoto != null) {
      content = Image.memory(_editedPhoto!.bytes, fit: BoxFit.contain);
    } else if (!isVideo) {
      content = !kIsWeb && file.path != null
          ? Image.file(
              File(file.path!),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white,
                size: 64,
              ),
            )
          : FutureBuilder<Uint8List>(
              future: previewImageBytes,
              builder: (context, snapshot) {
                if (snapshot.hasData) {
                  return Image.memory(
                    snapshot.data!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white,
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Text(
                      'Không thể xem trước ảnh này.',
                      style: TextStyle(color: Colors.white),
                    ),
                  );
                }
                return const Center(child: CircularProgressIndicator());
              },
            );
    } else if (controller == null) {
      content = const Center(
        child: Text(
          'Không thể xem trước video trên thiết bị này.',
          style: TextStyle(color: Colors.white),
        ),
      );
    } else {
      content = FutureBuilder<void>(
        future: initializingVideo,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !controller.value.isInitialized) {
            return const Center(
              child: Text(
                'Không thể xem trước video này.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          return Stack(
            alignment: Alignment.center,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio,
                  child: VideoPlayer(controller),
                ),
              ),
              IconButton.filledTonal(
                tooltip: controller.value.isPlaying ? 'Tạm dừng' : 'Phát video',
                onPressed: () {
                  controller.value.isPlaying
                      ? controller.pause()
                      : controller.play();
                  setState(() {});
                },
                icon: Icon(
                  controller.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ],
          );
        },
      );
    }
    return ClipRRect(
      key: const ValueKey('story-media-preview'),
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: Colors.black87,
        child: SizedBox.expand(child: content),
      ),
    );
  }

  Future<void> _submit({bool media = false}) async {
    if (busy || picking) return;
    final text = textController.text.trim();
    if (!media &&
        (text.isEmpty || text.runes.length > 200 || _unconfirmedText)) {
      return;
    }
    if (media && selectedMedia == null) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (!media && widget.textDraftStore != null) {
        await widget.textDraftStore!.save(
          StoryTextDraft(text: text, background: background, unconfirmed: true),
        );
        if (!mounted) return;
        setState(() {
          _unconfirmedText = true;
          _hasSavedText = true;
        });
      }
      final music = _music;
      final ok = media && music != null
          ? (_editedPhoto != null
                ? await widget.onCreateEditedImageWithMusic!(
                    _editedPhoto!.bytes,
                    music,
                  )
                : await widget.onCreateMediaWithMusic!(selectedMedia!, music))
          : media
          ? (_editedPhoto != null && widget.onCreateEditedImage != null
                ? await widget.onCreateEditedImage!(_editedPhoto!.bytes)
                : await widget.onCreateMedia(selectedMedia!))
          : await widget.onCreateText(text, background);
      if (!mounted) return;
      if (ok) {
        if (!media && !widget.queuedTextPublishing) {
          try {
            await widget.textDraftStore?.clear();
          } catch (_) {
            /* conservative: preserve unconfirmed marker */
          }
        }
        if (!mounted) return;
        setState(() => allowPop = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).pop();
        });
      } else {
        setState(() => error = 'Chưa đăng được Story. Bản nháp vẫn được giữ.');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Không thể đăng Story. Thử lại sau.');
    } finally {
      if (mounted && !allowPop) setState(() => busy = false);
    }
  }

  bool get hasDraft =>
      textController.text.trim().isNotEmpty || selectedMedia != null;

  Future<void> _exit() async {
    if (busy || picking || confirmingDiscard || allowPop) return;
    if (editingText || selectedMedia != null) {
      if (selectedMedia != null &&
          !await _confirmDiscard('Bỏ ảnh hoặc video đã chọn?')) {
        return;
      }
      if (!mounted) return;
      _backToChoice();
      return;
    }
    await _close();
  }

  Future<bool> _confirmDiscard(String title) async {
    if (confirmingDiscard) return false;
    confirmingDiscard = true;
    try {
      return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: const Text('Nội dung chưa đăng sẽ bị mất.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Tiếp tục chỉnh sửa'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Bỏ bản nháp'),
                ),
              ],
            ),
          ) ==
          true;
    } finally {
      confirmingDiscard = false;
    }
  }

  Future<void> _close() async {
    if (busy || picking || confirmingDiscard || allowPop) return;
    if (hasDraft && !await _confirmDiscard('Bỏ bản nháp?')) return;
    if (!mounted) return;
    setState(() => allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Widget _header(bool editing) => Row(
    children: [
      IconButton(
        key: const ValueKey('story-back-to-choice'),
        tooltip: editing ? 'Quay lại chọn loại tin' : 'Đóng',
        onPressed: busy || picking ? null : _exit,
        icon: AppIcon(
          editing ? LucideIcons.arrowLeft : LucideIcons.x,
          size: 24,
        ),
      ),
      Expanded(
        child: Text(
          editingText
              ? 'Tin văn bản'
              : selectedMedia != null
              ? 'Xem trước'
              : 'Tạo tin',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: SocoTokens.section,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      if (editing)
        IconButton(
          tooltip: 'Đóng',
          onPressed: busy || picking ? null : _close,
          icon: const AppIcon(LucideIcons.x, size: 24),
        )
      else
        const SizedBox(width: 48),
    ],
  );

  Widget _choices() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      if (_hasSavedText)
        TextButton.icon(
          onPressed: busy || picking ? null : _resumeDraft,
          icon: const AppIcon(LucideIcons.fileText),
          label: Text(tr(context, 'story.resumeDraft')),
        ),
      Row(
        children: [
          Expanded(
            child: _storyChoice(
              key: const ValueKey('story-media-choice'),
              title: 'Ảnh / video',
              icon: LucideIcons.images,
              colors: storyBackgrounds['indigo']!,
              onTap: busy || picking ? null : _chooseMedia,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _storyChoice(
              key: const ValueKey('story-text-choice'),
              title: 'Văn bản',
              icon: LucideIcons.type,
              colors: storyBackgrounds['berry']!,
              onTap: busy || picking || _checkingDraft
                  ? null
                  : _hasSavedText
                  ? _resumeDraft
                  : () => setState(() {
                      editingText = true;
                      error = '';
                    }),
            ),
          ),
        ],
      ),
      const SizedBox(height: 24),
      Text(
        'Ảnh và video',
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const AppIcon(LucideIcons.folderOpen, size: 24),
        title: const Text('Chọn từ thiết bị'),
        subtitle: const Text('Chọn một ảnh hoặc video để tạo tin'),
        trailing: const AppIcon(LucideIcons.chevronRight),
        onTap: busy || picking ? null : _chooseMedia,
      ),
      if (picking) const Center(child: CircularProgressIndicator()),
    ],
  );

  Widget _textCanvas() => Container(
    key: const ValueKey('story-text-preview'),
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: storyBackgrounds[background]!),
      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
    ),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(24),
    child: TextField(
      key: const ValueKey('story-text-input'),
      controller: textController,
      enabled: !busy,
      maxLines: null,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white,
        fontSize: SocoTokens.display,
        fontWeight: FontWeight.w700,
      ),
      cursorColor: Colors.white,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        hintText: 'Chạm để nhập văn bản',
        hintStyle: TextStyle(color: Colors.white70),
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
      ),
    ),
  );

  Widget _palette() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final entry in storyBackgrounds.entries)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Semantics(
            selected: background == entry.key,
            button: true,
            label: storyBackgroundNames[entry.key]!,
            child: InkWell(
              key: ValueKey('story-color-${entry.key}'),
              onTap: busy ? null : () => setState(() => background = entry.key),
              borderRadius: BorderRadius.circular(24),
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: AnimatedContainer(
                    duration: SocoTokens.motionFast,
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: entry.value),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: background == entry.key
                            ? Theme.of(context).colorScheme.onSurface
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: background == entry.key
                        ? const AppIcon(
                            LucideIcons.check,
                            color: Colors.white,
                            size: 18,
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _editor() {
    final length = textController.text.trim().runes.length;
    final media = !editingText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: media ? _mediaPreview(selectedMedia!) : _textCanvas(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (!media) ...[
          _palette(),
          if (_unconfirmedText) Text(tr(context, 'story.unconfirmed')),
          if (widget.textDraftStore != null)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  onPressed: busy || textController.text.trim().isEmpty
                      ? null
                      : _saveTextDraft,
                  child: Text(tr(context, 'story.saveDraft')),
                ),
                if (_unconfirmedText)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            if (await _confirmDiscard(
                                  tr(context, 'story.unconfirmed'),
                                ) &&
                                mounted) {
                              await _discardTextDraft();
                            }
                          },
                    child: Text(tr(context, 'story.discardDraft')),
                  ),
              ],
            ),
          Text(
            '$length / 200 ký tự',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: SocoTokens.caption,
              color: length > 200
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ] else ...[
          if (widget.onCreateMediaWithMusic != null &&
              widget.onCreateEditedImageWithMusic != null)
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: busy || picking ? null : _chooseMusic,
                    icon: const AppIcon(LucideIcons.music2),
                    label: Text(
                      _music?.title ?? tr(context, 'story.music'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (_music != null)
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: busy || picking
                        ? null
                        : () => setState(() => _music = null),
                    icon: const AppIcon(LucideIcons.x),
                  ),
              ],
            ),
          if (_canEditPhoto)
            TextButton.icon(
              onPressed: busy || picking ? null : _editPhoto,
              icon: const AppIcon(LucideIcons.pencil),
              label: Text(tr(context, 'story.editPhoto')),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  selectedMedia!.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: busy || picking ? null : _chooseMedia,
                child: const Text('Chọn lại'),
              ),
            ],
          ),
          Text(
            '${((selectedSize ?? 0) / (1024 * 1024)).toStringAsFixed(1)} MB',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Tin hiển thị trong 24 giờ',
                style: TextStyle(fontSize: SocoTokens.caption),
              ),
            ),
            FilledButton.icon(
              key: ValueKey(
                media ? 'story-media-publish' : 'story-text-publish',
              ),
              onPressed:
                  busy ||
                      picking ||
                      (!media &&
                          (length == 0 || length > 200 || _unconfirmedText))
                  ? null
                  : () => _submit(media: media),
              icon: busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const AppIcon(LucideIcons.sendHorizontal),
              label: Text(busy ? 'Đang đăng...' : 'Chia sẻ tin'),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = editingText || selectedMedia != null;
    return PopScope(
      canPop: allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exit();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: SafeArea(
          child: Column(
            children: [
              _header(editing),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space3,
                  ),
                  child: editing
                      ? _editor()
                      : ListView(
                          children: [
                            _choices(),
                            if (error.isNotEmpty)
                              Text(
                                error,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _storyChoice({
    required Key key,
    required String title,
    required IconData icon,
    required List<Color> colors,
    required VoidCallback? onTap,
  }) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: key,
      onTap: onTap,
      child: Ink(
        height: 142,
        decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              backgroundColor: Colors.white,
              child: AppIcon(icon, color: Colors.black87, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: SocoTokens.body,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}