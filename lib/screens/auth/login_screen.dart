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
  final _emailController = TextEditingController(text: 'balaji@sde-finance.in');
  final _passwordController = TextEditingController(text: 'demo1234');
  bool _obscure = true;
  String? _nameError;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  AppUser? _resolveDemoUserFromPassword(String rawPassword) {
    final normalized = rawPassword
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\s_\-]+'), '');
    if (normalized.isEmpty) return null;

    String? targetUid;
    switch (normalized) {
      case 'ceo':
      case 'master':
      case 'balaji':
      case 'demo1234':
        targetUid = 'uid_master_balaji';
        break;
      case 'md':
      case 'managingdirector':
      case 'saro':
        targetUid = 'uid_md_saro';
        break;
      case 'areamanager':
      case 'am':
      case 'sundar':
        targetUid = 'uid_am_sundar';
        break;
      case 'branchmanager':
      case 'bm':
      case 'meena':
        targetUid = 'uid_admin_meena';
        break;
      case 'collectionmanager':
      case 'cm':
      case 'ravi':
        targetUid = 'uid_cm_ravi';
        break;
      case 'agent':
      case 'karthik':
        targetUid = 'uid_agent_karthik';
        break;
      case 'priya':
      case 'agent2':
        targetUid = 'uid_agent_priya';
        break;
      case 'superadmin':
      case 'admin':
        targetUid = 'uid_demo_superadmin';
        break;
      case 'tester':
      case 'demo':
        targetUid = 'uid_demo_tester';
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
        return user.uid == 'uid_demo_tester' ? 'Demo - Tester (CEO)' : 'Demo - CEO';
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

    // Capture starting location before entering the demo workspace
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
        final testerName = _nameController.text.trim();
        if (testerName.length < 3) {
          setState(() {
            _nameError = 'Enter at least 3 characters for your name';
          });
          return;
        }
        if (_nameError != null) {
          setState(() => _nameError = null);
        }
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
                          labelText: 'Your Name (Min. 3 characters)',
                          hintText: 'e.g., Balaji',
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
                        labelText: 'Password',
                        hintText: demoAllowed
                            ? 'Enter password or role key (ceo, md, am, bm, cm, agent)'
                            : 'Enter your password',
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
