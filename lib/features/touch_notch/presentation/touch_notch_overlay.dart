import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../clipboard_history/domain/clipboard_item.dart';
import '../data/touch_notch_providers.dart';
import '../domain/touch_notch_models.dart';
import 'widgets/notch_calendar_widget.dart';
import 'widgets/notch_capsule_shape.dart';
import 'widgets/notch_clipboard_widget.dart';
import 'widgets/notch_music_player_widget.dart';
import 'widgets/notch_notes_widget.dart';
import 'widgets/notch_timer_dial_widget.dart';
import 'widgets/notch_waveform_widget.dart';

class TouchNotchOverlay extends ConsumerStatefulWidget {
  const TouchNotchOverlay({
    super.key,
    this.isEmbedded = false,
    this.onClose,
    this.onOpenSettings,
  });

  final bool isEmbedded;
  final VoidCallback? onClose;
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<TouchNotchOverlay> createState() => _TouchNotchOverlayState();
}

class _TouchNotchOverlayState extends ConsumerState<TouchNotchOverlay> {
  double? _lastReportedWidth;
  double? _lastReportedHeight;

  void _handleCopyItem(ClipboardItem item) {
    ref.read(historyControllerProvider.notifier).copy(item);
    if (!widget.isEmbedded) {
      ref.read(touchNotchExpandedProvider.notifier).state = false;
      final desktop = ref.read(desktopIntegrationProvider);
      desktop.pasteToPreviousApplication();
    }
  }

  void _handleCopyText(String text) {
    Clipboard.setData(ClipboardData(text: text));
    if (!widget.isEmbedded) {
      ref.read(touchNotchExpandedProvider.notifier).state = false;
      final desktop = ref.read(desktopIntegrationProvider);
      desktop.pasteToPreviousApplication();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final activeTab = ref.watch(touchNotchTabProvider);
    final isExpanded = ref.watch(touchNotchExpandedProvider);
    // Only subscribe to values that can change the outer panel geometry. The
    // full media/timer states tick every second and are watched by the
    // collapsed content below, so they must not rebuild the expensive clip,
    // shadow and animated container on every tick.
    final isMediaPlaying = ref.watch(
      musicPlayerProvider.select((track) => track.hasMedia && track.isPlaying),
    );
    final isTimerRunning = ref.watch(
      pomodoroProvider.select((timer) => timer.isRunning),
    );
    final notchInfoAsync = ref.watch(notchScreenInfoProvider);
    final notchInfo =
        notchInfoAsync.value ??
        const NotchScreenInfo(
          hasNotch: true,
          physicalNotchWidth: 220.0,
          topInset: 38.0,
        );

    final isDynamicIsland = settings.touchNotchStyle == 'dynamic_island';
    final hasPhysicalNotch =
        !isDynamicIsland &&
        (notchInfo.hasNotch || notchInfo.physicalNotchWidth > 0);
    final physicalNotchWidth = notchInfo.effectiveNotchWidth;

    final showMediaCollapsed = settings.touchNotchShowMusic && isMediaPlaying;
    final hasActiveContent = showMediaCollapsed || isTimerRunning;

    const wingWidth = 95.0;
    final collapsedWidth = isDynamicIsland
        ? (hasActiveContent ? 220.0 : 180.0)
        : (hasPhysicalNotch
              ? (hasActiveContent
                    ? physicalNotchWidth + wingWidth * 2
                    : physicalNotchWidth)
              : (hasActiveContent ? 260.0 : 200.0));

    final collapsedHeight = isDynamicIsland
        ? 44.0
        : (hasPhysicalNotch ? 38.0 : 36.0);

    const expandedWidth = 660.0;
    const expandedHeight = 220.0;

    final currentWidth = isExpanded ? expandedWidth : collapsedWidth;
    final currentHeight = isExpanded ? expandedHeight : collapsedHeight;

    // PERFORMANCE OPTIMIZATION:
    // Only resize the native window frame ONCE before expanding, or AFTER collapsing!
    // Never thrash setFrame during Flutter's continuous layout animation!
    if (!widget.isEmbedded) {
      if (isExpanded) {
        // Expanding: Make the window large immediately so Flutter has room to animate smoothly
        if (_lastReportedWidth != expandedWidth ||
            _lastReportedHeight != expandedHeight) {
          _lastReportedWidth = expandedWidth;
          _lastReportedHeight = expandedHeight;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref
                .read(desktopIntegrationProvider)
                .updateTouchNotchBounds(
                  isExpanded: true,
                  style: settings.touchNotchStyle,
                  customWidth: expandedWidth,
                  customHeight: expandedHeight,
                );
          });
        }
      } else {
        // Collapsed: If we were previously expanded, wait until animation completes via onEnd
        // But if initial build or dimension changed while collapsed, update collapsed bounds
        if (_lastReportedWidth != collapsedWidth ||
            _lastReportedHeight != collapsedHeight) {
          // If previous was not expanded, update bounds immediately
          if (_lastReportedWidth != expandedWidth) {
            _lastReportedWidth = collapsedWidth;
            _lastReportedHeight = collapsedHeight;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              ref
                  .read(desktopIntegrationProvider)
                  .updateTouchNotchBounds(
                    isExpanded: false,
                    style: settings.touchNotchStyle,
                    customWidth: collapsedWidth,
                    customHeight: collapsedHeight,
                  );
            });
          }
        }
      }
    }

    final fillColor = isExpanded
        ? const Color(0xF50D0E12)
        : (isDynamicIsland
              ? const Color(0xEE0B0C10)
              : const Color(0xFF000000)); // Seamless MacBook notch bezel!

    final borderColor = isExpanded
        ? const Color(0x338FA9C8)
        : (isDynamicIsland
              ? const Color(0x228FA9C8)
              : const Color(
                  0x00000000,
                )); // Zero border when collapsed on MacBook!

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: isDynamicIsland ? 8.0 : 0.0),
        child: MouseRegion(
          onEnter: (_) {
            if (settings.touchNotchHoverExpand && !isExpanded) {
              ref.read(touchNotchExpandedProvider.notifier).state = true;
            }
          },
          onExit: (_) {
            if (settings.touchNotchAutoCollapse &&
                isExpanded &&
                !widget.isEmbedded) {
              ref.read(touchNotchExpandedProvider.notifier).state = false;
            }
          },
          child: RepaintBoundary(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              width: currentWidth,
              height: currentHeight,
              onEnd: () {
                // When collapse animation completes, shrink the native window frame back to collapsed size!
                if (!widget.isEmbedded && !isExpanded) {
                  _lastReportedWidth = collapsedWidth;
                  _lastReportedHeight = collapsedHeight;
                  ref
                      .read(desktopIntegrationProvider)
                      .updateTouchNotchBounds(
                        isExpanded: false,
                        style: settings.touchNotchStyle,
                        customWidth: collapsedWidth,
                        customHeight: collapsedHeight,
                      );
                }
              },
              child: CustomPaint(
                painter: NotchCapsulePainter(
                  isExpanded: isExpanded,
                  isDynamicIsland: isDynamicIsland,
                  fillColor: fillColor,
                  borderColor: borderColor,
                  earRadius: 12.0,
                  bottomRadius: isExpanded ? 20.0 : 16.0,
                ),
                child: ClipPath(
                  clipper: NotchCapsuleClipper(
                    isDynamicIsland: isDynamicIsland,
                    earRadius: 12.0,
                    bottomRadius: isExpanded ? 20.0 : 16.0,
                  ),
                  child: isExpanded
                      ? _buildExpandedContent(context, activeTab, settings)
                      : Consumer(
                          builder: (context, ref, _) {
                            final track = ref.watch(musicPlayerProvider);
                            final timer = ref.watch(pomodoroProvider);
                            return _buildCollapsedContent(
                              context,
                              track,
                              timer,
                              settings,
                              hasPhysicalNotch,
                              physicalNotchWidth,
                              wingWidth,
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Collapsed Notch State ---
  Widget _buildCollapsedContent(
    BuildContext context,
    MusicTrack track,
    PomodoroState timer,
    dynamic settings,
    bool hasPhysicalNotch,
    double physicalNotchWidth,
    double wingWidth,
  ) {
    final showMedia =
        settings.touchNotchShowMusic && track.hasMedia && track.isPlaying;
    final showWaveform = settings.touchNotchShowWaveform && showMedia;
    final isTimerRunning = timer.isRunning;
    final isMusicSource = track.source == 'music';
    final mediaColor = isMusicSource
        ? const Color(0xFFFA2D48)
        : const Color(0xFF1ED760);

    // On MacBooks with physical notch: Content overflows outside the 2 sides of the physical camera bezel
    if (hasPhysicalNotch) {
      return GestureDetector(
        onTap: () {
          ref.read(touchNotchExpandedProvider.notifier).state = true;
        },
        child: Container(
          color: const Color(0x00000000),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left Wing: Extends completely to the LEFT of the physical camera notch
              SizedBox(
                width: wingWidth,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: showMedia
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 17,
                                height: 17,
                                decoration: BoxDecoration(
                                  color: mediaColor,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Icon(
                                    isMusicSource
                                        ? CupertinoIcons.music_note
                                        : CupertinoIcons.waveform,
                                    size: 10,
                                    color: CupertinoColors.black,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: wingWidth - 38,
                                ),
                                child: Text(
                                  track.title,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: CupertinoColors.white,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          )
                        : (isTimerRunning
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: const [
                                    Icon(
                                      CupertinoIcons.timer,
                                      size: 13,
                                      color: Color(0xFFF56300),
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Hẹn giờ',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFF56300),
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink()),
                  ),
                ),
              ),

              // Center Spacer: Exact width of the physical MacBook camera notch
              SizedBox(width: physicalNotchWidth),

              // Right Wing: Extends completely to the RIGHT of the physical camera notch
              SizedBox(
                width: wingWidth,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (isTimerRunning) ...[
                          Text(
                            '${timer.remainingSeconds ~/ 60}:${(timer.remainingSeconds % 60).toString().padLeft(2, '0')}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFF56300),
                            ),
                          ),
                          if (showWaveform) const SizedBox(width: 5),
                        ],
                        if (showWaveform)
                          NotchWaveformWidget(
                            isPlaying: true,
                            barCount: 4,
                            maxHeight: 12,
                            minHeight: 3,
                            color: mediaColor,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Standard layout for displays without a physical notch or in Dynamic Island mode
    return GestureDetector(
      onTap: () {
        ref.read(touchNotchExpandedProvider.notifier).state = true;
      },
      child: Container(
        color: const Color(0x00000000),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: Player logo badge & track title (ONLY when music is playing)
            if (showMedia)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 17,
                    height: 17,
                    decoration: BoxDecoration(
                      color: mediaColor,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        isMusicSource
                            ? CupertinoIcons.music_note
                            : CupertinoIcons.waveform,
                        size: 10,
                        color: CupertinoColors.black,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 80),
                    child: Text(
                      track.title,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: CupertinoColors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              )
            else if (isTimerRunning)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(
                    CupertinoIcons.timer,
                    size: 13,
                    color: Color(0xFFF56300),
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Hẹn giờ',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFF56300),
                    ),
                  ),
                ],
              )
            else
              const SizedBox(width: 20),

            // Center: simulated camera cutout
            Container(
              width: 11,
              height: 11,
              decoration: const BoxDecoration(
                color: Color(0xFF030305),
                shape: BoxShape.circle,
              ),
            ),

            // Right: Animated live waveform visualizer or timer badge
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isTimerRunning) ...[
                  Text(
                    '${timer.remainingSeconds ~/ 60}:${(timer.remainingSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF56300),
                    ),
                  ),
                  if (showWaveform) const SizedBox(width: 5),
                ],
                if (showWaveform)
                  NotchWaveformWidget(
                    isPlaying: true,
                    barCount: 4,
                    maxHeight: 12,
                    minHeight: 3,
                    color: mediaColor,
                  )
                else if (!isTimerRunning)
                  const SizedBox(width: 20),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- Expanded Notch State (Screenshots 2-5) ---
  Widget _buildExpandedContent(
    BuildContext context,
    TouchNotchTab activeTab,
    dynamic settings,
  ) {
    return Column(
      children: [
        // Top Header inside the Notch: Window controls & Tab switcher
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Color(0x18FFFFFF), width: 1),
            ),
          ),
          child: Row(
            children: [
              // 3-dots window pill (Red, Yellow, Green subtle or Collapse)
              GestureDetector(
                onTap: () {
                  ref.read(touchNotchExpandedProvider.notifier).state = false;
                  widget.onClose?.call();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x22FFFFFF),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF5F56),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFBD2E),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFF27C93F),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Tab Switcher Buttons
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (settings.touchNotchShowClipboard) ...[
                        _TabHeaderButton(
                          title: 'Clipboard',
                          icon: CupertinoIcons.doc_on_clipboard,
                          isSelected: activeTab == TouchNotchTab.clipboard,
                          onTap: () =>
                              ref.read(touchNotchTabProvider.notifier).state =
                                  TouchNotchTab.clipboard,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (settings.touchNotchShowMusic) ...[
                        _TabHeaderButton(
                          title: 'Sóng nhạc',
                          icon: CupertinoIcons.waveform,
                          isSelected: activeTab == TouchNotchTab.music,
                          onTap: () =>
                              ref.read(touchNotchTabProvider.notifier).state =
                                  TouchNotchTab.music,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (settings.touchNotchShowTimer) ...[
                        _TabHeaderButton(
                          title: 'Hẹn giờ',
                          icon: CupertinoIcons.timer,
                          isSelected: activeTab == TouchNotchTab.timer,
                          onTap: () =>
                              ref.read(touchNotchTabProvider.notifier).state =
                                  TouchNotchTab.timer,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (settings.touchNotchShowCalendar) ...[
                        _TabHeaderButton(
                          title: 'Lịch trình',
                          icon: CupertinoIcons.calendar,
                          isSelected: activeTab == TouchNotchTab.calendar,
                          onTap: () =>
                              ref.read(touchNotchTabProvider.notifier).state =
                                  TouchNotchTab.calendar,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (settings.touchNotchShowNotes) ...[
                        _TabHeaderButton(
                          title: 'Ghi chú',
                          icon: CupertinoIcons.pencil_ellipsis_rectangle,
                          isSelected: activeTab == TouchNotchTab.notes,
                          onTap: () =>
                              ref.read(touchNotchTabProvider.notifier).state =
                                  TouchNotchTab.notes,
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Right Actions: Settings & Collapse chevron
              if (widget.onOpenSettings != null) ...[
                GestureDetector(
                  onTap: widget.onOpenSettings,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      CupertinoIcons.gear_alt,
                      size: 14,
                      color: Color(0xAAFFFFFF),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              GestureDetector(
                onTap: () {
                  ref.read(touchNotchExpandedProvider.notifier).state = false;
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    CupertinoIcons.chevron_up,
                    size: 14,
                    color: Color(0xAAFFFFFF),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Body Content based on active tab
        Expanded(
          child: switch (activeTab) {
            TouchNotchTab.clipboard => NotchClipboardWidget(
              onItemPasted: _handleCopyItem,
            ),
            TouchNotchTab.music => const NotchMusicPlayerWidget(),
            TouchNotchTab.timer => const NotchTimerDialWidget(),
            TouchNotchTab.calendar => const NotchCalendarWidget(),
            TouchNotchTab.notes => NotchNotesWidget(
              onCopyText: _handleCopyText,
            ),
          },
        ),
      ],
    );
  }
}

class _TabHeaderButton extends StatelessWidget {
  const _TabHeaderButton({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0x33FFFFFF) : const Color(0x00000000),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: isSelected
                  ? CupertinoColors.white
                  : const Color(0x88FFFFFF),
            ),
            const SizedBox(width: 4),
            Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected
                    ? CupertinoColors.white
                    : const Color(0x88FFFFFF),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
