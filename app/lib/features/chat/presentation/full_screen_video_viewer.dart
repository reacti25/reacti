import 'package:flick_video_player/flick_video_player.dart';
import 'package:flutter/material.dart';

import 'widget/custom_video_controls.dart';

/// A full-screen view of a chat video that is already playing in its bubble.
///
/// A one-time video opens it by itself when it is opened, as a one-time photo
/// opens [FullScreenImageViewer]; the chat bubble closes it when the one
/// viewing is over. It shows the bubble's own player ([flickManager]), so
/// playback carries on without a break, and closing it early (the close
/// button, or back) leaves the video playing in the chat.
///
/// A page of its own instead of the player's built-in full screen: that one
/// is an overlay only the bubble's player can take down, so it would stay on
/// screen for good if the bubble went away while it was up. A page can
/// always be closed.
class FullScreenVideoViewer extends StatelessWidget {
  /// Creates the viewer for the video [flickManager] plays.
  const FullScreenVideoViewer({super.key, required this.flickManager});

  /// The bubble's player. Owned by the video cache, never disposed here.
  final FlickManager flickManager;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: FlickManagerBuilder(
              flickManager: flickManager,
              child: const FlickVideoWithControls(
                videoFit: BoxFit.contain,
                controls: CustomFlickPortraitControls(
                  showFullscreenToggle: false,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
