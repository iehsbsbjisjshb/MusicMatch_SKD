import 'dart:convert';

class ChatReplyRef {
  final String id;
  final String senderName;
  final String preview;

  const ChatReplyRef({
    required this.id,
    required this.senderName,
    required this.preview,
  });

  factory ChatReplyRef.fromJson(Map<String, dynamic> json) {
    return ChatReplyRef(
      id: json['id']?.toString() ?? '',
      senderName: json['sender_name']?.toString() ?? '',
      preview: json['preview']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender_name': senderName,
        'preview': preview,
      };
}

class ChatRichPayload {
  static const String prefix = '::mm_msg::';

  final String kind; // 'text', 'track', 'profile', 'image', 'file', 'playlist', 'action'
  final String text;
  final ChatReplyRef? replyTo;
  final Map<String, dynamic>? track;
  final Map<String, dynamic>? profile;
  final Map<String, dynamic>? attachment;
  final Map<String, dynamic>? playlist;
  final Map<String, dynamic>? action;

  const ChatRichPayload({
    this.kind = 'text',
    this.text = '',
    this.replyTo,
    this.track,
    this.profile,
    this.attachment,
    this.playlist,
    this.action,
  });

  bool get isRich => kind != 'text' || replyTo != null;

  String encode() {
    if (!isRich &&
        track == null &&
        profile == null &&
        attachment == null &&
        playlist == null &&
        action == null) {
      return text;
    }
    final map = <String, dynamic>{
      'kind': kind,
      if (text.isNotEmpty) 'text': text,
      if (replyTo != null) 'reply_to': replyTo!.toJson(),
      if (track != null) 'track': track,
      if (profile != null) 'profile': profile,
      if (attachment != null) 'attachment': attachment,
      if (playlist != null) 'playlist': playlist,
      if (action != null) 'action': action,
    };
    return '$prefix${json.encode(map)}';
  }

  static ChatRichPayload tryParse(String rawContent) {
    if (!rawContent.startsWith(prefix)) {
      return ChatRichPayload(kind: 'text', text: rawContent);
    }
    try {
      final rawJson = rawContent.substring(prefix.length);
      final decoded = json.decode(rawJson);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final replyRaw = map['reply_to'];
        return ChatRichPayload(
          kind: map['kind']?.toString() ?? 'text',
          text: map['text']?.toString() ?? '',
          replyTo: replyRaw is Map
              ? ChatReplyRef.fromJson(Map<String, dynamic>.from(replyRaw))
              : null,
          track: map['track'] is Map
              ? Map<String, dynamic>.from(map['track'] as Map)
              : null,
          profile: map['profile'] is Map
              ? Map<String, dynamic>.from(map['profile'] as Map)
              : null,
          attachment: map['attachment'] is Map
              ? Map<String, dynamic>.from(map['attachment'] as Map)
              : null,
          playlist: map['playlist'] is Map
              ? Map<String, dynamic>.from(map['playlist'] as Map)
              : null,
          action: map['action'] is Map
              ? Map<String, dynamic>.from(map['action'] as Map)
              : null,
        );
      }
    } catch (_) {}
    return ChatRichPayload(kind: 'text', text: rawContent);
  }

  static String previewLabel(String rawContent) {
    final parsed = tryParse(rawContent);
    switch (parsed.kind) {
      case 'track':
        final title = parsed.track?['title']?.toString() ?? 'Трек';
        final artist = parsed.track?['artist']?.toString() ?? '';
        return artist.isNotEmpty ? '🎵 $artist — $title' : '🎵 $title';
      case 'playlist':
        final name = parsed.playlist?['name']?.toString() ?? 'Плейлист';
        final count = parsed.playlist?['track_count']?.toString() ?? '';
        return count.isNotEmpty ? '🎶 Плейлист: $name ($count)' : '🎶 Плейлист: $name';
      case 'action':
        final label = parsed.action?['label']?.toString() ?? 'Команда';
        return '⚡ $label';
      case 'profile':
        final name = parsed.profile?['display_name']?.toString().trim();
        final uname = parsed.profile?['username']?.toString() ?? 'Анкета';
        return '👤 Анкета: ${(name != null && name.isNotEmpty) ? name : uname}';
      case 'image':
        return parsed.text.isNotEmpty ? '📷 ${parsed.text}' : '📷 Фотография';
      case 'file':
        final fname = parsed.attachment?['name']?.toString() ?? 'Документ';
        return '📄 $fname';
      default:
        final clean = parsed.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (clean.length > 90) return '${clean.substring(0, 87)}...';
        return clean;
    }
  }

  static String resolveUrl(String baseUrl, String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final cleanBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (trimmed.startsWith('/')) {
      return '$cleanBase$trimmed';
    }
    return '$cleanBase/$trimmed';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }
}
