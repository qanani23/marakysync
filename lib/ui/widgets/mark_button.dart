import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Very large tap-to-sync button triggered on pointer DOWN (`onPointerDown`)
/// to minimize latency, with a brief visual flash and mobile haptic feedback.
class MarkButton extends StatefulWidget {
  const MarkButton({
    super.key,
    required this.enabled,
    required this.allSynced,
    required this.onMark,
  });

  final bool enabled;
  final bool allSynced;
  final VoidCallback onMark;

  @override
  State<MarkButton> createState() => _MarkButtonState();
}

class _MarkButtonState extends State<MarkButton> {
  bool _flashing = false;
  Timer? _flashTimer;

  void _triggerDown() {
    if (!widget.enabled) return;
    widget.onMark();

    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) {
      HapticFeedback.mediumImpact();
    }

    _flashTimer?.cancel();
    setState(() {
      _flashing = true;
    });
    _flashTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) {
        setState(() {
          _flashing = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final String label;
    if (widget.allSynced) {
      label = 'All lines synced';
    } else {
      label = 'MARK';
    }

    final Color bgColor;
    final Color fgColor;
    if (!widget.enabled) {
      bgColor = colors.surfaceContainerHighest;
      fgColor = colors.onSurfaceVariant;
    } else if (_flashing) {
      bgColor = colors.tertiary;
      fgColor = colors.onTertiary;
    } else {
      bgColor = colors.primary;
      fgColor = colors.onPrimary;
    }

    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: label,
      child: Listener(
        onPointerDown: widget.enabled ? (_) => _triggerDown() : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: double.infinity,
          height: 76,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.allSynced ? Icons.check_circle : Icons.touch_app,
                color: fgColor,
                size: 28,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: fgColor,
                  fontWeight: FontWeight.bold,
                  letterSpacing: widget.allSynced ? 0 : 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
