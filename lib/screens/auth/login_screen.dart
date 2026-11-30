import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../services/activity_telemetry_service.dart';
import '../../services/auth_service.dart';
import '../../services/demo_alert_service.dart';
import '../../services/firestore_loan_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscure = true;
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _validateTesterName(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) {
      return 'Please enter your name to continue';
    }

    final allowedChars = RegExp(r"^[\p{L}\s.'-]+$", unicode: true);
    if (!allowedChars.hasMatch(trimmed)) {
      return 'Name should contain letters only (no numbers or symbols)';
    }

    final lettersOnly = trimmed.replaceAll(RegExp(r"[^\p{L}]", unicode: true), '');
    if (lettersOnly.length < 3) {
      return 'Enter a valid name with at least 3 letters';
    }

    final lower = lettersOnly.toLowerCase();
    if (RegExp(r'(.)\1\1').hasMatch(lower)) {
      return 'Please enter a real name (avoid repeated letters)';
    }

    const mashPatterns = ['asdf', 'qwer', 'zxcv', 'hjkl', 'abcd'];
    if (mashPatterns.any(lower.contains)) {
      return 'Please enter a valid name';
    }

    final words = trimmed.split(RegExp(r"[\s.-]+"));
    for (final w in words) {
      final cleanWord = w.replaceAll(RegExp(r"[^\p{L}]", unicode: true), '').toLowerCase();
      if (cleanWord.length >= 4 &&
          !RegExp(r'[aeiou\u0B85-\u0B94]', caseSensitive: false).hasMatch(cleanWord)) {
        return 'Please enter a valid name';
      }
    }

    return null;
  }

  AppUser? _resolveDemoUserFromPassword(String rawPassword) {
    final key = rawPassword.trim().toLowerCase();
    if (key.isEmpty) return null;

    String? targetUid;
    switch (key) {
      case 'sde-ceo-901':
        targetUid = 'uid_master_balaji';
        break;
      case 'sde-md-902':
        targetUid = 'uid_md_saro';
        break;
      case 'sde-am-903':
        targetUid = 'uid_am_sundar';
        break;
      case 'sde-bm-904':
        targetUid = 'uid_admin_meena';
        break;
      case 'sde-cm-905':
        targetUid = 'uid_cm_ravi';
        break;
      case 'sde-ag-101':
      case 'agent':
        targetUid = 'uid_agent_karthik';
        break;
      case 'sde-ag-102':
        targetUid = 'uid_agent_priya';
        break;
      case 'sde-sa-999':
        targetUid = 'uid_demo_superadmin';
        break;
      default:
        return null;
    }

    for (final user in AuthService.demoUsers) {
      if (user.uid == targetUid) return user;
    }
    return null;
  }

  String _demoRoleLabel(AppUser user) {
    switch (user.role) {
      case UserRole.superAdmin:
        return 'Demo - Super Admin';
      case UserRole.ceo:
        return 'Demo - CEO';
      case UserRole.md:
        return 'Demo - MD';
      case UserRole.areaManager:
        return 'Demo - Area Manager';
      case UserRole.branchManager:
        return 'Demo - Branch Manager';
      case UserRole.collectionManager:
        return 'Demo - Collection Manager';
      case UserRole.agent:
        return 'Demo - Collection Agent (${user.displayName.split(' ').first})';
    }
  }

  Future<void> _launchRoleDemo(AppUser user, String testerName) async {
    final auth = context.read<AuthService>();
    final portfolio = context.read<LoanPortfolioProvider>();
    final telemetry = context.read<ActivityTelemetryService>();

    final roleLabel = _demoRoleLabel(user);
    final startedAt = DateTime.now();

    final geo = await DemoAlertService.captureStartGeo();
    if (!mounted) return;

    telemetry.setDemoTesterContext(
      testerName: testerName,
      demoRoleLabel: roleLabel,
      startGeo: geo,
      startedAt: startedAt,
    );
    auth.attachTelemetry(telemetry);
    await portfolio.switchToDemoSandbox();
    if (!mounted) return;

    auth.signInAsDemoUser(user);
    telemetry.logFeatureReviewed(
      'Entered Demo Sandbox',
      detail: '$testerName • $roleLabel • ${DemoAlertService.formatGeoLabel(geo)}',
    );

    unawaited(
      DemoAlertService.sendInitiationAlert(
        testerName: testerName,
        demoRoleLabel: roleLabel,
        roleUser: user,
        startedAt: startedAt,
        geo: geo,
      ),
    );
  }

  Future<void> _handleLogin() async {
    final auth = context.read<AuthService>();
    final telemetry = context.read<ActivityTelemetryService>();
    final demoAllowed = auth.demoLoginEnabled || !auth.useFirebase;

    if (demoAllowed) {
      final demoUser = _resolveDemoUserFromPassword(_passwordController.text);
      if (demoUser != null) {
        final nameError = _validateTesterName(_nameController.text);
        if (nameError != null) {
          setState(() => _nameError = nameError);
          return;
        }
        if (_nameError != null) {
          setState(() => _nameError = null);
        }
        final testerName = _nameController.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        _emailController.text = demoUser.email;
        await _launchRoleDemo(demoUser, testerName);
        return;
      }
    }

    final ok = await auth.signInWithEmailPassword(
      _emailController.text,
      _passwordController.text,
    );
    if (ok) {
      telemetry.logFeatureReviewed(
        'Signed In With Credentials',
        detail: _emailController.text.trim(),
      );
    }
    if (!mounted) return;
    if (!ok && auth.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(auth.errorMessage!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final scheme = Theme.of(context).colorScheme;
    final demoAllowed = auth.demoLoginEnabled || !auth.useFirebase;

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              elevation: 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.account_balance,
                      size: 48,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Saro Devi Enterprises',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                    ),
                    Text(
                      'Special Finance Unit — Loan Locator & Collections',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 22),
                    if (demoAllowed) ...[
                      TextField(
                        controller: _nameController,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_nameError != null) {
                            setState(() => _nameError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: 'Your Name (Min. 3 letters)',
                          hintText: 'Enter your full name',
                          prefixIcon: const Icon(Icons.person_outline),
                          border: const OutlineInputBorder(),
                          errorText: _nameError,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Officer Email',
                        hintText: 'Optional for demo passkey login',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => auth.isLoading ? null : _handleLogin(),
                      decoration: InputDecoration(
                        labelText: 'Password / Passkey',
                        hintText: 'Enter your assigned password or passkey',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility : Icons.visibility_off,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: auth.isLoading
                            ? null
                            : () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final msg = await auth.sendPasswordReset(
                                  _emailController.text,
                                );
                                messenger.showSnackBar(
                                  SnackBar(content: Text(msg)),
                                );
                              },
                        child: const Text('Forgot Password?'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    FilledButton(
                      onPressed: auth.isLoading ? null : _handleLogin,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: auth.isLoading
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('Sign In'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
