part of '../profile_screen.dart';

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        fontSize: 11,
        letterSpacing: 1.2,
        fontWeight: FontWeight.bold,
        color: Colors.white38,
      ),
    );
  }
}

class _DiscordVoiceMiniController extends ConsumerWidget {
  final DiscordVoiceState voice;

  const _DiscordVoiceMiniController({required this.voice});

  String _loopLabel(String mode) {
    switch (mode) {
      case 'track':
        return 'Повтор: трек';
      case 'queue':
        return 'Повтор: очередь';
      default:
        return 'Без повтора';
    }
  }

  String _nextLoopMode(String mode) {
    switch (mode) {
      case 'off':
        return 'track';
      case 'track':
        return 'queue';
      default:
        return 'off';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(discordControlBusyProvider);
    final svc = ref.read(discordServiceProvider);
    final np = voice.nowPlaying;
    final channelLabel = voice.channelName.isNotEmpty
        ? '🔊 ${voice.channelName}'
        : '🔊 Голосовой канал';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            kDiscordBlurple.withValues(alpha: 0.18),
            const Color(0xFF100E22).withValues(alpha: 0.85),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: kDiscordBlurple.withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  voice.guildName.isNotEmpty
                      ? '$channelLabel • ${voice.guildName}'
                      : channelLabel,
                  style: const TextStyle(
                    color: kDiscordBlurpleLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kDiscordBlurpleLight,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: np != null && np.thumbnailUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: np.thumbnailUrl,
                        width: 38,
                        height: 38,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _miniPlaceholder(),
                      )
                    : _miniPlaceholder(),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: np != null && np.title.isNotEmpty
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            np.artist.isNotEmpty
                                ? '${np.title} — ${np.artist}'
                                : np.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            voice.paused ? 'На паузе' : 'Сейчас играет',
                            style: TextStyle(
                              color: voice.paused
                                  ? Colors.orangeAccent
                                  : const Color(0xFF10B981),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      )
                    : const Text(
                        'Очередь пуста',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12.5,
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _DiscordMiniPill(
                icon: Icons.queue_music_rounded,
                label: 'Очередь: ${voice.queueLength}',
              ),
              _DiscordMiniPill(
                icon: Icons.volume_up_rounded,
                label: '${voice.volume}%',
              ),
              _DiscordMiniPill(
                icon: voice.loopMode == 'track'
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                label: _loopLabel(voice.loopMode),
                highlighted: voice.loopMode != 'off',
                onTap: busy
                    ? null
                    : () => svc.sendControlWithUi(
                          context,
                          ref,
                          'loop',
                          value: _nextLoopMode(voice.loopMode),
                        ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.skip_previous_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: 'Предыдущий трек',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'previous'),
                ),
                InkWell(
                  onTap: busy
                      ? null
                      : () => svc.sendControlWithUi(
                            context,
                            ref,
                            voice.paused ? 'resume' : 'pause',
                          ),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: kDiscordBlurple.withValues(alpha: busy ? 0.45 : 0.9),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      voice.paused
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.skip_next_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  tooltip: 'Следующий трек',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'skip'),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.stop_rounded,
                    color: Colors.white70,
                    size: 21,
                  ),
                  tooltip: 'Остановить',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'stop'),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.call_end_rounded,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                  tooltip: 'Выйти из голосового канала',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy
                      ? null
                      : () => svc.sendControlWithUi(context, ref, 'leave'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPlaceholder() => Container(
        width: 38,
        height: 38,
        color: kDiscordBlurple.withValues(alpha: 0.22),
        child: const Icon(
          Icons.music_note_rounded,
          color: kDiscordBlurpleLight,
          size: 20,
        ),
      );
}

class _DiscordMiniPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;
  final VoidCallback? onTap;

  const _DiscordMiniPill({
    required this.icon,
    required this.label,
    this.highlighted = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pillColor = highlighted
        ? const Color(0xFF00E5FF)
        : Colors.white70;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: (highlighted ? const Color(0xFF00E5FF) : Colors.white)
            .withValues(alpha: highlighted ? 0.14 : 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (highlighted ? const Color(0xFF00E5FF) : Colors.white)
              .withValues(alpha: highlighted ? 0.35 : 0.1),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: pillColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: pillColor,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: content,
    );
  }
}
