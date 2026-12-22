import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../application/auth_provider.dart';

class AdminSignupScreen extends ConsumerStatefulWidget {
  const AdminSignupScreen({super.key});

  @override
  ConsumerState<AdminSignupScreen> createState() => _AdminSignupScreenState();
}

class _AdminSignupScreenState extends ConsumerState<AdminSignupScreen> {
  final _fullNameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    _fullNameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    setState(() => _error = '');

    final fullName = _fullNameController.text.trim();
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    final inviteCode = _codeController.text.trim().toUpperCase();

    if (fullName.isEmpty || email.isEmpty || password.isEmpty || inviteCode.isEmpty) {
      setState(() => _error = 'Please fill in all required fields including your invitation code.');
      return;
    }

    if (!email.endsWith('@deped.gov.ph')) {
      setState(() => _error = 'Teacher registration requires an official @deped.gov.ph email address.');
      return;
    }

    if (password.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters long.');
      return;
    }

    // Validate invitation code against active registration links in DB
    final db = await DatabaseHelper().database;
    final linkRows = await db.query(
      'reg_links',
      where: 'UPPER(code) = ?',
      whereArgs: [inviteCode],
      limit: 1,
    );
    if (linkRows.isEmpty) {
      if (mounted) {
        setState(() => _error = 'Invalid or expired teacher invitation code. Please request one from your Campus Admin.');
      }
      return;
    }

    try {
      await ref.read(authProvider.notifier).register(
            fullName: fullName,
            email: email,
            password: password,
            role: 'teacher',
            username: _usernameController.text.trim().isNotEmpty
                ? _usernameController.text.trim()
                : null,
          );
      final user = ref.read(authProvider);
      if (user != null && mounted) {
        context.go('/teacher/dashboard');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
          onPressed: () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Teacher Registration',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Register with a valid @deped.gov.ph email address',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 32),

              if (_error.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.errorSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error,
                          style: TextStyle(color: AppTheme.error, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              
              _buildTextField('Full Name', Icons.person_outline, controller: _fullNameController),
              const SizedBox(height: 14),
              _buildTextField('Username (Optional)', Icons.alternate_email, controller: _usernameController),
              const SizedBox(height: 14),
              _buildTextField('Email (@deped.gov.ph)', Icons.mail_outline, controller: _emailController),
              const SizedBox(height: 14),
              _buildTextField('Password', Icons.lock_outline, isPassword: true, controller: _passwordController),
              const SizedBox(height: 14),
              _buildTextField('Invitation Code (Required)', Icons.key, controller: _codeController),

              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: _handleRegister,
                child: const Text('Register as Teacher'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(String hint, IconData icon, {bool isPassword = false, TextEditingController? controller, int? maxLength}) {
    final int effectiveLimit = maxLength ?? (isPassword ? 16 : (hint.toLowerCase().contains('user') ? 30 : (hint.toLowerCase().contains('code') ? 15 : 50)));
    return TextField(
      controller: controller,
      maxLength: effectiveLimit,
      buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
      obscureText: isPassword,
      style: TextStyle(color: AppTheme.text),
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        prefixIcon: Icon(icon, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4)),
      ),
    );
  }
}
