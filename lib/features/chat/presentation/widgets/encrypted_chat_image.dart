part of '../chat_rich_widgets.dart';

final Map<String, Uint8List> _decryptedAttachmentCache = {};
final E2EService _attachmentE2E = E2EService();

Future<Uint8List> _fetchAndDecryptAttachment(
  String fullUrl,
  String keyBase64,
) async {
  final cacheKey = '$fullUrl|$keyBase64';
  final cached = _decryptedAttachmentCache[cacheKey];
  if (cached != null) return cached;

  final resp = await Dio().get<List<int>>(
    fullUrl,
    options: Options(responseType: ResponseType.bytes),
  );
  final raw = resp.data;
  if (raw == null || raw.isEmpty) {
    throw Exception('Пустой ответ сервера');
  }
  final plain = await _attachmentE2E.decryptFileBytes(
    Uint8List.fromList(raw),
    keyBase64: keyBase64,
  );
  if (_decryptedAttachmentCache.length >= 40) {
    _decryptedAttachmentCache.remove(_decryptedAttachmentCache.keys.first);
  }
  _decryptedAttachmentCache[cacheKey] = plain;
  return plain;
}

class _EncryptedChatImage extends StatefulWidget {
  final String fullUrl;
  final String keyBase64;
  final String filename;

  const _EncryptedChatImage({
    required this.fullUrl,
    required this.keyBase64,
    required this.filename,
  });

  @override
  State<_EncryptedChatImage> createState() => _EncryptedChatImageState();
}

class _EncryptedChatImageState extends State<_EncryptedChatImage> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _future = _fetchAndDecryptAttachment(widget.fullUrl, widget.keyBase64);
  }

  @override
  void didUpdateWidget(covariant _EncryptedChatImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fullUrl != widget.fullUrl ||
        oldWidget.keyBase64 != widget.keyBase64) {
      _future = _fetchAndDecryptAttachment(widget.fullUrl, widget.keyBase64);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasData) {
          final bytes = snap.data!;
          return GestureDetector(
            onTap: () => showDialog(
              context: context,
              builder: (dCtx) => Dialog(
                backgroundColor: Colors.black87,
                insetPadding: const EdgeInsets.all(12),
                child: Stack(
                  children: [
                    InteractiveViewer(
                      child: Image.memory(bytes, fit: BoxFit.contain),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.download, color: Colors.white),
                            onPressed: () =>
                                triggerBytesDownload(bytes, widget.filename),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(dCtx),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                children: [
                  Image.memory(
                    bytes,
                    width: 220,
                    height: 180,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 220,
                      height: 80,
                      color: Colors.white10,
                      child: const Center(
                        child: Icon(Icons.broken_image, color: Colors.white38),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(
                        Icons.lock_outline,
                        size: 12,
                        color: Color(0xFF10B981),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        if (snap.hasError) {
          return Container(
            width: 220,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Center(
              child: Icon(Icons.broken_image, color: Colors.white38),
            ),
          );
        }
        return Container(
          width: 220,
          height: 140,
          decoration: BoxDecoration(
            color: Colors.white10,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }
}
