import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'login_or_register.dart';
import '../menu2.dart';
import '../services/auth_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() {
    return AuthScreenState();
  }
}

class AuthScreenState extends State<AuthScreen> {
  final AuthService _authService = AuthService();

  // Created once: a new stream per build goes back to the startup logo,
  // throwing away the whole app state below.
  late final Stream<User?> _authState = _authService.authStateChanges;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<User?>(
        stream: _authState,
        builder: (context, snapshot) {
          // While the saved login is restored, keep the startup logo
          // instead of flashing the login screen.
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const StartupLogo();
          }
          if (snapshot.hasData) {
            return const Menu2();
          } else {
            return const LoginOrRegisterScreen();
          }
        },
      ),
    );
  }
}

/// Same look as the HTML loading screen in web/index.html, so the web
/// startup goes splash -> loader -> app without a visual jump.
class StartupLogo extends StatelessWidget {
  const StartupLogo({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFA66F00), width: 3),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFFB000).withValues(alpha: 0.25),
                    blurRadius: 28,
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/logos/patch_vanguard.png',
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'VANGUARD',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w900,
                letterSpacing: 4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
