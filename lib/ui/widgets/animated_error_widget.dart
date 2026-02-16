import 'package:flutter/material.dart';

/// A beautiful animated error widget that replaces boring SnackBar error messages.
/// Shows a pulsing icon with a smooth fade-in animation and optional retry action.
class AnimatedErrorWidget extends StatefulWidget {
  final String message;
  final String? detail;
  final VoidCallback? onRetry;
  final IconData icon;
  final Color color;

  const AnimatedErrorWidget({
    super.key,
    required this.message,
    this.detail,
    this.onRetry,
    this.icon = Icons.cloud_off_rounded,
    this.color = const Color(0xFFFF6B6B),
  });

  /// Factory for network/API errors
  factory AnimatedErrorWidget.network({
    Key? key,
    String message = 'Connection lost',
    String? detail,
    VoidCallback? onRetry,
  }) {
    return AnimatedErrorWidget(
      key: key,
      message: message,
      detail: detail,
      onRetry: onRetry,
      icon: Icons.wifi_off_rounded,
      color: const Color(0xFFFF6B6B),
    );
  }

  /// Factory for empty content
  factory AnimatedErrorWidget.empty({
    Key? key,
    String message = 'Nothing here yet',
    String? detail,
    VoidCallback? onRetry,
  }) {
    return AnimatedErrorWidget(
      key: key,
      message: message,
      detail: detail,
      onRetry: onRetry,
      icon: Icons.music_off_rounded,
      color: const Color(0xFF9E9E9E),
    );
  }

  @override
  State<AnimatedErrorWidget> createState() => _AnimatedErrorWidgetState();
}

class _AnimatedErrorWidgetState extends State<AnimatedErrorWidget>
    with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late AnimationController _pulseController;
  late AnimationController _iconBounceController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _pulseAnimation;
  late Animation<double> _bounceAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    // Fade + slide in
    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOutCubic,
    ));

    // Gentle pulse glow
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 2000),
      vsync: this,
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.3, end: 0.7).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Icon bounce
    _iconBounceController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _bounceAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: -12.0), weight: 30),
      TweenSequenceItem(tween: Tween(begin: -12.0, end: 0.0), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 0.0, end: -6.0), weight: 20),
      TweenSequenceItem(tween: Tween(begin: -6.0, end: 0.0), weight: 20),
    ]).animate(CurvedAnimation(
      parent: _iconBounceController,
      curve: Curves.easeOut,
    ));

    // Start animations
    _fadeController.forward();
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) _iconBounceController.forward();
    });
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _pulseController.dispose();
    _iconBounceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Animated icon with pulsing glow
                AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    return Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: widget.color
                                .withOpacity(_pulseAnimation.value * 0.3),
                            blurRadius: 30,
                            spreadRadius: 5,
                          ),
                        ],
                      ),
                      child: AnimatedBuilder(
                        animation: _bounceAnimation,
                        builder: (context, child) {
                          return Transform.translate(
                            offset: Offset(0, _bounceAnimation.value),
                            child: child,
                          );
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                widget.color.withOpacity(0.2),
                                widget.color.withOpacity(0.05),
                              ],
                            ),
                            border: Border.all(
                              color: widget.color.withOpacity(0.3),
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            widget.icon,
                            size: 44,
                            color: widget.color,
                          ),
                        ),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 24),

                // Error message
                Text(
                  widget.message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                  textAlign: TextAlign.center,
                ),

                if (widget.detail != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.detail!,
                    style: TextStyle(
                      color: Colors.grey[500],
                      fontSize: 13,
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],

                if (widget.onRetry != null) ...[
                  const SizedBox(height: 24),
                  _buildRetryButton(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRetryButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: widget.onRetry,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: widget.color.withOpacity(0.5),
              width: 1.5,
            ),
            gradient: LinearGradient(
              colors: [
                widget.color.withOpacity(0.15),
                widget.color.withOpacity(0.05),
              ],
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.refresh_rounded, color: widget.color, size: 18),
              const SizedBox(width: 8),
              Text(
                'Try Again',
                style: TextStyle(
                  color: widget.color,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
