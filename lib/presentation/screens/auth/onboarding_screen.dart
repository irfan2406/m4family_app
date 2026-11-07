import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:m4_mobile/core/theme/app_theme.dart';
import 'package:m4_mobile/presentation/providers/auth_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons/lucide_icons.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Start the stored-session check NOW (during the splash) so it runs in
    // parallel with the animation. By the time we navigate to /home, the auth
    // state is already resolved and the home renders instantly — no extra wait.
    ref.read(authProvider);
    _controller =
        AnimationController(
            vsync: this,
            // Was 1800ms. The session check above already runs in parallel, so this
            // was pure waiting on every cold start — the splash still plays, just
            // without holding the app back for the better part of two seconds.
            duration: const Duration(milliseconds: 900),
          )
          ..forward().then((_) {
            if (mounted) {
              context.go('/home');
            }
          });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C312B),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Pure Black Background
          Positioned.fill(child: Container(color: const Color(0xFF0C312B))),

          // Main Animation Stack
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Logo Container (Centered and Clean)
                Container(
                  padding: const EdgeInsets.all(24),
                  child:
                      Image.asset(
                            'assets/m4_family_logo.png',
                            width: 220,
                            fit: BoxFit.contain,
                            color: M4Theme.logoCream,
                          )
                          // Was 1500ms — LONGER than the 900ms splash itself, so
                          // the logo was still faded-out when we navigated away
                          // and the launch read as a black screen. Now it lands
                          // almost immediately on the first frame.
                          .animate()
                          .fadeIn(duration: 350.ms, curve: Curves.easeOut)
                          .moveY(
                            begin: 10,
                            end: 0,
                            duration: 350.ms,
                            curve: Curves.easeOut,
                          ),
                ),
              ],
            ),
          ),

          // Footer Section
          Positioned(
            bottom: 64,
            left: 0,
            right: 0,
            child: Column(
              children: [
                // Minimal Progress Line
                Container(
                  width: 160,
                  height: 1,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: 1.0,
                          child:
                              Container(
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.6),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.white.withOpacity(0.4),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                              ).animate().moveX(
                                begin: -160,
                                end: 160,
                                duration: 1800.ms,
                                curve: Curves.linear,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
