import 'package:flick_video_player/flick_video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

/// Custom portrait-orientation control overlay for the flick video player.
///
/// Renders a centred play/pause toggle plus a bottom bar with current
/// position, a scrubbable progress bar, total duration and a fullscreen
/// toggle. It is supplied as the `controls` of [FlickVideoWithControls]
/// wherever chat media videos are played (sender, receiver and reaction
/// bubbles). The layout adapts to small bubbles by collapsing the position
/// and duration labels and shrinking spacing.
class CustomFlickPortraitControls extends StatelessWidget {
  /// Creates the portrait control overlay.
  const CustomFlickPortraitControls({
    super.key,
    this.showFullscreenToggle = true,
  });

  /// Whether the full-screen button is shown. Off in a view that is already
  /// full screen by its own means ([FullScreenVideoViewer]): there the button
  /// would open the player's own full screen on top of it.
  final bool showFullscreenToggle;

  /// Builds the control overlay, reading the flick control and display
  /// managers from the provider scope and adapting to the available width.
  @override
  Widget build(BuildContext context) {
    FlickControlManager flickControlManager = Provider.of<FlickControlManager>(
      context,
    );
    FlickDisplayManager flickDisplayManager = Provider.of<FlickDisplayManager>(
      context,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Treat narrow bubbles as "small" to collapse non-essential labels.
        bool isSmall = constraints.maxWidth < 250;

        return Container(
          color: Colors.transparent,
          padding: EdgeInsets.symmetric(
            horizontal: isSmall ? 8.w : 20.w,
            vertical: isSmall ? 8.h : 20.h,
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () {
                    flickDisplayManager.handleVideoTap();
                  },
                  behavior: HitTestBehavior.opaque,
                  child: FlickSeekVideoAction(
                    child: Center(
                      child: FlickVideoBuffer(
                        child: FlickAutoHideChild(
                          showIfVideoNotInitialized: false,
                          // A Consumer, so only the label follows play and
                          // pause; the toggle already listens on its own.
                          child: Consumer<FlickVideoManager>(
                            builder:
                                (context, video, toggle) => Semantics(
                                  button: true,
                                  label: video.isPlaying ? 'Pause' : 'Play',
                                  child: toggle,
                                ),
                            child: FlickPlayToggle(
                              size: isSmall ? 24.sp : 30.sp,
                              color: Colors.white,
                              padding: EdgeInsets.all(isSmall ? 8.h : 12.h),
                              decoration: const BoxDecoration(
                                color: Colors.black26,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: FlickAutoHideChild(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (!isSmall)
                        FlickCurrentPosition(
                          fontSize: 12.sp,
                          color: Colors.white,
                        ),
                      Expanded(
                        child: FlickVideoProgressBar(
                          flickProgressBarSettings: FlickProgressBarSettings(
                            height: isSmall ? 3.h : 5.h,
                            handleRadius: isSmall ? 3.h : 5.h,
                            padding: EdgeInsets.symmetric(
                              horizontal: isSmall ? 5.w : 10.w,
                            ),
                            playedColor: Colors.red,
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white24,
                          ),
                        ),
                      ),
                      if (!isSmall)
                        FlickTotalDuration(
                          fontSize: 12.sp,
                          color: Colors.white,
                        ),
                      if (showFullscreenToggle) ...[
                        SizedBox(width: isSmall ? 5.w : 10.w),
                        Semantics(
                          button: true,
                          label:
                              flickControlManager.isFullscreen
                                  ? 'Exit full screen'
                                  : 'Full screen',
                          child: GestureDetector(
                            onTap: () {
                              flickControlManager.toggleFullscreen();
                            },
                            child: Icon(
                              flickControlManager.isFullscreen
                                  ? Icons.fullscreen_exit
                                  : Icons.fullscreen,
                              color: Colors.white,
                              size: isSmall ? 24.h : 35.h,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
