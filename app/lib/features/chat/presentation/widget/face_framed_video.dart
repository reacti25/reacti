import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../helpers/face_framings.dart';
import '../../logic/face_framing.dart';
import '../../logic/pair_layout.dart';

/// A video that fills its place, cut around the face.
///
/// Shows the part of the picture [framing] asks for at the moment that is
/// playing, so the face stays in view as it moves; with no framing it shows
/// the middle, as a plain fill does. A change of the part glides, also the
/// first one, when the framing arrives after the video is already showing.
/// When the video jumps back (it loops, or a finger drags it back) the part
/// jumps with it, as the picture itself does.
///
/// Draws nothing until [controller] is ready.
class FaceFramedVideo extends StatefulWidget {
  /// A framed video of [controller].
  const FaceFramedVideo({super.key, required this.controller, this.framing});

  /// The player to draw.
  final VideoPlayerController controller;

  /// How to frame it; null keeps the middle.
  final FaceFraming? framing;

  @override
  State<FaceFramedVideo> createState() => _FaceFramedVideoState();
}

class _FaceFramedVideoState extends State<FaceFramedVideo> {
  /// How long a change of the shown part takes.
  static const Duration _glide = Duration(milliseconds: 350);

  /// The glide trails what it aims at, so it aims a little ahead of the
  /// moment that is playing.
  static const Duration _ahead = Duration(milliseconds: 200);

  /// The moment that was playing the last time this was drawn, to notice a
  /// jump back.
  Duration _before = Duration.zero;

  @override
  Widget build(BuildContext context) {
    final framing = widget.framing;
    return ValueListenableBuilder(
      valueListenable: widget.controller,
      builder: (context, video, child) {
        if (!video.isInitialized || video.size.isEmpty) {
          return const SizedBox.shrink();
        }
        final jumpedBack = video.position < _before;
        _before = video.position;
        return LayoutBuilder(
          builder: (context, room) {
            final place = room.biggest;
            final part =
                framing?.cropAt(
                  video.position + _ahead,
                  sourceAspect: video.size.aspectRatio,
                  targetAspect: place.aspectRatio,
                ) ??
                coverCrop(
                  sourceAspect: video.size.aspectRatio,
                  targetAspect: place.aspectRatio,
                );
            return TweenAnimationBuilder<Rect?>(
              tween: RectTween(end: part),
              duration: jumpedBack ? Duration.zero : _glide,
              curve: Curves.easeOut,
              builder: (context, part, child) {
                // The whole picture is laid out so big that the wanted
                // part exactly covers the place; the rest is clipped away.
                final width = place.width / part!.width;
                final height = place.height / part.height;
                return Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      key: const Key('face-framed-picture'),
                      left: -part.left * width,
                      top: -part.top * height,
                      width: width,
                      height: height,
                      child: child!,
                    ),
                  ],
                );
              },
              child: VideoPlayer(widget.controller),
            );
          },
        );
      },
    );
  }
}

/// The video of a reaction circle, framed around the face, with the player's
/// controls over it.
///
/// It stands where Flick's own `FlickVideoWithControls` stands inside a
/// `FlickVideoPlayer`, and lays out the same things the same way (black
/// behind, a spinner until the video is ready, a mark when it failed, the
/// controls once it plays); only the picture differs: a [FaceFramedVideo]
/// in place of a plain fill. It asks [faceFramings] how to frame the video
/// by itself, and glides to the face when the answer comes.
///
/// Not for one-time media or a sealed message: asking reads the file.
class FaceFramedFlick extends StatefulWidget {
  /// The framed video of [controller] under [controls].
  const FaceFramedFlick({
    super.key,
    required this.controller,
    required this.controls,
  });

  /// The reaction's player.
  final VideoPlayerController controller;

  /// The player's controls, drawn over the video once it is ready.
  final Widget controls;

  @override
  State<FaceFramedFlick> createState() => _FaceFramedFlickState();
}

class _FaceFramedFlickState extends State<FaceFramedFlick> {
  FaceFraming? _framing;

  @override
  void initState() {
    super.initState();
    _findFraming();
  }

  @override
  void didUpdateWidget(FaceFramedFlick oldWidget) {
    super.didUpdateWidget(oldWidget);
    // My own reaction changes from the file on the phone to its address
    // when it has been sent. The framing found so far stays until the new
    // answer comes, so the picture does not swing back to the middle.
    if (oldWidget.controller != widget.controller) _findFraming();
  }

  Future<void> _findFraming() async {
    final controller = widget.controller;
    final source =
        controller.dataSourceType == DataSourceType.file
            ? Uri.parse(controller.dataSource).toFilePath()
            : controller.dataSource;
    final framing = await faceFramings.of(source);
    if (framing != null && mounted && controller == widget.controller) {
      setState(() => _framing = framing);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconTheme(
      data: const IconThemeData(color: Colors.white, size: 20),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontSize: 12),
        child: ColoredBox(
          color: Colors.black,
          child: ValueListenableBuilder(
            valueListenable: widget.controller,
            builder:
                (context, video, child) => Stack(
                  fit: StackFit.expand,
                  children: [
                    FaceFramedVideo(
                      controller: widget.controller,
                      framing: _framing,
                    ),
                    Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        if (video.hasError)
                          const Center(
                            child: Icon(Icons.error, color: Colors.white),
                          )
                        else if (!video.isInitialized)
                          const Center(child: CircularProgressIndicator())
                        else
                          widget.controls,
                      ],
                    ),
                  ],
                ),
          ),
        ),
      ),
    );
  }
}
