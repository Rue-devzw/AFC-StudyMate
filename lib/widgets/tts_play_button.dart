import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

class TtsPlayButton extends StatefulWidget {
  const TtsPlayButton({
    required this.text,
    super.key,
    this.compact = false,
    this.onCompleted,
  });

  final String text;
  final bool compact;
  final VoidCallback? onCompleted;

  @override
  State<TtsPlayButton> createState() => _TtsPlayButtonState();
}

class _TtsPlayButtonState extends State<TtsPlayButton> {
  static final FlutterTts _tts = FlutterTts();
  static _TtsPlayButtonState? _owner;
  bool _isPlaying = false;

  @override
  void dispose() {
    if (_owner == this) {
      _owner = null;
      _tts.stop();
    }
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_owner == this) {
      _owner = null;
      await _tts.stop();
      if (mounted) setState(() => _isPlaying = false);
      return;
    }
    if (widget.text.trim().isEmpty) return;
    final previous = _owner;
    _owner = this;
    await _tts.stop();
    if (previous?.mounted ?? false) {
      previous!.setState(() => previous._isPlaying = false);
    }
    if (!mounted || _owner != this) return;
    setState(() => _isPlaying = true);
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.45);
      await _tts.awaitSpeakCompletion(true);
      // Stay under Android's per-utterance limit for long lessons.
      var offset = 0;
      while (offset < widget.text.length && mounted && _owner == this) {
        var end = (offset + 3000).clamp(0, widget.text.length);
        if (end < widget.text.length) {
          final space = widget.text.lastIndexOf(' ', end);
          if (space > offset) end = space;
        }
        final result = await _tts.speak(widget.text.substring(offset, end));
        if (result != 1) return;
        offset = end;
      }
      if (mounted && _owner == this) widget.onCompleted?.call();
    } finally {
      if (_owner == this) {
        _owner = null;
        if (mounted) setState(() => _isPlaying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return IconButton(
        onPressed: _toggle,
        tooltip: _isPlaying ? 'Stop audio' : 'Play audio',
        icon: Icon(_isPlaying ? Icons.stop_circle : Icons.play_circle),
      );
    }
    return FilledButton.icon(
      onPressed: _toggle,
      icon: Icon(_isPlaying ? Icons.stop : Icons.play_arrow),
      label: Text(_isPlaying ? 'Stop Audio' : 'Play Audio'),
    );
  }
}
