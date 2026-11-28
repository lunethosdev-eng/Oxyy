// ============================================================================
//  Oxyy · Pantalla de descargas
// ----------------------------------------------------------------------------
//  Consume el estado reactivo de [DownloadManager] y muestra cada tarea con
//  progreso, velocidad real (MB/s), ETA, tamaño y acciones de pausa,
//  reanudación, cancelación, borrado y reproducción local.
// ============================================================================

import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../engine/downloader.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../engine/models.dart';
import '../theme/oxyy_colors.dart';
import '../widgets/liquid_button.dart';
import '../widgets/liquid_glass.dart';
import 'player_screen.dart';

// Alias locales: mantienen el cuerpo de la pantalla intacto pero heredan la
// paleta única de la app.
const Color _bg = OxyyColors.bg;
const Color _surfaceHigh = OxyyColors.surfaceHigh;
const Color _accent = OxyyColors.accent;
const Color _textPrimary = OxyyColors.textPrimary;
const Color _textSecondary = OxyyColors.textSecondary;
const Color _separator = OxyyColors.separator;

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = DownloadManager.instance;
    return CupertinoPageScaffold(
      backgroundColor: _bg,
      child: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: manager,
          builder: (context, _) {
            final tasks = manager.tasks;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _buildHeader(context, manager, tasks),
                Expanded(
                  child: tasks.isEmpty
                      ? _buildEmpty(context)
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                          itemCount: tasks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) =>
                              _DownloadTile(task: tasks[index]),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    DownloadManager manager,
    List<DownloadTask> tasks,
  ) {
    final active = manager.activeCount;
    final completed = manager.completedTasks.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'Descargas',
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  active > 0
                      ? '$active activas · $completed completadas'
                      : '$completed completadas',
                  style: const TextStyle(color: _textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Almacenamiento interno · disponible sin conexión',
                  style: TextStyle(color: _textSecondary, fontSize: 10.5),
                ),
              ],
            ),
          ),
          if (completed > 0)
            LiquidButton(
              onPressed: manager.clearCompleted,
              color: OxyyColors.surfaceHigh,
              radius: 20,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: const Text(
                'Limpiar',
                style: TextStyle(color: _textSecondary, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            LiquidGlass(
              borderRadius: BorderRadius.circular(999),
              blur: 20,
              opacity: 0.10,
              padding: const EdgeInsets.all(22),
              child: const Icon(CupertinoIcons.arrow_down_to_line,
                  color: OxyyColors.accentSoft, size: 30),
            ),
            const SizedBox(height: 18),
            const Text(
              'Sin descargas todavía',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Abre cualquier episodio, elige una fuente y pulsa el icono de '
              'descarga. Los archivos se guardan en el almacenamiento de la app.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _textSecondary, fontSize: 12.5, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final manager = DownloadManager.instance;
    final progress = task.progress;
    final isDone = task.status == DownloadStatus.completed;
    final isActive = task.status.isActive;

    return LiquidGlass(
      borderRadius: BorderRadius.circular(20),
      blur: 18,
      opacity: 0.09,
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildPoster(),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        task.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _statusChip(task.status),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${task.variant.qualityLabel} · ${task.variant.audio.label} · '
                  '${task.variant.providerName}'
                  '${task.episodeNumber == null ? '' : ' · Episodio ${task.episodeNumber}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _textSecondary, fontSize: 10.5),
                ),
                const SizedBox(height: 9),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: isDone ? 1 : progress,
                    minHeight: 5,
                    backgroundColor: _surfaceHigh,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      task.status == DownloadStatus.failed
                          ? const Color(0xFFFF453A)
                          : _accent,
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _subtitleFor(task),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: task.status == DownloadStatus.failed
                              ? const Color(0xFFFF453A)
                              : _textSecondary,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _actions(context, manager, isActive, isDone),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPoster() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 52,
        height: 70,
        color: _surfaceHigh,
        child: task.posterUrl != null && task.posterUrl!.isNotEmpty
            ? Image.network(
                task.posterUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _posterFallback(),
              )
            : _posterFallback(),
      ),
    );
  }

  Widget _posterFallback() {
    return const Center(
      child: Icon(CupertinoIcons.film, color: _textSecondary, size: 20),
    );
  }

  Widget _statusChip(DownloadStatus status) {
    Color color;
    switch (status) {
      case DownloadStatus.completed:
        color = const Color(0xFF34C759);
        break;
      case DownloadStatus.failed:
        color = const Color(0xFFFF453A);
        break;
      case DownloadStatus.paused:
        color = const Color(0xFFFF9F0A);
        break;
      case DownloadStatus.canceled:
        color = _textSecondary;
        break;
      default:
        color = _accent;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status.label,
        style: TextStyle(
            color: color, fontSize: 9, fontWeight: FontWeight.w700),
      ),
    );
  }

  String _subtitleFor(DownloadTask task) {
    if (task.status == DownloadStatus.failed) {
      return task.error ?? 'Error desconocido';
    }
    if (task.status == DownloadStatus.completed) {
      return '${task.sizeLabel} · guardado';
    }
    if (task.status == DownloadStatus.paused) {
      return '${(task.progress * 100).toStringAsFixed(1)}% · '
          '${task.sizeLabel}';
    }
    if (task.status == DownloadStatus.muxing) {
      return 'Unificando pistas… ${(task.progress * 100).toStringAsFixed(0)}%';
    }
    final parts = <String>[
      '${(task.progress * 100).toStringAsFixed(1)}%',
      task.speedLabel,
      if (task.eta != null) 'ETA ${_fmt(task.eta!)}',
      task.sizeLabel,
    ];
    return parts.join(' · ');
  }

  Widget _actions(
    BuildContext context,
    DownloadManager manager,
    bool isActive,
    bool isDone,
  ) {
    final buttons = <Widget>[];

    if (isDone) {
      buttons.add(_iconAction(
        icon: CupertinoIcons.play_fill,
        color: _accent,
        onTap: () => _openLocal(context),
      ));
    } else if (isActive) {
      buttons.add(_iconAction(
        icon: CupertinoIcons.pause_fill,
        color: _textPrimary,
        onTap: () => manager.pause(task.id),
      ));
    } else if (task.status == DownloadStatus.paused ||
        task.status == DownloadStatus.failed) {
      buttons.add(_iconAction(
        icon: CupertinoIcons.play_fill,
        color: _accent,
        onTap: () => manager.resume(task.id),
      ));
    }

    buttons.add(_iconAction(
      icon: CupertinoIcons.trash,
      color: _textSecondary,
      onTap: () => manager.remove(task.id),
    ));

    return Row(mainAxisSize: MainAxisSize.min, children: buttons);
  }

  Widget _iconAction({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        margin: const EdgeInsets.only(left: 6),
        decoration: BoxDecoration(
          color: _surfaceHigh,
          shape: BoxShape.circle,
          border: Border.all(color: _separator),
        ),
        child: Icon(icon, color: color, size: 14),
      ),
    );
  }

  Future<void> _openLocal(BuildContext context) async {
    final path = task.filePath;
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('El archivo descargado no está disponible.')),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final variant = StreamVariant(
      id: 'local_${task.id}',
      url: file.uri.toString(),
      protocol: StreamProtocol.fromUrl(path),
      providerId: 'local',
      providerName: 'Archivo local',
      qualityLabel: task.variant.qualityLabel,
      height: task.variant.height,
      width: task.variant.width,
      audio: task.variant.audio,
      audioTrackName: task.variant.audioTrackName,
      subtitles: const <SubtitleTrack>[],
      container: path.split('.').last,
    );
    final app = AppScope.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => XuperPlayerScreen(
          args: PlayerArgs(
            title: task.title,
            animeId: task.animeId,
            episodeNumber: task.episodeNumber,
            subtitle: '${task.variant.qualityLabel} · ${task.variant.audio.label}',
            posterUrl: task.posterUrl,
            variants: <StreamVariant>[variant],
            subtitles: const <SubtitleTrack>[],
            startAt: task.animeId != null && task.episodeNumber != null ? app.resumePosition(task.animeId!, task.episodeNumber!) : null,
            initialWatched: task.animeId != null && task.episodeNumber != null ? app.watchedDuration(task.animeId!, task.episodeNumber!) : Duration.zero,
            onProgress: task.animeId != null && task.episodeNumber != null ? (sessionId, position, duration, watchedDelta, completed) => app.savePlayback(
              sessionId: sessionId, anime: Anime(title: task.title), episode: task.episodeNumber!,
              animeIdOverride: task.animeId, position: position, duration: duration, watchedDelta: watchedDelta, completed: completed,
            ) : null,
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
