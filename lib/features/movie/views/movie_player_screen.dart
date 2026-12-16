import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:masti_adda_app/constants/app_colors.dart';
import 'package:masti_adda_app/core/services/app_download_service.dart';
import 'package:masti_adda_app/features/micro_drama/controllers/continue_watching_controller.dart';
import 'package:masti_adda_app/features/movie/controllers/movie_controller.dart';
import 'package:masti_adda_app/features/profile/controllers/subscription_status_controller.dart';
import 'package:masti_adda_app/features/web_series/controllers/episode_controller.dart';
import 'package:masti_adda_app/features/web_series/datasource/series_datasource.dart';
import 'package:masti_adda_app/shared/widgets/app_back_button.dart';
import 'package:masti_adda_app/utils/helpers.dart';
import 'package:masti_adda_app/utils/text_style.dart';
import 'package:video_player/video_player.dart';

import '../../../constants/enums.dart';
import '../../web_series/model/episode_response.dart';

class MoviePlayerScreen extends StatefulWidget {
  const MoviePlayerScreen({
    super.key,
    this.episodeId,
    this.videoUrl,
    this.title,
    this.contentId,
    this.contentType = 'movie', // "movie" or "series"
    this.initialPositionSeconds,
  });

  final String? episodeId;
  final String? videoUrl;
  final String? title;
  final String? contentId; // movie._id or series._id for progress tracking
  final String contentType;
  final int? initialPositionSeconds;

  @override
  State<MoviePlayerScreen> createState() => _MoviePlayerScreenState();
}

class _MoviePlayerScreenState extends State<MoviePlayerScreen> {
  VideoPlayerController? _videoController;
  bool _isInitialized = false;
  bool _isPlaying = false;
  bool _isMuted = false;
  bool _showControls = true;
  bool _isFullscreen = true;
  BoxFit _videoFit = BoxFit.fill; // Defaults to fill so video stretches to fill entire screen without black side bars or cropping
  String? _fitToastMessage;
  Timer? _fitToastTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  String _selectedQuality = 'Auto';
  final Map<String, String> _qualityUrls = {};
  bool _isLoading = true;
  String? _errorMessage;
  EpisodeController? _episodeController;
  Worker? _statusWorker;
  Timer? _progressTimer; // fires every 15 s to save progress
  Timer? _hideControlsTimer;
  ContinueWatchingController? _cwController;
  String? currentEpisodeId;
  String? _currentTitle;

  @override
  void initState() {
    super.initState();
    currentEpisodeId = widget.episodeId;
    _currentTitle = widget.title;

    // Default to fullscreen landscape mode on playback start
    _isFullscreen = true;
    _lockLandscape();

    // Init CW controller if available
    _cwController = Get.isRegistered<ContinueWatchingController>()
        ? Get.find<ContinueWatchingController>()
        : null;

    if (_episodeController == null) {
      _episodeController = Get.isRegistered<EpisodeController>()
          ? Get.find<EpisodeController>()
          : Get.put(EpisodeController());
    }

    ever(_episodeController!.allEpisode, (_) {
      if (mounted) setState(() {});
    });

    if (widget.contentId != null && widget.contentId!.isNotEmpty) {
      _episodeController!.fetchAllEpisodes(widget.contentId!);
    }

    // Check if downloaded locally for offline playback first
    final targetId = widget.episodeId ?? widget.contentId;
    String? localPath;
    if (targetId != null && targetId.isNotEmpty && Get.isRegistered<AppDownloadService>()) {
      localPath = AppDownloadService.to.getLocalFilePath(targetId);
    }

    if (localPath != null && File(localPath).existsSync()) {
      _qualityUrls['Offline'] = localPath;
      _selectedQuality = 'Offline';
      _initializePlayer(localPath);
    } else if (widget.videoUrl != null && widget.videoUrl!.isNotEmpty) {
      final rawUrl = widget.videoUrl!.trim();
      final isLocal = isLocalFilePath(rawUrl);
      final playUrl = isLocal ? rawUrl : formatMediaUrl(rawUrl);
      _qualityUrls[isLocal ? 'Offline' : 'Auto'] = playUrl;
      _selectedQuality = isLocal ? 'Offline' : 'Auto';
      _initializePlayer(playUrl);
    } else if (widget.episodeId != null && widget.episodeId!.isNotEmpty) {
      String? localEpPath;
      if (Get.isRegistered<AppDownloadService>()) {
        localEpPath = AppDownloadService.to.getLocalFilePath(widget.episodeId!);
      }
      if (localEpPath != null && File(localEpPath).existsSync()) {
        _qualityUrls['Offline'] = localEpPath;
        _selectedQuality = 'Offline';
        _initializePlayer(localEpPath);
        return;
      }

      if (_episodeController == null) {
        _episodeController = Get.isRegistered<EpisodeController>()
            ? Get.find<EpisodeController>()
            : Get.put(EpisodeController());
      }

      _statusWorker = ever(_episodeController!.detailEpisodeStatus, (
        Status status,
      ) {
        if (status == Status.success &&
            _episodeController!.episodeDetail.value != null) {
          final episodeDetailVal = _episodeController!.episodeDetail.value!;
          final seriesId = episodeDetailVal.episode.seriesId;
          if (seriesId.isNotEmpty && (_episodeController!.allEpisode.value?.episodes.isEmpty ?? true)) {
            _episodeController!.fetchAllEpisodes(seriesId);
          }

          if (episodeDetailVal.episode.isPremium) {
            final subController =
                Get.isRegistered<SubscriptionStatusController>()
                ? Get.find<SubscriptionStatusController>()
                : Get.put(SubscriptionStatusController());
            if (!subController.isPremiumUser.value) {
              if (mounted) {
                setState(() {
                  _isLoading = false;
                  _errorMessage = 'Premium subscription required';
                });
                showPremiumPrompt(
                  context,
                  title: episodeDetailVal.episode.title,
                );
              }
              return;
            }
          }
          final epId = episodeDetailVal.episode.id;
          String? localEp;
          if (Get.isRegistered<AppDownloadService>()) {
            localEp = AppDownloadService.to.getLocalFilePath(epId);
          }
          final isOffline = localEp != null && File(localEp).existsSync();
          final videoUrl = isOffline
              ? localEp
              : formatMediaUrl(episodeDetailVal.episode.videoUrl);

          if (videoUrl.isNotEmpty) {
            _qualityUrls[isOffline ? 'Offline' : 'Auto'] = videoUrl;
            _selectedQuality = isOffline ? 'Offline' : 'Auto';
            _initializePlayer(videoUrl);
          } else {
            if (mounted) {
              setState(() {
                _isLoading = false;
                _errorMessage = 'No video URL available';
              });
            }
          }
        } else if (status == Status.error) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMessage = 'Failed to load episode details';
            });
          }
          Get.snackbar(
            "Error",
            "Failed to load episode details",
            backgroundColor: Colors.red,
            colorText: Colors.white,
          );
        }
      });

      _episodeController!.fetchEpisodeDetail(widget.episodeId!);
    } else if (widget.contentId != null && widget.contentId!.isNotEmpty) {
      String? localMovie;
      if (Get.isRegistered<AppDownloadService>()) {
        localMovie = AppDownloadService.to.getLocalFilePath(widget.contentId!);
      }
      if (localMovie != null && File(localMovie).existsSync()) {
        _qualityUrls['Offline'] = localMovie;
        _selectedQuality = 'Offline';
        _initializePlayer(localMovie);
        return;
      }

      // ContentId given without videoUrl (e.g. from Continue Watching movie item)
      final movieController = Get.isRegistered<MovieController>()
          ? Get.find<MovieController>()
          : Get.put(MovieController());

      _statusWorker = ever(movieController.movieDetailStatus, (Status status) {
        if (status == Status.success &&
            movieController.movieDetail.value != null) {
          final movie = movieController.movieDetail.value!;
          final movieId = movie.id;
          String? localMov;
          if (Get.isRegistered<AppDownloadService>()) {
            localMov = AppDownloadService.to.getLocalFilePath(movieId);
          }
          final isOffline = localMov != null && File(localMov).existsSync();
          final videoUrl = isOffline
              ? localMov
              : formatMediaUrl(movie.videoUrl);

          if (videoUrl.isNotEmpty) {
            _qualityUrls[isOffline ? 'Offline' : 'Auto'] = videoUrl;
            _selectedQuality = isOffline ? 'Offline' : 'Auto';
            _initializePlayer(videoUrl);
          } else {
            if (mounted) {
              setState(() {
                _isLoading = false;
                _errorMessage = 'No video URL available for this movie';
              });
            }
          }
        } else if (status == Status.error) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMessage = 'Failed to load movie details';
            });
          }
        }
      });

      movieController.fetchMovieDetail(widget.contentId!);
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'No video URL or episode ID provided';
        });
      }
    }
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _progressTimer?.cancel();
    _fitToastTimer?.cancel();
    // Save final progress on exit
    _saveProgress();
    _statusWorker?.dispose();
    _videoController?.dispose();
    _restorePortrait();
    super.dispose();
  }

  void _lockPortrait() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: SystemUiOverlay.values,
    );
  }

  void _lockLandscape() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _restorePortrait() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: SystemUiOverlay.values,
    );
  }

  Future<void> _handleBack() async {
    _restorePortrait();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _toggleFullscreen() {
    setState(() => _isFullscreen = !_isFullscreen);
    if (_isFullscreen) {
      _lockLandscape();
    } else {
      _lockPortrait();
    }
  }

  void _toggleVideoFit() {
    setState(() {
      if (_videoFit == BoxFit.fill) {
        _videoFit = BoxFit.cover;
        _fitToastMessage = 'Zoom to Fill (Crop)';
      } else if (_videoFit == BoxFit.cover) {
        _videoFit = BoxFit.contain;
        _fitToastMessage = 'Original (16:9)';
      } else {
        _videoFit = BoxFit.fill;
        _fitToastMessage = 'Full Screen (Fill)';
      }
    });

    _fitToastTimer?.cancel();
    _fitToastTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() {
          _fitToastMessage = null;
        });
      }
    });
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _isPlaying) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
      if (_showControls && _isPlaying) {
        _startHideControlsTimer();
      } else {
        _hideControlsTimer?.cancel();
      }
    });
  }

  void _togglePlay() {
    if (_videoController == null || !_videoController!.value.isInitialized) {
      return;
    }
    setState(() {
      if (_videoController!.value.isPlaying) {
        _videoController!.pause();
        _isPlaying = false;
        _hideControlsTimer?.cancel();
        _progressTimer?.cancel();
        _saveProgress();
      } else {
        _videoController!.play();
        _isPlaying = true;
        _startHideControlsTimer();
        _startProgressTimer();
      }
    });
  }

  void _toggleMute() {
    if (_videoController == null) return;
    setState(() {
      _isMuted = !_isMuted;
      _videoController!.setVolume(_isMuted ? 0 : 1);
    });
  }

  void _rewind() {
    if (_videoController == null) return;
    final newPosition = _position - const Duration(seconds: 10);
    _videoController!.seekTo(newPosition);
    if (_isPlaying) _startHideControlsTimer();
  }

  void _forward() {
    if (_videoController == null) return;
    final newPosition = _position + const Duration(seconds: 10);
    _videoController!.seekTo(newPosition);
    if (_isPlaying) _startHideControlsTimer();
  }

  void _seekTo(double value) {
    if (_videoController == null) return;
    final position = Duration(milliseconds: value.toInt());
    _videoController!.seekTo(position);
    if (_isPlaying) _startHideControlsTimer();
  }

  // ── Progress saving helpers ──────────────────────────────────────────────

  void _startProgressTimer() {
    _progressTimer?.cancel();
    // Save once at start, then periodic
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted && _isInitialized) {
        _saveProgress();
      }
    });
    _progressTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      _saveProgress();
    });
  }

  void _saveProgress() {
    if (_cwController == null) return;
    if (_videoController == null || !_videoController!.value.isInitialized) {
      return;
    }
    final contentId = widget.contentId;
    if (contentId == null || contentId.isEmpty) return;

    final pos = _videoController!.value.position;
    final dur = _videoController!.value.duration;
    if (dur.inSeconds <= 0) return;

    final episodeId = widget.episodeId; // non-null for series episodes
    _cwController!.saveProgress(
      contentId: contentId,
      contentType: widget.contentType,
      progressSeconds: pos.inSeconds,
      durationSeconds: dur.inSeconds,
      episodeId: episodeId,
    );
  }

  // ── ─────────────────────────────────────────────────────────────────────

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String _getFullUrl(String videoUrl) {
    if (isLocalFilePath(videoUrl)) return videoUrl;
    return formatMediaUrl(videoUrl);
  }

  Future<void> _initializePlayer(String videoUrl) async {
    try {
      final isLocal = isLocalFilePath(videoUrl);
      String streamUrl = videoUrl;
      if (!isLocal) {
        streamUrl = await resolveVideoUrl(videoUrl);
      }

      if (streamUrl.contains('playlist.m3u8')) {
        final baseUrl = streamUrl.replaceAll('/playlist.m3u8', '');
        _qualityUrls['Auto'] = streamUrl;
        _qualityUrls['1080p'] = '$baseUrl/1080p/video.m3u8';
        _qualityUrls['720p'] = '$baseUrl/720p/video.m3u8';
        _qualityUrls['480p'] = '$baseUrl/480p/video.m3u8';
        _qualityUrls['360p'] = '$baseUrl/360p/video.m3u8';
      }

      if (isLocal) {
        final cleanPath = streamUrl.startsWith('file://')
            ? streamUrl.replaceFirst('file://', '')
            : streamUrl;
        final file = File(cleanPath);
        if (file.existsSync()) {
          _videoController = VideoPlayerController.file(file);
        } else {
          debugPrint('❌ Local video file not found: $cleanPath');
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMessage = 'Downloaded video file not found on device.';
            });
          }
          return;
        }
      } else {
        final fullUrl = _getFullUrl(streamUrl);
        _videoController = VideoPlayerController.networkUrl(
          Uri.parse(fullUrl),
          httpHeaders: getVideoPlayerHeaders(fullUrl),
        );
      }

      _videoController!
        .initialize()
            .then((_) {
              if (mounted) {
                setState(() {
                  _isInitialized = true;
                  _isLoading = false;
                  _duration = _videoController!.value.duration;
                });
                _videoController!.addListener(() {
                  if (mounted) {
                    setState(() {
                      _position = _videoController!.value.position;
                      _duration = _videoController!.value.duration;
                      _isPlaying = _videoController!.value.isPlaying;
                    });
                  }
                });

                // Resume from initial position if provided
                if (widget.initialPositionSeconds != null &&
                    widget.initialPositionSeconds! > 0) {
                  final startPos = Duration(
                    seconds: widget.initialPositionSeconds!,
                  );
                  if (startPos < _videoController!.value.duration) {
                    _videoController!.seekTo(startPos);
                  }
                }

                _videoController!.play();
                _isPlaying = true;
                _startHideControlsTimer();
                _startProgressTimer();
              }
            })
            .catchError((e) {
              if (mounted) {
                setState(() {
                  _isLoading = false;
                  _errorMessage = 'Failed to load video: ${e.toString()}';
                });
              }
              debugPrint('❌ Error initializing video: $e');
            });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Error: ${e.toString()}';
        });
      }
      debugPrint('❌ Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final title =
        _currentTitle ??
        widget.title ??
        args?['title'] as String? ??
        (_episodeController?.episodeDetail.value?.episode.title) ??
        'Masti Adda Player';

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        _restorePortrait();
      },
      child: Scaffold(
        backgroundColor: AppColors.black,
        body: OrientationBuilder(
          builder: (context, orientation) {
            final isLandscape = orientation == Orientation.landscape;
            return SafeArea(
              top: !isLandscape,
              bottom: !isLandscape,
              left: false,
              right: false,
              child: isLandscape
                  ? SizedBox.expand(
                      child: _PlayerSurface(
                        title: title,
                        showOverlayHeader: true,
                        onBack: _handleBack,
                        onToggleFullscreen: _toggleFullscreen,
                        isFullscreen: true,
                        videoFit: _videoFit,
                        onToggleVideoFit: _toggleVideoFit,
                        fitToastMessage: _fitToastMessage,
                        isInitialized: _isInitialized,
                        isLoading: _isLoading,
                        errorMessage: _errorMessage,
                        videoController: _videoController,
                        showControls: _showControls,
                        isPlaying: _isPlaying,
                        isMuted: _isMuted,
                        position: _position,
                        duration: _duration,
                        selectedQuality: _selectedQuality,
                        qualityUrls: _qualityUrls,
                        toggleControls: _toggleControls,
                        togglePlay: _togglePlay,
                        toggleMute: _toggleMute,
                        rewind: _rewind,
                        forward: _forward,
                        seekTo: _seekTo,
                        formatDuration: _formatDuration,
                        changeQuality: _changeQuality,
                        hasNextEpisode: _hasNextEpisode,
                        onNext: _playNextEpisode,
                      ),
                    )
                  : Column(
                      children: [
                        _TopBar(title: title, onBack: _handleBack),
                        Expanded(
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: _PlayerSurface(
                                title: title,
                                showOverlayHeader: false,
                                onBack: _handleBack,
                                onToggleFullscreen: _toggleFullscreen,
                                isFullscreen: false,
                                videoFit: _videoFit,
                                onToggleVideoFit: _toggleVideoFit,
                                fitToastMessage: _fitToastMessage,
                                isInitialized: _isInitialized,
                                isLoading: _isLoading,
                                errorMessage: _errorMessage,
                                videoController: _videoController,
                                showControls: _showControls,
                                isPlaying: _isPlaying,
                                isMuted: _isMuted,
                                position: _position,
                                duration: _duration,
                                selectedQuality: _selectedQuality,
                                qualityUrls: _qualityUrls,
                                toggleControls: _toggleControls,
                                togglePlay: _togglePlay,
                                toggleMute: _toggleMute,
                                rewind: _rewind,
                                forward: _forward,
                                seekTo: _seekTo,
                                formatDuration: _formatDuration,
                                changeQuality: _changeQuality,
                                hasNextEpisode: _hasNextEpisode,
                                onNext: _playNextEpisode,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  List<Episode> get _episodes {
    if (_episodeController == null) return [];
    final allEp = _episodeController!.allEpisode.value?.episodes;
    if (allEp == null || allEp.isEmpty) return [];
    final sorted = List<Episode>.from(allEp)
      ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
    return sorted;
  }

  bool get _hasNextEpisode {
    final list = _episodes;
    if (list.isEmpty) return false;
    final currentId = currentEpisodeId ?? widget.episodeId;
    if (currentId == null) return false;
    final index = list.indexWhere((e) => e.id == currentId);
    return index >= 0 && index < list.length - 1;
  }

  void _playNextEpisode() async {
    final list = _episodes;
    if (list.isEmpty) return;
    final currentId = currentEpisodeId ?? widget.episodeId;
    if (currentId == null) return;
    final index = list.indexWhere((e) => e.id == currentId);
    if (index >= 0 && index < list.length - 1) {
      final nextEp = list[index + 1];
      final isPrem = nextEp.isPremium || nextEp.isLocked;
      if (isPrem) {
        final playable = await checkPlayable(
          context,
          isPremium: true,
          title: nextEp.title.isNotEmpty ? nextEp.title : 'Episode ${nextEp.episodeNumber}',
        );
        if (!playable) return;
      }
      _loadAndPlayEpisode(
        nextEp.id,
        nextEp.title.isNotEmpty ? nextEp.title : 'Episode ${nextEp.episodeNumber}',
      );
    }
  }

  Future<void> _loadAndPlayEpisode(String episodeId, String newTitle) async {
    _progressTimer?.cancel();
    _videoController?.dispose();
    _videoController = null;

    if (mounted) {
      setState(() {
        currentEpisodeId = episodeId;
        _currentTitle = newTitle;
        _isLoading = true;
        _errorMessage = null;
        _isInitialized = false;
        _isPlaying = false;
        _position = Duration.zero;
        _duration = Duration.zero;
        _qualityUrls.clear();
        _selectedQuality = 'Auto';
      });
    }

    String? localEpPath;
    if (Get.isRegistered<AppDownloadService>()) {
      localEpPath = AppDownloadService.to.getLocalFilePath(episodeId);
    }
    if (localEpPath != null && File(localEpPath).existsSync()) {
      _qualityUrls['Offline'] = localEpPath;
      _selectedQuality = 'Offline';
      _initializePlayer(localEpPath);
      return;
    }

    if (_episodeController == null) {
      _episodeController = Get.put(EpisodeController());
    }

    final result = await SeriesDatasource().singleEpisode(id: episodeId);
    if (result != null) {
      _episodeController!.episodeDetail.value = result;
      final episodeDetailVal = result;
      if (episodeDetailVal.episode.isPremium) {
        final subController = Get.isRegistered<SubscriptionStatusController>()
            ? Get.find<SubscriptionStatusController>()
            : Get.put(SubscriptionStatusController());
        if (!subController.isPremiumUser.value) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMessage = 'Premium subscription required';
            });
            showPremiumPrompt(context, title: episodeDetailVal.episode.title);
          }
          return;
        }
      }

      String? localEp;
      if (Get.isRegistered<AppDownloadService>()) {
        localEp = AppDownloadService.to.getLocalFilePath(episodeId);
      }
      final isOffline = localEp != null && File(localEp).existsSync();
      final videoUrl = isOffline ? localEp : formatMediaUrl(episodeDetailVal.episode.videoUrl);

      if (videoUrl.isNotEmpty) {
        _qualityUrls[isOffline ? 'Offline' : 'Auto'] = videoUrl;
        _selectedQuality = isOffline ? 'Offline' : 'Auto';
        _initializePlayer(videoUrl);
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'No video URL available';
          });
        }
      }
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load episode details';
        });
      }
    }
  }

  void _changeQuality(String quality) {
    setState(() {
      _selectedQuality = quality;
      if (_qualityUrls.containsKey(quality)) {
        final newUrl = _qualityUrls[quality]!;
        final currentPosition = _position;
        _videoController?.dispose();
        _videoController = null;
        _isInitialized = false;
        _initializePlayer(newUrl);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_videoController != null &&
              _videoController!.value.isInitialized) {
            _videoController!.seekTo(currentPosition);
          }
        });
      }
    });
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final Future<void> Function() onBack;

  const _TopBar({required this.title, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Row(
        children: [
          AppBackButton(
            isOverlay: true,
            onPressed: onBack,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: text16(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerSurface extends StatelessWidget {
  final String title;
  final bool showOverlayHeader;
  final Future<void> Function() onBack;
  final VoidCallback onToggleFullscreen;
  final bool isFullscreen;
  final BoxFit videoFit;
  final VoidCallback onToggleVideoFit;
  final String? fitToastMessage;
  final bool isInitialized;
  final bool isLoading;
  final String? errorMessage;
  final VideoPlayerController? videoController;
  final bool showControls;
  final bool isPlaying;
  final bool isMuted;
  final Duration position;
  final Duration duration;
  final String selectedQuality;
  final Map<String, String> qualityUrls;
  final VoidCallback toggleControls;
  final VoidCallback togglePlay;
  final VoidCallback toggleMute;
  final VoidCallback rewind;
  final VoidCallback forward;
  final void Function(double) seekTo;
  final String Function(Duration) formatDuration;
  final void Function(String) changeQuality;
  final bool hasNextEpisode;
  final VoidCallback onNext;

  const _PlayerSurface({
    required this.title,
    required this.showOverlayHeader,
    required this.onBack,
    required this.onToggleFullscreen,
    required this.isFullscreen,
    required this.videoFit,
    required this.onToggleVideoFit,
    this.fitToastMessage,
    required this.isInitialized,
    required this.isLoading,
    required this.errorMessage,
    required this.videoController,
    required this.showControls,
    required this.isPlaying,
    required this.isMuted,
    required this.position,
    required this.duration,
    required this.selectedQuality,
    required this.qualityUrls,
    required this.toggleControls,
    required this.togglePlay,
    required this.toggleMute,
    required this.rewind,
    required this.forward,
    required this.seekTo,
    required this.formatDuration,
    required this.changeQuality,
    required this.hasNextEpisode,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: toggleControls,
      child: Container(
        color: AppColors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (isInitialized && videoController != null)
              Center(
                child: SizedBox.expand(
                  child: FittedBox(
                    fit: videoFit,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: (videoController!.value.size.width > 0)
                          ? videoController!.value.size.width
                          : (videoController!.value.aspectRatio > 0
                              ? videoController!.value.aspectRatio * 1000
                              : 1600),
                      height: (videoController!.value.size.height > 0)
                          ? videoController!.value.size.height
                          : 1000,
                      child: VideoPlayer(videoController!),
                    ),
                  ),
                ),
              )
            else if (isLoading)
              const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: AppColors.primaryColor),
                    SizedBox(height: 16),
                    Text(
                      'Loading video...',
                      style: TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  ],
                ),
              )
            else if (errorMessage != null)
              Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.error_outline, color: Colors.red[400], size: 48),
                    const SizedBox(height: 16),
                    Text(
                      errorMessage!,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            if (isInitialized &&
                videoController != null &&
                videoController!.value.isBuffering)
              const Center(
                child: CircularProgressIndicator(
                  color: AppColors.primaryColor,
                  strokeWidth: 3,
                ),
              ),
            if (fitToastMessage != null)
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.primaryColor.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    fitToastMessage!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (showControls && isInitialized)
              _ControlsOverlay(
                title: title,
                showHeader: showOverlayHeader,
                onBack: onBack,
                onToggleFullscreen: onToggleFullscreen,
                isFullscreen: isFullscreen,
                videoFit: videoFit,
                onToggleVideoFit: onToggleVideoFit,
                isPlaying: isPlaying,
                isMuted: isMuted,
                position: position,
                duration: duration,
                selectedQuality: selectedQuality,
                qualityUrls: qualityUrls,
                togglePlay: togglePlay,
                toggleMute: toggleMute,
                rewind: rewind,
                forward: forward,
                seekTo: seekTo,
                formatDuration: formatDuration,
                changeQuality: changeQuality,
                hasNextEpisode: hasNextEpisode,
                onNext: onNext,
              ),
          ],
        ),
      ),
    );
  }
}

class _ControlsOverlay extends StatelessWidget {
  final String title;
  final bool showHeader;
  final Future<void> Function() onBack;
  final VoidCallback onToggleFullscreen;
  final bool isFullscreen;
  final BoxFit videoFit;
  final VoidCallback onToggleVideoFit;
  final bool isPlaying;
  final bool isMuted;
  final Duration position;
  final Duration duration;
  final String selectedQuality;
  final Map<String, String> qualityUrls;
  final VoidCallback togglePlay;
  final VoidCallback toggleMute;
  final VoidCallback rewind;
  final VoidCallback forward;
  final void Function(double) seekTo;
  final String Function(Duration) formatDuration;
  final void Function(String) changeQuality;
  final bool hasNextEpisode;
  final VoidCallback onNext;

  const _ControlsOverlay({
    required this.title,
    required this.showHeader,
    required this.onBack,
    required this.onToggleFullscreen,
    required this.isFullscreen,
    required this.videoFit,
    required this.onToggleVideoFit,
    required this.isPlaying,
    required this.isMuted,
    required this.position,
    required this.duration,
    required this.selectedQuality,
    required this.qualityUrls,
    required this.togglePlay,
    required this.toggleMute,
    required this.rewind,
    required this.forward,
    required this.seekTo,
    required this.formatDuration,
    required this.changeQuality,
    required this.hasNextEpisode,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.72),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.82),
          ],
        ),
      ),
      child: Column(
        children: [
          if (showHeader)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: onBack,
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: AppColors.white,
                      size: 20,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      style: text14(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (qualityUrls.isNotEmpty)
                    _QualityMenu(
                      selectedQuality: selectedQuality,
                      qualityUrls: qualityUrls,
                      onQualitySelected: changeQuality,
                    ),
                ],
              ),
            ),
          const Spacer(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: rewind,
                icon: const Icon(
                  Icons.replay_10_rounded,
                  color: AppColors.white,
                  size: 36,
                ),
              ),
              const SizedBox(width: 24),
              GestureDetector(
                onTap: togglePlay,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.white.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: AppColors.white,
                    size: 42,
                  ),
                ),
              ),
              const SizedBox(width: 24),
              IconButton(
                onPressed: forward,
                icon: const Icon(
                  Icons.forward_10_rounded,
                  color: AppColors.white,
                  size: 36,
                ),
              ),
            ],
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      formatDuration(position),
                      style: text11(color: AppColors.white),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3.0,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 14,
                          ),
                        ),
                        child: Slider(
                          value: position.inMilliseconds
                              .clamp(0, duration.inMilliseconds)
                              .toDouble(),
                          min: 0,
                          max: duration.inMilliseconds <= 0
                              ? 1
                              : duration.inMilliseconds.toDouble(),
                          activeColor: AppColors.accentColor,
                          inactiveColor: AppColors.white.withValues(alpha: 0.28),
                          onChanged: seekTo,
                        ),
                      ),
                    ),
                    Text(
                      formatDuration(duration),
                      style: text11(color: AppColors.white),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (hasNextEpisode)
                      GestureDetector(
                        onTap: onNext,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryColor,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.skip_next_rounded,
                                color: AppColors.black,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Next',
                                style: text12(
                                  color: AppColors.black,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    _SmallAction(
                      icon: isMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      onTap: toggleMute,
                    ),
                    if (qualityUrls.length > 1)
                      _SmallAction(
                        icon: Icons.hd_rounded,
                        onTap: () => _showQualitySheet(context),
                      ),
                    _SmallAction(
                      icon: videoFit == BoxFit.cover
                          ? Icons.fit_screen_rounded
                          : (videoFit == BoxFit.fill
                              ? Icons.fullscreen_rounded
                              : Icons.aspect_ratio_rounded),
                      onTap: onToggleVideoFit,
                    ),
                    _SmallAction(
                      icon: isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      onTap: onToggleFullscreen,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showQualitySheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              maxWidth: 460,
            ),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.hintTextColor.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text('Quality', style: text16(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  ...qualityUrls.keys.map(
                    (quality) => ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 0,
                      ),
                      title: Text(quality, style: text14()),
                      trailing: selectedQuality == quality
                          ? const Icon(
                              Icons.check_rounded,
                              color: AppColors.primaryColor,
                              size: 20,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        changeQuality(quality);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QualityMenu extends StatelessWidget {
  final String selectedQuality;
  final Map<String, String> qualityUrls;
  final void Function(String) onQualitySelected;

  const _QualityMenu({
    required this.selectedQuality,
    required this.qualityUrls,
    required this.onQualitySelected,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      color: AppColors.surfaceColor,
      initialValue: selectedQuality,
      onSelected: onQualitySelected,
      itemBuilder: (_) => qualityUrls.keys
          .map(
            (quality) => PopupMenuItem(
              value: quality,
              child: Row(
                children: [
                  Expanded(child: Text(quality, style: text13())),
                  if (selectedQuality == quality)
                    const Icon(
                      Icons.check,
                      color: AppColors.primaryColor,
                      size: 18,
                    ),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.44),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.white.withValues(alpha: 0.16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.hd_rounded, color: AppColors.white, size: 16),
            const SizedBox(width: 5),
            Text(selectedQuality, style: text11()),
          ],
        ),
      ),
    );
  }
}

class _SmallAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _SmallAction({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, color: AppColors.white, size: 21),
    );
  }
}
